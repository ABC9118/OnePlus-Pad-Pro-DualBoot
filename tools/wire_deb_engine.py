#!/usr/bin/env python3
"""给 .github/workflows/main.yml 加一个 rootfs_engine 开关（legacy | deb）

用法： python3 tools/wire_deb_engine.py

做了 10 处改动，每处都断言命中次数，一处对不上就整体失败：
  1. 新增 dispatch 输入 rootfs_engine（默认 legacy，发布路径不变）
  2. summary 里加一行「rootfs 装配」
  3. kernel job 在 deb 模式下跳过（内核/模块/固件由 caihong-kernel 包提供）
  4. 内核 artifact 的解析/下载/落盘三步在 deb 模式下跳过
  5. Arch 参考镜像在 deb 模式下不下载（省 2.5 GB）
  6. 新增一步拉 caihong-debs artifact
  7. 构建步骤按模式分流：legacy 走 build_ubuntu_kde.sh，deb 走 build_rootfs.sh
  8. 构建后「换自编内核模块」在 deb 模式跳过
  9. 打包步骤按模式分流：deb 模式跑 scripts/pack_rootfs.sh
"""
import pathlib
import sys

P = pathlib.Path(".github/workflows/main.yml")

INPUT_ANCHOR = """      build_target:
        description: 'all=内核+rootfs；kernel=只编内核；rootfs=只打 rootfs（复用已有内核）'
        type: choice
        required: true
        default: 'all'
        options:
          - 'all'
          - 'kernel'
          - 'rootfs'
"""

INPUT_NEW = INPUT_ANCHOR + """      rootfs_engine:
        description: 'rootfs 装配方式：legacy=旧单体脚本（默认，发布路径不变）；deb=dpkg 装配版 scripts/build_rootfs.sh'
        type: choice
        required: true
        default: 'legacy'
        options:
          - 'legacy'
          - 'deb'
"""

SUMMARY_OLD = """            echo "| 内核来源 | \\`${{ inputs.kernel_mode || 'build' }}\\` |"
"""
SUMMARY_NEW = SUMMARY_OLD + """            echo "| rootfs 装配 | \\`${{ inputs.rootfs_engine || 'legacy' }}\\` |"
"""

KERNEL_IF_OLD = """    if: inputs.build_target == 'kernel' || (inputs.build_target != 'rootfs' && inputs.kernel_mode != 'reuse')
"""
KERNEL_IF_NEW = """    if: inputs.rootfs_engine != 'deb' && (inputs.build_target == 'kernel' || (inputs.build_target != 'rootfs' && inputs.kernel_mode != 'reuse'))
"""

KSRC_IF_OLD = """        if: needs.kernel.result == 'skipped'
        env:
          GH_TOKEN: ${{ github.token }}
          EXPLICIT_RUN_ID: ${{ inputs.kernel_run_id }}
"""
KSRC_IF_NEW = """        if: needs.kernel.result == 'skipped' && inputs.rootfs_engine != 'deb'
        env:
          GH_TOKEN: ${{ github.token }}
          EXPLICIT_RUN_ID: ${{ inputs.kernel_run_id }}
"""

KDOWNLOAD_OLD = """        if: needs.kernel.result == 'skipped'
        with:
          name: kernel-output
"""
KDOWNLOAD_NEW = """        if: needs.kernel.result == 'skipped' && inputs.rootfs_engine != 'deb'
        with:
          name: kernel-output
"""

KSTAGE_OLD = """      - name: Stage kernel artifacts
        run: |
"""
KSTAGE_NEW = """      - name: Stage kernel artifacts
        if: inputs.rootfs_engine != 'deb'
        run: |
"""

ARCH_OLD = """      - name: Download Arch reference rootfs
        run: |
"""
ARCH_NEW = """      - name: Download Arch reference rootfs
        if: inputs.rootfs_engine != 'deb'
        run: |
"""

