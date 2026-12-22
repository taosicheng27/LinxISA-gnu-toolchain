#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# 构建 LinxISA GNU GCC（all-gcc：cc1 等）。
# 输入：vendor/lfs13.1sd/gcc-16.2.0.tar.xz + patches/gcc/*.patch
# 输出：build/gcc-linx/gcc/cc1
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=./00-env.sh
source "$ROOT/scripts/00-env.sh"

SRC="$GNU_LFS/src/gcc-16.2.0"
BUILD="$GNU_LFS/build/gcc-linx"
LOG="$LOGS_ROOT/gcc-linx.log"
FORCE=0
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    -h|--help) echo "usage: build-gcc.sh [--force]"; exit 0 ;;
    *) die "unknown argument: $arg" ;;
  esac
done

if (( FORCE == 0 )) && [[ ! -f "$BUILD/Makefile" && -x "$BUILD/gcc/cc1" ]]; then
  log "reusing existing prebuilt cc1: $BUILD/gcc/cc1 (use --force to rebuild from source)"
  exit 0
fi
if (( FORCE )); then
  rm -rf "$BUILD"
fi

gcc_patches=()
for patch_file in "$GNU_LFS"/patches/gcc/*.patch; do
  [[ -f "$patch_file" ]] && gcc_patches+=("$patch_file")
done
((${#gcc_patches[@]} > 0)) || die "no GCC patches found under $GNU_LFS/patches/gcc"

require_file "$LFS_PACKAGES/gcc-16.2.0.tar.xz"
require_file "$LFS_PACKAGES/gmp-6.3.0.tar.xz"
require_file "$LFS_PACKAGES/mpfr-4.2.2.tar.xz"
require_file "$LFS_PACKAGES/mpc-1.4.1.tar.xz"
mkdir -p "$GNU_LFS/src" "$LOGS_ROOT"

if [[ ! -d "$SRC" ]]; then
  log "extracting gcc-16.2.0"
  tar -xf "$LFS_PACKAGES/gcc-16.2.0.tar.xz" -C "$GNU_LFS/src"
fi

for pkg_pair in "gmp:gmp-6.3.0.tar.xz:gmp-6.3.0" \
                "mpfr:mpfr-4.2.2.tar.xz:mpfr-4.2.2" \
                "mpc:mpc-1.4.1.tar.xz:mpc-1.4.1"; do
  IFS=: read -r subdir tarball extracted <<<"$pkg_pair"
  if [[ ! -d "$SRC/$subdir" ]]; then
    log "extracting $tarball -> gcc-16.2.0/$subdir"
    rm -rf "$SRC/$extracted"
    tar -xf "$LFS_PACKAGES/$tarball" -C "$SRC"
    mv "$SRC/$extracted" "$SRC/$subdir"
  fi
done

apply_patch_series "gcc-16.2.0" "$SRC" "${gcc_patches[@]}"

if [[ ! -f "$BUILD/Makefile" ]]; then
  log "configuring"
  mkdir -p "$BUILD"
  (
    cd "$BUILD"
    "$SRC/configure" \
      --target=linx64-unknown-linux-gnu \
      --disable-bootstrap --disable-multilib --disable-nls \
      --disable-libssp --disable-libquadmath --disable-libgomp \
      --disable-libatomic --disable-libvtv --disable-libsanitizer \
      --without-isl --with-system-zlib \
      --prefix="$GNU_LFS/out/gcc" \
      --enable-languages=c,lto \
      --program-transform-name=s'&^&linx64-unknown-linux-gnu-&' \
      --disable-year2038
  ) >>"$LOG" 2>&1 || die "configure failed; see $LOG"
fi

log "building all-gcc (-j$JOBS)"
make -C "$BUILD" -j"$JOBS" all-gcc >>"$LOG" 2>&1 \
  || die "build failed; see $LOG"

log "cc1: $BUILD/gcc/cc1"
