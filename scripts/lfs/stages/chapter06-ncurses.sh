#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# LFS 6.x: ncurses (target libs + host tic for terminfo).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../../00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

STAMP="$LFS_STAMPS/chapter06-ncurses.done"
[[ -f "$STAMP" ]] && { log "already done: $STAMP"; exit 0; }
require_file "$LFS_STAMPS/chapter06-glibc-shared.done"

extract_tarball ncurses-6.6.tar.gz
SRC="$LFS_SRC/ncurses-6.6"
lfs_use_linx_config_sub "$SRC"
BUILD="$LFS_BUILD/ncurses"
rm -rf "$BUILD"; mkdir -p "$BUILD"; cd "$BUILD"

log "configure ncurses (host=$LFS_TGT)"
CC="$LFS_TGT-gcc" CXX="$LFS_TGT-g++" \
CFLAGS="-O2 -fPIE" LDFLAGS="-pie" \
ac_cv_c_stack_direction=-1 \
sv_cv_stack_direction=-1 \
sv_cv_stack_direction_msg="grows down" \
"$SRC/configure" \
  --prefix=/usr \
  --host="$LFS_TGT" \
  --build=x86_64-pc-linux-gnu \
  --with-build-cc=/usr/bin/gcc \
  --mandir=/usr/share/man \
  --with-manpages \
  --with-shared \
  --without-debug \
  --without-normal \
  --enable-widec \
  --disable-stripping \
  --enable-pc-files \
  --with-pkg-config-libdir=/usr/lib/pkgconfig \
  --with-termlib \
  --without-ada \
  --disable-nls

log "build ncurses"
make -j"$JOBS"
log "install ncurses into $LFS"
make -j1 DESTDIR="$LFS" install

require_file "$LFS/usr/lib/libncursesw.so"
touch "$STAMP"
