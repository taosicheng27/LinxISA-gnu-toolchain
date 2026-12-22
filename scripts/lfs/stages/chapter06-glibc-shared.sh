#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# LFS chapter 6: shared glibc + dynamic loader for the Linx target.
#
# The chapter05 stage builds a static-only libc for the pass-1 sysroot.
# LFS chapter 6 needs the standard dynamic setup, so rebuild the same
# 13.1 glibc-2.44 tree with --enable-shared and install libc.so/ld.so
# and Scrt1.o into $LFS.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../../00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

STAMP="$LFS_STAMPS/chapter06-glibc-shared.done"
if [[ -f "$STAMP" ]]; then
  log "already done: $STAMP"
  exit 0
fi

require_file "$LFS_STAMPS/chapter05-glibc.done"
require_file "$LFS_STAMPS/chapter05-gcc-pass1.done"
SRC="$LFS_SRC/glibc-2.44"
require_dir "$SRC"
require_dir "$SRC/sysdeps/linx"
require_file "$LFS/usr/include/asm/unistd.h"

for glibc_patch in "$ROOT"/patches/glibc/*.patch; do
  [[ -e "$glibc_patch" ]] || continue
  [[ "$(basename "$glibc_patch")" == "0001-linx-overlay.patch" ]] && continue
  if patch -Np1 --dry-run -d "$SRC" <"$glibc_patch" >/dev/null 2>&1; then
    log "applying $(basename "$glibc_patch")"
    patch -Np1 -d "$SRC" <"$glibc_patch"
  elif patch -R -Np1 --dry-run -d "$SRC" <"$glibc_patch" >/dev/null 2>&1; then
    log "already applied: $(basename "$glibc_patch")"
  else
    die "glibc patch does not apply: $glibc_patch"
  fi
done

BUILD="$LFS_BUILD/glibc-shared"
rm -rf "$BUILD"
mkdir -p "$BUILD"
cd "$BUILD"

log "configure glibc (shared, host $LFS_TGT)"
CC="$LFS_TGT-gcc" \
"$SRC/configure" \
  --host="$LFS_TGT" \
  --build="$(cd "$SRC" && ./scripts/config.guess)" \
  --prefix=/usr \
  --enable-kernel=5.4 \
  --with-headers="$LFS/usr/include" \
  --disable-nls \
  --disable-werror \
  --disable-nscd \
  --disable-timezone-tools \
  --enable-shared

log "build shared glibc"
make -j1 CXX=

# glibc 2.44's manual/stamp-summary depends on pkgvers.texi; a fresh tree
# can reach install before the manual directory has generated it.
log "generate manual/pkgvers.texi"
make -j1 CXX= "$BUILD/manual/pkgvers.texi"

log "install shared glibc into $LFS"
make -j1 DESTDIR="$LFS" install CXX=

require_file "$LFS/lib/ld-linux-linx64.so.1"
require_file "$LFS/usr/lib/Scrt1.o"
require_file "$LFS/lib/libc.so.6"

touch "$STAMP"
