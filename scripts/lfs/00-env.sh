# SPDX-License-Identifier: BSD-3-Clause
# shellcheck shell=bash
# LFS 构建环境。与宿主工具链环境分开，避免污染。
set -euo pipefail

LFS_SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GNU_LFS_ROOT="$(cd "$LFS_SCRIPTS_DIR/../.." && pwd)"
# shellcheck source=../../config/versions.env
source "$GNU_LFS_ROOT/config/versions.env"

export LFS="$GNU_LFS_ROOT/build/lfs"
export LFS_TGT="${LFS_TGT:-linx64-unknown-linux-gnu}"
export LFS_SOURCES="$LFS_PACKAGES"
export LFS_SRC="$GNU_LFS_ROOT/build/src"
export LFS_BUILD="$GNU_LFS_ROOT/build/lfs-build"
export LFS_TOOLS="$LFS/tools"
export LFS_STAMPS="$GNU_LFS_ROOT/build/lfs-stamps"
export PATH="$LFS_TOOLS/bin:$PATH"
export LC_ALL=POSIX
export LANG=POSIX
export PYTHONDONTWRITEBYTECODE=1
# 隔离宿主机交叉编译与头文件/库搜索环境变量，防止污染 OpenSSL Configure / Kbuild / pkg-config。
unset CROSS_COMPILE ARCH PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR \
  CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH LIBRARY_PATH
# R3：编译并发使用 JOBS（默认自适应宿主核心数；所有 install 显式使用 -j1）。
export MAKEFLAGS="-j$JOBS"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-1767225600}" # 2026-01-01
export TMPDIR="$TMP_ROOT"
export TMP="$TMP_ROOT"
export TEMP="$TMP_ROOT"
umask 022

export LOGS_ROOT
mkdir -p "$LFS" "$LFS_SRC" "$LFS_BUILD" "$LFS_TOOLS" "$LFS_STAMPS" \
  "$LOGS_ROOT/lfs" "$TMP_ROOT"

# 异地工作区自动重定位：当工作区路径变化时自动同步预构建工具链 specs 与元数据。
if [[ -d "$LFS" && -f "$GNU_LFS_ROOT/scripts/relocate-workspace.sh" ]] && \
   [[ "$(cat "$GNU_LFS_ROOT/build/.relocated-workspace" 2>/dev/null || true)" != "$WORKSPACE" ]]; then
  RELOCATE_QUIET=1 bash "$GNU_LFS_ROOT/scripts/relocate-workspace.sh" --quiet
fi

# 策略护栏（R3 / R1 落地约束）：临时目录必须在 $WORKSPACE/tmp 下。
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
die() { log "ERROR: $*" >&2; exit 1; }
require_file() { [[ -f "$1" ]] || die "missing file: $1"; }
require_dir()  { [[ -d "$1" ]] || die "missing dir: $1"; }
require_exec() { [[ -x "$1" ]] || die "missing executable: $1"; }

# LFS 书中的包解压到 $LFS_SRC/<name>；只允许从共享包池取源码。
extract_tarball() {
  local tarball="$1"
  local name
  name="$(basename "$tarball")"
  name="${name%.tar.xz}"; name="${name%.tar.gz}"; name="${name%.tar.bz2}"
  name="${name%.tar}"
  if [[ -d "$LFS_SRC/$name" ]]; then
    log "reusing $LFS_SRC/$name"
    return 0
  fi
  require_file "$LFS_SOURCES/$tarball"
  log "extracting $tarball"
  tar -xf "$LFS_SOURCES/$tarball" -C "$LFS_SRC"
  [[ -d "$LFS_SRC/$name" ]] || die "unexpected tarball layout: $tarball"
}

# Older autotools tarballs do not know linx64. Reuse the patched
# config.sub from the binutils source tree (LFS 13.1 + Linx patch).
lfs_use_linx_config_sub() {
  local dir="$1" f
  local ref="$LFS_SRC/binutils-2.47/config.sub"
  if [[ ! -f "$ref" ]]; then
    ref="$GNU_LFS_ROOT/src/binutils-2.47/config.sub"
  fi
  require_file "$ref"
  rm -f "$dir/config.sub"
  cp "$ref" "$dir/config.sub"
  while IFS= read -r -d '' f; do
    [[ "$f" == "$dir/config.sub" ]] && continue
    rm -f "$f"
    cp "$ref" "$f"
  done < <(find "$dir" -maxdepth 5 \( -type f -o -type l \) -name 'config.sub' -print0 2>/dev/null)
  return 0
}

# Build a simple chapter-6 autotools package with the pass1 cross compiler.
# usage: lfs_build_simple_pkg NAME TARBALL SRCDIR [configure args...]
# The package is installed into $LFS and marked with chapter06-NAME.done.
lfs_build_simple_pkg() {
  local name="$1" tarball="$2" srcdir="$3"
  shift 3
  local stamp="$LFS_STAMPS/chapter06-$name.done"
  if [[ -f "$stamp" ]]; then
    log "already done: $stamp"
    return 0
  fi

  extract_tarball "$tarball"
  local src="$LFS_SRC/$srcdir"
  require_dir "$src"
  lfs_use_linx_config_sub "$src"

  local build="$LFS_BUILD/$name"
  rm -rf "$build"
  mkdir -p "$build"
  cd "$build"

  local triplet
  triplet="x86_64-pc-linux-gnu"

  log "configure $name (host=$LFS_TGT)"
  CC="$LFS_TGT-gcc" CXX="$LFS_TGT-g++" \
  CFLAGS="${CFLAGS--O2 -fPIE}" \
  LDFLAGS="${LDFLAGS--pie}" \
  ac_cv_c_stack_direction=-1 \
  sv_cv_stack_direction=-1 \
  sv_cv_stack_direction_msg="grows down" \
  gl_cv_func_strcasecmp_works=yes \
  gl_cv_func_getopt_posix=yes \
  gl_cv_func_getopt_gnu=yes \
  "$src/configure" \
    --prefix=/usr \
    --host="$LFS_TGT" \
    --build="$triplet" \
    "$@"

  log "build $name"
  make -j"$JOBS"
  log "install $name into $LFS"
  make -j1 DESTDIR="$LFS" install

  touch "$stamp"
}

# 返回有序补丁序列已经应用到 $dir 的最大前缀长度（栈尾反向检测）。
lfs_patch_series_applied_count() {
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

# 幂等应用有序补丁序列：已应用前缀跳过，只应用剩余后缀并记录序列标记。
lfs_apply_patch_series() {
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
  applied="$(lfs_patch_series_applied_count "$dir" "${patches[@]}")"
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
