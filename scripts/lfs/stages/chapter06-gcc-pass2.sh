#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# LFS 6.3: gcc pass 2 (native linx compiler, built with the pass1 cross
# compiler).  This is the first compiler that runs on linx itself; the
# build is a Canadian cross, so CC_FOR_BUILD stays the host compiler.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../../00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

STAMP="$LFS_STAMPS/chapter06-gcc-pass2.done"
if [[ -f "$STAMP" ]]; then
  log "already done: $STAMP"
  exit 0
fi

for s in chapter05-gcc-pass1 chapter05-glibc chapter05-libstdcxx \
	 chapter06-binutils-pass2 chapter06-glibc-shared \
	 chapter06-gmp chapter06-mpfr chapter06-mpc; do
  require_file "$LFS_STAMPS/$s.done"
done

extract_tarball gcc-16.2.0.tar.xz
SRC="$LFS_SRC/gcc-16.2.0"
require_dir "$SRC"
require_dir "$LFS/usr/include"
require_file "$LFS/usr/bin/as"
require_file "$LFS/usr/bin/ld"

# gcc-pass2 shares the patched source tree with gcc-pass1.  Patch 0001 and
# 0002 overlap in gcc/config/linx/linx.h, so individual reverse checks are
# ambiguous; the series marker written by gcc-pass1 records that the whole
# series is already in place.
PATCH_MARKER="$SRC/.linx-gcc-patches-applied"
if [[ ! -f "$PATCH_MARKER" ]]; then
  for patch_file in "$GNU_LFS_ROOT"/patches/gcc/*.patch; do
    [[ -e "$patch_file" ]] || continue
    if patch -Np1 --dry-run -d "$SRC" <"$patch_file" >/dev/null 2>&1; then
      log "applying $(basename "$patch_file")"
      patch -Np1 -d "$SRC" <"$patch_file"
    elif patch -R -Np1 --dry-run -d "$SRC" <"$patch_file" >/dev/null 2>&1; then
      log "already applied: $(basename "$patch_file")"
    else
      die "gcc patch does not apply: $patch_file"
    fi
  done
  touch "$PATCH_MARKER"
else
  log "gcc patch series already applied: $PATCH_MARKER"
fi

BUILD="$LFS_BUILD/gcc-pass2"
rm -rf "$BUILD"
mkdir -p "$BUILD"
cd "$BUILD"

build_triplet="$(cd "$SRC" && ./config.guess)"
log "configure gcc pass2 (build=$build_triplet host=$LFS_TGT)"
CC_FOR_BUILD=/usr/bin/gcc \
CXX_FOR_BUILD=/usr/bin/g++ \
CC="$LFS_TGT-gcc" \
CXX="$LFS_TGT-g++" \
AR="$LFS_TGT-ar" \
AR_FOR_TARGET="$LFS_TGT-ar" \
RANLIB="$LFS_TGT-ranlib" \
RANLIB_FOR_TARGET="$LFS_TGT-ranlib" \
CFLAGS="-O2 -fPIE" \
LDFLAGS="-pie" \
"$SRC/configure" \
  --prefix=/usr \
  --build="$build_triplet" \
  --host="$LFS_TGT" \
  --target="$LFS_TGT" \
  --with-glibc-version=2.44 \
  --with-sysroot="$LFS" \
  --with-build-sysroot="$LFS" \
  --with-native-system-header-dir=/usr/include \
  --with-gmp="$LFS/usr" \
  --with-mpfr="$LFS/usr" \
  --with-mpc="$LFS/usr" \
  --enable-languages=c,c++ \
  --enable-shared \
  --enable-host-pie \
  --enable-threads=posix \
  --disable-multilib \
  --disable-bootstrap \
  --disable-nls \
  --disable-werror \
  --disable-fixincludes \
  --disable-libatomic \
  --disable-libgomp \
  --disable-libquadmath \
  --disable-libsanitizer \
  --disable-libssp \
  --disable-libvtv \
  --disable-libstdcxx-pch

log "build gcc pass2"
make -j"$JOBS"

log "install gcc pass2 into $LFS"
make -j1 DESTDIR="$LFS" install

require_file "$LFS/usr/bin/gcc"
require_file "$LFS/usr/bin/g++"
touch "$STAMP"
