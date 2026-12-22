#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# 构建静态 qemu-linx64（linx64-linux-user），用于 binfmt_misc/chroot。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=./00-env.sh
source "$ROOT/scripts/00-env.sh"

FORCE=0
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    -h|--help) echo "usage: build-qemu-static.sh [--force]"; exit 0 ;;
    *) die "unknown argument: $arg" ;;
  esac
done

QEMU_BASE_SRC="${QEMU_BASE_SRC:-$GNU_LFS_ROOT/src/qemu-linx}"
QEMU_WORK_SRC="${QEMU_WORK_SRC:-$GNU_LFS_ROOT/src/qemu-linx}"
BUILD="$GNU_LFS/build/qemu-static"
LOG="$LOGS_ROOT/qemu-static.log"
mkdir -p "$BUILD" "$LOGS_ROOT"

if [[ -x "$BUILD/qemu-linx64" ]] && ((FORCE == 0)); then
  log "reusing existing $BUILD/qemu-linx64 (use --force to rebuild)"
else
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

  log "configuring static qemu-linx64 in $BUILD (source $QEMU_WORK_SRC)"
  rm -rf "$BUILD"
  mkdir -p "$BUILD"
  QEMU_CFG_ENV=()
  [[ -d "$BASELINE/qemu/model/linx" ]] && QEMU_CFG_ENV+=("LINX_MODEL_INCLUDE=$BASELINE/qemu/model")
  (
    cd "$BUILD"
    env "${QEMU_CFG_ENV[@]}" \
      "$QEMU_WORK_SRC/configure" \
        --target-list=linx64-linux-user \
        --extra-cflags="-ffile-prefix-map=$WORKSPACE=." \
        --static \
        --disable-download \
        --disable-install-blobs \
        --disable-docs \
        --disable-werror \
        --disable-gtk \
        --disable-sdl \
        --disable-vnc \
        --disable-spice \
        --disable-opengl \
        --disable-curses \
        --disable-brlapi \
        --disable-libudev \
        --disable-libusb \
        --disable-seccomp
  ) >"$LOG" 2>&1 || {
    tail -n 40 "$LOG" >&2
    die "configure failed; see $LOG"
  }

  log "building qemu-linx64 (static, -j$JOBS)"
  if ! ninja -C "$BUILD" -j "$JOBS" qemu-linx64 >>"$LOG" 2>&1; then
    tail -n 60 "$LOG" >&2
    die "ninja failed; see $LOG"
  fi
fi

require_exec "$BUILD/qemu-linx64"
file_out="$(file "$BUILD/qemu-linx64")"
printf '%s\n' "$file_out"
if [[ "$file_out" != *"statically linked"* && "$file_out" != *"static-pie linked"* ]]; then
  warn "qemu-linx64 does not look static; binfmt 'F' registration may fail"
fi

mkdir -p "$GNU_LFS/out"
ln -sfn "../build/qemu-static/qemu-linx64" "$GNU_LFS/out/qemu-linx64-static"

HELLO="$BASELINE/hello/hello-linx64.elf"
if [[ -f "$HELLO" ]]; then
  out="$("$BUILD/qemu-linx64" "$HELLO" 2>&1)" || {
    printf '%s\n' "$out" >&2
    die "static qemu failed to run $HELLO"
  }
  printf '%s\n' "$out"
  [[ "$out" == *"Hello, Linx!"* ]] || die "unexpected hello output"
  log "static qemu-linx64 OK: $BUILD/qemu-linx64"
else
  warn "hello ELF missing; skipped runtime check: $HELLO"
fi
