#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# LFS 5.5: Glibc (Linx overlay on 13.1's glibc-2.44), static bring-up.
#
# The overlay comes from the reference fork (sysdeps/linx plus
# sysdeps/unix/sysv/linux/linx) with the PTO ISA note bumped to 0.58.6 and
# This stage builds the pass1 static libc (--disable-shared) prior to
# chapter06-glibc-shared building the shared libc.so.6 and dynamic loader.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../../00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

STAMP="$LFS_STAMPS/chapter05-glibc.done"
if [[ -f "$STAMP" ]]; then
  log "already done: $STAMP"
  exit 0
fi

extract_tarball glibc-2.44.tar.xz
SRC="$LFS_SRC/glibc-2.44"
require_dir "$SRC"

overlay_patch="$GNU_LFS_ROOT/patches/glibc/0001-linx-overlay.patch"
require_file "$overlay_patch"
if [[ ! -d "$SRC/sysdeps/linx" ]]; then
  log "applying $(basename "$overlay_patch")"
  patch -p1 -d "$SRC" <"$overlay_patch"
fi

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

# The kernel UAPI headers were installed by chapter05-linux-headers.
require_file "$LFS/usr/include/asm/unistd.h"

BUILD="$LFS_BUILD/glibc"
rm -rf "$BUILD"
mkdir -p "$BUILD"
cd "$BUILD"

log "configure glibc (static, host $LFS_TGT)"
# The pass-1 compiler is built --disable-shared and has no static libgcc_s;
# later chapter-6 stages install libgcc_s.so into the same sysroot, which
# would otherwise make this probe succeed and break the static-only build.
CC="$LFS_TGT-gcc" libc_cv_have_libgcc_s=no \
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
  --disable-shared

log "build glibc"
# glibc's generated headers (libc-modules.h & co.) have ordering races in
# parallel builds on new ports; the reference fork hit the same and retried
# serially.  Build glibc single-threaded.
# CXX= keeps support/Makefile on the C variant of links-dso-program: the
# pass-1 compiler is C-only, and configure would otherwise pick the host g++.
make -j1 CXX=

log "install glibc into $LFS"
make -j1 DESTDIR="$LFS" install CXX=

touch "$STAMP"
