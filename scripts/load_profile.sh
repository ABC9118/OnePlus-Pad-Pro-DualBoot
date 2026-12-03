#!/usr/bin/env bash
# ============================================================================
# 一加平板 Pro (caihong) — 构建 profile 加载器
#
# 把「某个 Ubuntu 版本相关的全部常量」收进 scripts/profiles/<ver>.env，
# 让 .github/workflows/main.yml 里不再出现任何
#   ubuntu24 / ubuntu26 / noble / resolute / 24.04 / 26.04 / 产物文件名
# 的硬编码。加一个新版本 = 加一个 env 文件，不用改 workflow。
#
# 用法（workflow 里 source，变量会同时写进 $GITHUB_ENV 供后续步骤使用）：
#     source scripts/load_profile.sh
#     load_caihong_profile 26.04
#
# 用法（本地只想看看常量）：
#     bash scripts/load_profile.sh 26.04
#
# 用法（本地想自己跑构建）：
#     eval "$(bash scripts/load_profile.sh 26.04)"
# ============================================================================

# 十个必填常量，顺序即写入 $GITHUB_ENV 的顺序
CAIHONG_PROFILE_KEYS=(
    UBUNTU_VER
    VER_SLUG
    DIST_SUITE
    BASE_DIR
    ENTRY
    PACK_ENTRY
    RAW_IMG
    SPARSE_IMG
    IMG_TITLE
    RELEASE_TITLE
)

_pf_die() { echo "[profile] $*" >&2; return 1; }

load_caihong_profile() {
    local ver="${1:-}"
    local root f k v

    [ -n "$ver" ] || { _pf_die "用法: load_caihong_profile <24.04|26.04>"; return 1; }

    root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    f="$root/scripts/profiles/$ver.env"

    [ -f "$f" ] || {
        echo "[profile] 未知版本 '$ver'，可用版本：" >&2
        ls -1 "$root/scripts/profiles" 2>/dev/null | sed 's/\.env$//' | tr '\n' ' ' >&2 || true
        echo >&2
        return 1
    }

    # profile 文件只允许是纯 KEY=VALUE 赋值（没有命令、没有 $(...)），
    # 这里先挡一道，避免以后有人把可执行内容塞进 profile
    if grep -nE '[$`]' "$f" | grep -vE '^[0-9]+:\s*#'; then
        _pf_die "$f 里出现了 \$ 或反引号，profile 必须是纯赋值"
        return 1
    fi

    # shellcheck disable=SC1090
    . "$f"

    for k in "${CAIHONG_PROFILE_KEYS[@]}"; do
        eval 'v="${'"$k"':-}"'
        [ -n "$v" ] || { _pf_die "$f 缺少 $k"; return 1; }
        export "$k"
    done
    unset v

    [ "$UBUNTU_VER" = "$ver" ] || {
        _pf_die "$f 里 UBUNTU_VER=$UBUNTU_VER，与请求的 $ver 不一致"
        return 1
    }

    [ -f "$root/$ENTRY" ] || { _pf_die "入口脚本不存在：$ENTRY"; return 1; }
    [ -f "$root/$PACK_ENTRY" ] || { _pf_die "打包入口不存在：$PACK_ENTRY"; return 1; }

    # 产物名必须和版本号对得上，否则会把 24.04 的镜像当 26.04 发布出去
    local major="${UBUNTU_VER%%.*}"
    case "$SPARSE_IMG" in
        "caihong-ubuntu$major-"*) : ;;
        *) _pf_die "SPARSE_IMG=$SPARSE_IMG 与 UBUNTU_VER=$UBUNTU_VER 不匹配（应以 caihong-ubuntu$major- 开头）"; return 1 ;;
    esac
    case "$RAW_IMG" in
        *"ubuntu${major}_kde_raw.img"*) : ;;
        *) _pf_die "RAW_IMG=$RAW_IMG 与 UBUNTU_VER=$UBUNTU_VER 不匹配（应含 ubuntu${major}_kde_raw.img）"; return 1 ;;
    esac

    export CAIHONG_PROFILE_ROOT="$root"
    export CAIHONG_PROFILE_FILE="$f"

    # 写进 $GITHUB_ENV，后续所有 step 的 run/with 都能直接用 $SPARSE_IMG 之类
    if [ -n "${GITHUB_ENV:-}" ]; then
        for k in "${CAIHONG_PROFILE_KEYS[@]}"; do
            eval 'v="${'"$k"'}"'
            printf '%s=%s\n' "$k" "$v" >> "$GITHUB_ENV"
        done
        unset v
    fi

    return 0
}

# 直接执行（而不是被 source）时，把常量按 export 语句打印出来
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
    set -euo pipefail
    load_caihong_profile "${1:-}"
    for k in "${CAIHONG_PROFILE_KEYS[@]}"; do
        eval 'printf "export %s=%q\n" "$k" "${'"$k"'}"'
    done
fi