BUILD_OLD = """      - name: Build KDE Plasma rootfs
        run: |
          set -o pipefail
          sudo -E ARCH_RAW=/var/cache/arch.raw.img \\
            BASE_TARBALL="$BASE_TARBALL" \\
            PLATFORM_TAR="$PWD/deploy/boot/caihong-platform-assets.tar.zst" \\
            bash scripts/build_ubuntu_kde.sh "$UBUNTU_VER" 2>&1 \\
            | tee "$RUNNER_TEMP/rootfs-build.log"
"""
BUILD_NEW = """      - name: Fetch caihong debs
        if: inputs.rootfs_engine == 'deb'
        env:
          GH_TOKEN: ${{ github.token }}
        run: |
          set -euo pipefail
          # 取最近一次 p1-debs 产出的 caihong-debs（优先同分支），deb 模式不再自己编包
          gh api "/repos/$GITHUB_REPOSITORY/actions/artifacts?name=caihong-debs&per_page=100" > /tmp/arts.json
          export BR="$GITHUB_REF_NAME"
          RID="$(jq -r '
            [ .artifacts[] | select(.expired == false) ]
            | sort_by(.created_at) | reverse
            | ([ .[] | select(.workflow_run.head_branch == env.BR) ][0] // .[0])
            | if . == null then "" else .workflow_run.id end
          ' /tmp/arts.json)"
          [ -n "$RID" ] || { echo "::error::没有未过期的 caihong-debs artifact，先跑一次 p1-debs"; exit 1; }
          gh run download "$RID" -n caihong-debs -D dist
          echo "deb 来源 run: $RID，共 $(ls -1 dist | wc -l) 个包"
          {
            echo "### rootfs 装配方式"
            echo
            echo "\\`deb\\`（dpkg 装配，包来自 run \\`$RID\\`，共 $(ls -1 dist | wc -l) 个）"
          } >> "$GITHUB_STEP_SUMMARY"

      - name: Build KDE Plasma rootfs
        run: |
          set -o pipefail
          if [ "${{ inputs.rootfs_engine }}" = "deb" ]; then
            # 内核模块/固件/传感器/相机/VA-API 全部由 dist/*.deb 提供，不需要 Arch 参考镜像，
            # 也不需要在构建后替换模块树（caihong-kernel 已把 vermagic 钉死）
            sudo -E BASE_TARBALL="$BASE_TARBALL" DEB_DIR="$PWD/dist" \\
              bash scripts/build_rootfs.sh 2>&1 | tee "$RUNNER_TEMP/rootfs-build.log"
          else
            sudo -E ARCH_RAW=/var/cache/arch.raw.img \\
              BASE_TARBALL="$BASE_TARBALL" \\
              PLATFORM_TAR="$PWD/deploy/boot/caihong-platform-assets.tar.zst" \\
              bash scripts/build_ubuntu_kde.sh "$UBUNTU_VER" 2>&1 \\
              | tee "$RUNNER_TEMP/rootfs-build.log"
          fi
"""

SWAP_OLD = """      # 上面那步会把 Arch 参考镜像里的同名内核模块带进来，必须换成这次编的
      - name: Swap in freshly built kernel modules
        run: |
"""
SWAP_NEW = """      # 上面那步会把 Arch 参考镜像里的同名内核模块带进来，必须换成这次编的
      # （deb 模式没有这一步：模块树由 caihong-kernel 包提供，vermagic 钉死）
      - name: Swap in freshly built kernel modules
        if: inputs.rootfs_engine != 'deb'
        run: |
"""

PACK_OLD = """      - name: Repack and verify rootfs
        run: |
          set -o pipefail
          sudo -E ARCH_RAW=/var/cache/arch.raw.img \\
            bash scripts/legacy/fast_pack_and_verify.sh 2>&1 | tee -a "$RUNNER_TEMP/rootfs-build.log"
"""
PACK_NEW = """      - name: Repack and verify rootfs
        run: |
          set -o pipefail
          if [ "${{ inputs.rootfs_engine }}" = "deb" ]; then
            sudo -E bash scripts/pack_rootfs.sh 2>&1 | tee -a "$RUNNER_TEMP/rootfs-build.log"
          else
            sudo -E ARCH_RAW=/var/cache/arch.raw.img \\
              bash scripts/legacy/fast_pack_and_verify.sh 2>&1 | tee -a "$RUNNER_TEMP/rootfs-build.log"
          fi
"""

PAIRS = [
    ("input", INPUT_ANCHOR, INPUT_NEW),
    ("summary", SUMMARY_OLD, SUMMARY_NEW),
    ("kernel-if", KERNEL_IF_OLD, KERNEL_IF_NEW),
    ("ksrc-if", KSRC_IF_OLD, KSRC_IF_NEW),
    ("kdownload-if", KDOWNLOAD_OLD, KDOWNLOAD_NEW),
    ("kstage-if", KSTAGE_OLD, KSTAGE_NEW),
    ("arch-if", ARCH_OLD, ARCH_NEW),
    ("build-branch", BUILD_OLD, BUILD_NEW),
    ("swap-if", SWAP_OLD, SWAP_NEW),
    ("pack-branch", PACK_OLD, PACK_NEW),
]


def main() -> int:
    if not P.is_file():
        print(f"ERROR: 缺 {P}", file=sys.stderr)
        return 2
    t = P.read_text(encoding="utf-8")
    for name, old, new in PAIRS:
        got = t.count(old)
        if got != 1:
            raise SystemExit(f"[wire] {name}: 期望命中 1 次，实际 {got} 次")
        t = t.replace(old, new, 1)
    P.write_text(t, encoding="utf-8")
    print(f"[wire] 改写完成，{len(t.splitlines())} 行")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
