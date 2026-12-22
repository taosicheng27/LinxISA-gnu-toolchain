#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# LFS 5.4: Linux API headers (Linx 6.18.8 fork)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../../00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

STAMP="$LFS_STAMPS/chapter05-linux-headers.done"
if [[ -f "$STAMP" ]]; then
  log "already done: $STAMP"
  exit 0
fi

KERNEL_ROOT="${KERNEL_ROOT:-$GNU_LFS_ROOT/src/linux-6.18.8-linx}"
PREBUILT_UAPI="${PREBUILT_UAPI:-$BASELINE/kernel/uapi-headers-6.18.8-linx}"

if [[ -d "$KERNEL_ROOT" ]]; then
  BUILD="$LFS_BUILD/linux-headers"
  rm -rf "$BUILD"
  mkdir -p "$BUILD"

  log "make headers: $KERNEL_ROOT"
  make -C "$KERNEL_ROOT" O="$BUILD" ARCH=linx \
    HOSTCC=cc HOSTCXX=c++ -j"$JOBS" headers

  find "$BUILD/usr/include" -type f ! -name '*.h' -delete
  mkdir -p "$LFS/usr/include"
  cp -a "$BUILD/usr/include/." "$LFS/usr/include/"
elif [[ -d "$PREBUILT_UAPI" ]]; then
  log "kernel source tree not present; installing preserved UAPI headers from $PREBUILT_UAPI"
  mkdir -p "$LFS/usr/include"
  cp -a "$PREBUILT_UAPI/." "$LFS/usr/include/"
else
  die "neither kernel source ($KERNEL_ROOT) nor preserved UAPI headers ($PREBUILT_UAPI) found"
fi

count=$(find "$LFS/usr/include" -type f -name '*.h' | wc -l)
log "installed $count headers into $LFS/usr/include"
touch "$STAMP"
