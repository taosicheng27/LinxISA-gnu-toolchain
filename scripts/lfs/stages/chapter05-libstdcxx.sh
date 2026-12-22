#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# LFS 5.5: target libstdc++ (static) from the GCC pass1 build tree.
#
# LFS builds gcc-pass1 first (all-gcc + target libgcc), installs glibc, and
# only then builds target libstdc++ because the C++ library needs the target
# libc headers and crt files.  The pass1 build tree is intentionally reused.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../../00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

STAMP="$LFS_STAMPS/chapter05-libstdcxx.done"
if [[ -f "$STAMP" ]]; then
  log "already done: $STAMP"
  exit 0
fi

require_file "$LFS_STAMPS/chapter05-gcc-pass1.done"
require_file "$LFS_STAMPS/chapter05-glibc.done"
BUILD="$LFS_BUILD/gcc-pass1"
require_dir "$BUILD"
require_exec "$BUILD/gcc/xg++"

cd "$BUILD"

# The pass1 libgcc was compiled with --without-headers (inhibit_libc), so its
# DWARF unwinder took the registered-frames fallback instead of
# _dl_find_object/dl_iterate_phdr.  glibc headers are installed by now: rebuild
# the unwinder object without inhibit_libc and refresh libgcc.a so static and
# shared C++ unwinding can find FDEs of dynamically loaded objects.
log "rebuild target libgcc unwinder with glibc headers"
rm -f "$LFS_TGT/libgcc/unwind-dw2-fde-dip.o"
make -j1 -C "$LFS_TGT/libgcc" INHIBIT_LIBC_CFLAGS= unwind-dw2-fde-dip.o
make -j1 -C "$LFS_TGT/libgcc" INHIBIT_LIBC_CFLAGS= libgcc.a
# Rebuild the stub libgcc_eh.a (--disable-shared folds the unwinder into
# libgcc.a; glibc/static links still pass -lgcc_eh).
libgcc_dir="$(dirname "$("$LFS_TOOLS/bin/$LFS_TGT-gcc" -print-libgcc-file-name)")"
cp -p "$LFS_TGT/libgcc/libgcc.a" "$libgcc_dir/libgcc.a"
"$LFS_TOOLS/bin/$LFS_TGT-ranlib" "$libgcc_dir/libgcc.a"

log "build target libstdc++ (static)"
make -j"$JOBS" all-target-libstdc++-v3
log "install target libstdc++"
make -j1 install-target-libstdc++-v3

touch "$STAMP"
