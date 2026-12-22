#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# LFS 6.x: GMP for the target compiler (static, generic C).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../../00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

STAMP="$LFS_STAMPS/chapter06-gmp.done"
[[ -f "$STAMP" ]] && { log "already done: $STAMP"; exit 0; }
require_file "$LFS_STAMPS/chapter06-binutils-pass2.done"
require_file "$LFS_STAMPS/chapter06-glibc-shared.done"

extract_tarball gmp-6.3.0.tar.xz
SRC="$LFS_SRC/gmp-6.3.0"
lfs_use_linx_config_sub "$SRC"
BUILD="$LFS_BUILD/gmp-6.3.0"
rm -rf "$BUILD"; mkdir -p "$BUILD"; cd "$BUILD"
triplet="x86_64-pc-linux-gnu"

log "configure gmp (host=$LFS_TGT)"
CC="$LFS_TGT-gcc" CXX="$LFS_TGT-g++" \
CFLAGS="-O2 -fPIE" \
"$SRC/configure" \
  --prefix=/usr \
  --host="$LFS_TGT" \
  --build="$triplet" \
  --disable-shared --enable-static \
  --disable-assembly --disable-cxx

log "build gmp"
make -j"$JOBS"
log "install gmp into $LFS"
make -j1 DESTDIR="$LFS" install

require_file "$LFS/usr/lib/libgmp.a"
require_file "$LFS/usr/include/gmp.h"
touch "$STAMP"
