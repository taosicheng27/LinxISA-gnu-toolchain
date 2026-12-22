#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# LFS 5.5: GCC pass 1 (cross compiler, C/C++) + target libgcc.
# libstdc++ is built later by chapter05-libstdcxx once glibc headers exist.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../../00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

STAMP="$LFS_STAMPS/chapter05-gcc-pass1.done"
if [[ -f "$STAMP" ]]; then
  log "already done: $STAMP"
  exit 0
fi

extract_tarball gcc-16.2.0.tar.xz
SRC="$LFS_SRC/gcc-16.2.0"
require_dir "$SRC"

# The Linx backend plus the libgcc bits (sfp-machine, soft-fp fragments,
# config.host case) live in the single port patch.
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

BUILD="$LFS_BUILD/gcc-pass1"
rm -rf "$BUILD"
mkdir -p "$BUILD"
cd "$BUILD"

log "configure gcc pass1"
"$SRC/configure" \
  --target="$LFS_TGT" \
  --prefix="$LFS_TOOLS" \
  --with-glibc-version=2.44 \
  --with-sysroot="$LFS" \
  --with-newlib \
  --without-headers \
  --disable-nls \
  --disable-shared \
  --disable-multilib \
  --disable-threads \
  --disable-libatomic \
  --disable-libgomp \
  --disable-libquadmath \
  --disable-libssp \
  --disable-libvtv \
  --disable-year2038 \
  --enable-languages=c,c++

log "build gcc pass1 (all-gcc + target libgcc)"
make -j"$JOBS" all-gcc all-target-libgcc
make -j1 install-gcc install-target-libgcc

# GCC pass1 is configured --without-headers (glibc is not built yet), so its
# installed <limits.h> contains only glimits.h.  Once glibc installs its own
# <limits.h>, the compiler header must delegate to it through
# limitx.h/limity.h (via syslimits.h/include_next); otherwise MB_LEN_MAX
# remains 1 and glibc's fortified <bits/stdlib.h> rejects the build.
# Install the delegating wrapper explicitly so later chapters see glibc's
# MB_LEN_MAX (16).
for incdir in "$LFS_TOOLS"/lib/gcc/"$LFS_TGT"/*/include; do
  [[ -d "$incdir" ]] || continue
  cat "$SRC/gcc/limitx.h" "$SRC/gcc/glimits.h" "$SRC/gcc/limity.h" > "$incdir/limits.h"
done

# With --disable-shared the DWARF unwinder is folded into libgcc.a and no
# libgcc_eh.a is produced.  glibc (and static user links) still pass
# -lgcc_eh, so install a stub archive; the symbols come from libgcc.a.
libgcc_dir="$(dirname "$("$LFS_TOOLS/bin/$LFS_TGT-gcc" -print-libgcc-file-name)")"
echo 'int __libgcc_eh_dummy;' > eh_dummy.c
"$LFS_TOOLS/bin/$LFS_TGT-gcc" -c eh_dummy.c -o eh_dummy.o
"$LFS_TOOLS/bin/$LFS_TGT-ar" rcs "$libgcc_dir/libgcc_eh.a" eh_dummy.o
rm -f eh_dummy.c eh_dummy.o

touch "$STAMP"
