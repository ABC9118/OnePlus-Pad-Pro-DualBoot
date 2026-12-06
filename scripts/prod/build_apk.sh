#!/usr/bin/env bash
# caihong APK 打包（产线 03，逻辑自 .github/workflows/android-switcher.yml 抽出）
#
# 只做一件事：编 libcaihong_slotctl.so → gradle assembleRelease → 校验 payload → 命名 + sha256，
# 可选把产物附到某个 Release。
#
# 前置（workflow 负责，脚本不装）：
#   JDK 21 与 gradle 在 PATH（setup-java / setup-gradle），Android SDK 在 $ANDROID_HOME
# 入参：
#   RELEASE_TAG         要附到的 release tag，留空=只出 artifact
#   GITHUB_REPOSITORY
set -euo pipefail

: "${RELEASE_TAG:=}"
: "${GITHUB_REPOSITORY:=ABC9118/OnePlus-Pad-Pro-DualBoot}"

# ---------------------------------------------------------------------------
# 1) Android SDK：定位 sdkmanager、接受 license、装 platforms/build-tools
# ---------------------------------------------------------------------------
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"
test -d "$SDK" || { echo "::error::找不到 Android SDK 目录：$SDK"; exit 1; }
SDKM="$(find "$SDK/cmdline-tools" -maxdepth 3 -type f -name sdkmanager 2>/dev/null | sort | tail -1)"
test -n "$SDKM" || { echo "::error::$SDK/cmdline-tools 下没有 sdkmanager"; exit 1; }
export ANDROID_HOME="$SDK"
export ANDROID_SDK_ROOT="$SDK"
export PATH="$(dirname "$SDKM"):$PATH"
echo "SDK=$SDK"; echo "sdkmanager=$SDKM"; echo "java=$(java -version 2>&1 | head -1)"; echo "gradle=$(gradle --version | grep '^Gradle' || true)"
yes | "$SDKM" --sdk_root="$SDK" --licenses > /dev/null 2>&1 || true
"$SDKM" --sdk_root="$SDK" --install "platform-tools" "platforms;android-35" "build-tools;35.0.0"
ls -1 "$SDK/platforms" "$SDK/build-tools"

# ---------------------------------------------------------------------------
# 2) 交叉编 libcaihong_slotctl.so
#    有的 ROM（ColorOS repack）没打包 bootctrl HAL；App 现在走 boot 槽互换不调它，
#    但保留编译与打包，回退 A/B 方案时能直接用。
#    gcc-aarch64-linux-gnu 在 24.04 上不会自动带 libc6-dev-arm64-cross，
#    缺了它交叉 gcc 会退到宿主机头文件，报 bits/libc-header-start.h 找不到。
# ---------------------------------------------------------------------------
sudo apt-get update -qq
sudo apt-get install -y --no-install-recommends \
  gcc-aarch64-linux-gnu libc6-dev-arm64-cross linux-libc-dev-arm64-cross
test -f /usr/aarch64-linux-gnu/include/stdio.h \
  || { echo "::error::缺 aarch64 交叉 libc 头，libc6-dev-arm64-cross 没装上"; exit 1; }

cd android_switcher
JNI=app/src/main/jniLibs/arm64-v8a
mkdir -p "$JNI"
aarch64-linux-gnu-gcc -O2 -static -o "$JNI/libcaihong_slotctl.so" \
  app/src/main/cpp/caihong_slotctl.c \
  app/src/main/cpp/bootctrl_impl.c \
  app/src/main/cpp/gpt-utils.c \
  app/src/main/cpp/ufs-bsg.c \
  app/src/main/cpp/crc32.c \
  -Wl,--wrap=gpt_utils_set_xbl_boot_partition
file "$JNI/libcaihong_slotctl.so"
sha256sum "$JNI/libcaihong_slotctl.so"

# ---------------------------------------------------------------------------
# 3) 编 release APK
# ---------------------------------------------------------------------------
gradle :app:assembleRelease --no-daemon --stacktrace

# ---------------------------------------------------------------------------
# 4) 校验 payload + 命名 + 校验和
# ---------------------------------------------------------------------------
APK="$(find app/build/outputs/apk/release -type f -name '*.apk' | head -n1)"
test -n "$APK" || { echo '::error::没找到产出的 apk'; exit 1; }
echo "built: $APK"
unzip -l "$APK" | grep -q 'lib/arm64-v8a/libqbootctl.so' \
  || { echo '::error::APK 里没有 libqbootctl.so（qbootctl 没被打进去）'; exit 1; }

SHA="$(git rev-parse --short HEAD)"
OUT="CaihongSwitcher-${SHA}.apk"
cp "$APK" "$OUT"
sha256sum "$OUT" | tee "$OUT.sha256"
echo "APK=$PWD/$OUT"
echo "APK_SHA256=$(cut -d' ' -f1 "$OUT.sha256")"

# ---------------------------------------------------------------------------
# 5) 附到 Release（RELEASE_TAG 为空则跳过）
# ---------------------------------------------------------------------------
if [ -z "$RELEASE_TAG" ]; then
  echo "RELEASE_TAG 为空，只出 artifact，不发版"
  exit 0
fi
gh release view "$RELEASE_TAG" --repo "$GITHUB_REPOSITORY" > /dev/null 2>&1 \
  || gh release create "$RELEASE_TAG" --repo "$GITHUB_REPOSITORY" \
       --title "$RELEASE_TAG" --notes "CaihongSwitcher $RELEASE_TAG"
gh release upload "$RELEASE_TAG" "$OUT" "$OUT.sha256" --repo "$GITHUB_REPOSITORY" --clobber
echo "已附到 https://github.com/$GITHUB_REPOSITORY/releases/tag/$RELEASE_TAG"
