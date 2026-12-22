#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# LFS 5.2: binutils pass 1 (cross, host tools)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../../00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

STAMP="$LFS_STAMPS/chapter05-binutils-pass1.done"
if [[ -f "$STAMP" ]]; then
  log "already done: $STAMP"
  exit 0
fi

extract_tarball binutils-2.47.tar.xz
SRC="$LFS_SRC/binutils-2.47"
require_dir "$SRC"

for patch_file in "$GNU_LFS_ROOT"/patches/binutils/*.patch; do
  [[ -e "$patch_file" ]] || continue
  if patch -Np1 --dry-run -d "$SRC" <"$patch_file" >/dev/null 2>&1; then
    log "applying $(basename "$patch_file")"
    patch -Np1 -d "$SRC" <"$patch_file"
  elif patch -R -Np1 --dry-run -d "$SRC" <"$patch_file" >/dev/null 2>&1; then
    log "already applied: $(basename "$patch_file")"
  else
    die "patch does not apply: $patch_file"
  fi
done

# The Linx BFD/gas/ld backend must exist before this stage can run.
if ! grep -q 'linx64' "$SRC/bfd/config.bfd" 2>/dev/null; then
  die "binutils linx port not present (bfd/config.bfd has no linx64); complete P1 first"
fi

BUILD="$LFS_BUILD/binutils-pass1"
rm -rf "$BUILD"
mkdir -p "$BUILD"
cd "$BUILD"

log "configure binutils pass1"
"$SRC/configure" \
  --prefix="$LFS_TOOLS" \
  --with-sysroot="$LFS" \
  --target="$LFS_TGT" \
  --disable-nls \
  --enable-gprofng=no \
  --disable-werror \
  --enable-new-dtags \
  --enable-default-hash-style=gnu

log "build binutils pass1"
make -j"$JOBS"
make -j1 install

touch "$STAMP"
