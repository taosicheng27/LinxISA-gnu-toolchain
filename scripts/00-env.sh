# SPDX-License-Identifier: BSD-3-Clause
# shellcheck shell=bash
# 通用环境；source 本文件后使用。
set -euo pipefail

GNU_LFS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../config/versions.env
source "$GNU_LFS_ROOT/config/versions.env"

export LC_ALL=C
export LANG=C
export PYTHONDONTWRITEBYTECODE=1
# 隔离宿主机交叉编译与头文件/库搜索环境变量，防止污染 OpenSSL Configure / Kbuild / pkg-config。
unset CROSS_COMPILE ARCH PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR \
  CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH LIBRARY_PATH
export PATH="$LLVM_BIN:$PATH"
# R3：编译并发使用 JOBS（默认自适应宿主核心数；MAX_JOBS 可设上限）。
export MAKEFLAGS="-j$JOBS"
# R1 落地约束：系统 /tmp 是 tmpfs；把一切临时文件钉在 $WORKSPACE/tmp。
export TMPDIR="$TMP_ROOT"
export TMP="$TMP_ROOT"
export TEMP="$TMP_ROOT"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-1767225600}"

export LOGS_ROOT
mkdir -p "$GNU_LFS_ROOT/manifest" "$LOGS_ROOT" "$TMP_ROOT"

# 异地工作区自动重定位：当工作区路径变化时自动同步预构建工具链 specs 与元数据。
if [[ -d "$GNU_LFS_ROOT/build/lfs" && -f "$GNU_LFS_ROOT/scripts/relocate-workspace.sh" ]] && \
   [[ "$(cat "$GNU_LFS_ROOT/build/.relocated-workspace" 2>/dev/null || true)" != "$WORKSPACE" ]]; then
  RELOCATE_QUIET=1 bash "$GNU_LFS_ROOT/scripts/relocate-workspace.sh" --quiet
fi

# 策略护栏：临时目录根必须是 $WORKSPACE/tmp，且 TMPDIR 只能在其下。
if [[ "$TMP_ROOT" != "$WORKSPACE/tmp" ]]; then
  echo "ERROR: TMP_ROOT=$TMP_ROOT，必须是 \$WORKSPACE/tmp" >&2; exit 1
fi
for _v in TMPDIR TMP TEMP; do
  case "${!_v}" in
    "$TMP_ROOT"|"$TMP_ROOT"/*) ;;
    *) echo "ERROR: $_v=${!_v} 不在 $TMP_ROOT 下" >&2; exit 1 ;;
  esac
done
if [[ -n "${MAX_JOBS:-}" ]] && (( JOBS > MAX_JOBS )); then
  echo "ERROR: JOBS=$JOBS 超过上限 MAX_JOBS=$MAX_JOBS" >&2
  exit 1
fi

log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
warn() { printf '[%s] WARN: %s\n' "$(date '+%F %T')" "$*" >&2; }
die() { log "ERROR: $*" >&2; exit 1; }

require_file() { [[ -f "$1" ]] || die "missing file: $1"; }
require_dir()  { [[ -d "$1" ]] || die "missing dir: $1"; }
require_exec() { [[ -x "$1" ]] || die "missing executable: $1"; }

# 返回有序补丁序列已经应用到 $dir 的最大前缀长度（优先读取补丁序列标记文件，回退至零模糊度栈尾反向校验）。
patch_series_applied_count() {
  local dir="$1"
  shift
  local -a patches=("$@")
  local stamp="$dir/.linx-patches-applied"
  local count=0 i base sha
  if [[ -f "$stamp" ]]; then
    for ((i = 0; i < ${#patches[@]}; i++)); do
      base="$(basename "${patches[$i]}")"
      sha="$(sha256sum "${patches[$i]}" | awk '{print $1}')"
      if grep -Fxq "${sha}  ${base}" "$stamp" 2>/dev/null; then
        count=$((i + 1))
      else
        break
      fi
    done
    printf '%s\n' "$count"
    return 0
  fi
  for ((i = ${#patches[@]} - 1; i >= 0; i--)); do
    if patch -d "$dir" -p1 -F0 --dry-run --reverse --force --silent <"${patches[$i]}" >/dev/null 2>&1; then
      printf '%s\n' "$((i + 1))"
      return 0
    fi
  done
  printf '0\n'
}

# 幂等应用有序补丁序列：跳过已应用前缀，仅应用剩余后缀并记录序列标记。
apply_patch_series() {
  local label="$1" dir="$2"
  shift 2
  local -a patches=("$@")
  local stamp="$dir/.linx-patches-applied"
  local applied i p base sha
  if ((${#patches[@]} == 0)); then
    log "$label: no patches to apply"
    return 0
  fi
  require_dir "$dir"
  applied="$(patch_series_applied_count "$dir" "${patches[@]}")"
  for ((i = 0; i < ${#patches[@]}; i++)); do
    p="${patches[$i]}"
    base="$(basename "$p")"
    sha="$(sha256sum "$p" | awk '{print $1}')"
    if ((i < applied)); then
      log "$label: already applied $base"
    else
      log "$label: applying $base"
      patch -d "$dir" -p1 --forward --batch --silent <"$p" \
        || die "$label: patch failed: $p"
    fi
    if [[ ! -f "$stamp" ]] || ! grep -Fxq "${sha}  ${base}" "$stamp" 2>/dev/null; then
      printf '%s  %s\n' "$sha" "$base" >>"$stamp"
    fi
  done
}
