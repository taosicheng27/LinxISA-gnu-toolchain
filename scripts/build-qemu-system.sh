#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# 构建系统态 qemu-system-linx64（含 patches/qemu/0000..0005 与 GTK/slirp/virtfs 支持）。
# 用于 chapter10-kernel、chapter10-image、test-systemd-boot.sh 与 QEMU GTK 窗口交互测试。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=./00-env.sh
source "$ROOT/scripts/00-env.sh"

FORCE=0
HEADLESS=0
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    --headless) HEADLESS=1 ;;
    -h|--help) echo "usage: build-qemu-system.sh [--force] [--headless]"; exit 0 ;;
    *) die "unknown argument: $arg" ;;
  esac
done

QEMU_BASE_SRC="${QEMU_BASE_SRC:-$GNU_LFS_ROOT/src/qemu-linx}"
QEMU_WORK_SRC="${QEMU_WORK_SRC:-$GNU_LFS_ROOT/src/qemu-linx}"
BUILD="${QEMU_SYSTEM_BUILD_DIR:-$GNU_LFS/build/qemu-system-gtk}"
LOG="$LOGS_ROOT/qemu-system-gtk.log"
mkdir -p "$BUILD" "$LOGS_ROOT"

if [[ -x "$BUILD/qemu-system-linx64" ]] && (( FORCE == 0 )) && \
   "$BUILD/qemu-system-linx64" --version >/dev/null 2>&1; then
  log "reusing runnable $BUILD/qemu-system-linx64 (use --force to rebuild)"
  "$BUILD/qemu-system-linx64" --version | head -n 1
  exit 0
fi

if [[ ! -d "$QEMU_WORK_SRC" ]]; then
  [[ "$QEMU_BASE_SRC" != "$QEMU_WORK_SRC" ]] || die "QEMU source missing: $QEMU_WORK_SRC (run ./bootstrap.sh --from-source first)"
  log "copying QEMU source to $QEMU_WORK_SRC"
  mkdir -p "$(dirname "$QEMU_WORK_SRC")"
  cp -a "$QEMU_BASE_SRC" "$QEMU_WORK_SRC"
fi

qemu_patches=()
for qemu_patch in "$ROOT"/patches/qemu/*.patch; do
  [[ -f "$qemu_patch" ]] && qemu_patches+=("$qemu_patch")
done
apply_patch_series "qemu-linx" "$QEMU_WORK_SRC" "${qemu_patches[@]}"

CFG_ARGS=(
  --target-list=linx64-softmmu
  --disable-download
  --disable-install-blobs
  --disable-docs
  --disable-werror
  --disable-sdl
  --disable-spice
  --disable-brlapi
  --disable-libusb
  --disable-vde
  --disable-blkio
  --disable-capstone
)
if (( HEADLESS == 0 )) && command -v pkg-config >/dev/null && pkg-config --exists gtk+-3.0; then
  CFG_ARGS+=(--enable-gtk)
else
  CFG_ARGS+=(--disable-gtk)
fi
if command -v pkg-config >/dev/null && pkg-config --exists slirp; then
  CFG_ARGS+=(--enable-slirp)
fi

log "configuring qemu-system-linx64 in $BUILD (source $QEMU_WORK_SRC)"
rm -rf "$BUILD"
mkdir -p "$BUILD"
QEMU_CFG_ENV=()
[[ -d "$BASELINE/qemu/model/linx" ]] && QEMU_CFG_ENV+=("LINX_MODEL_INCLUDE=$BASELINE/qemu/model")
(
  cd "$BUILD"
  env "${QEMU_CFG_ENV[@]}" \
    "$QEMU_WORK_SRC/configure" \
      --extra-cflags="-ffile-prefix-map=$WORKSPACE=." \
      "${CFG_ARGS[@]}"
) >"$LOG" 2>&1 || {
  tail -n 40 "$LOG" >&2
  die "configure failed; see $LOG"
}

log "building qemu-system-linx64 (-j$JOBS)"
if ! ninja -C "$BUILD" -j "$JOBS" qemu-system-linx64 >>"$LOG" 2>&1; then
  tail -n 60 "$LOG" >&2
  die "ninja failed; see $LOG"
fi

require_exec "$BUILD/qemu-system-linx64"
strip --strip-debug "$BUILD/qemu-system-linx64" 2>/dev/null || true
cp -a "$BUILD/qemu-system-linx64" "$TMP_ROOT/qemu-system-linx64.$$"
rm -rf "$BUILD"
mkdir -p "$BUILD"
mv "$TMP_ROOT/qemu-system-linx64.$$" "$BUILD/qemu-system-linx64"
"$BUILD/qemu-system-linx64" --version | head -n 1
log "qemu-system-linx64 ready: $BUILD/qemu-system-linx64"
