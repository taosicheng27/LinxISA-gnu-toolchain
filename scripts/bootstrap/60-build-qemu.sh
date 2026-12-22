#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# 阶段 60：从剔除全部 P09 异构二进制后的锁定公开 LinxISA/qemu 源码树 + 0000-linx-usermode-support.patch
#          编译生成 P08（vendor/qemu/bin/{qemu-linx64,qemu-system-linx64}），
#          并执行用户态 P07 与系统态 P04+P05 启动冒烟验证。
# 注：target/linx/helper.c 内置了无可选 model SDK 时的标准枚举回退定义，无需私有 tools/model 头文件。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./common.sh
source "$SCRIPT_DIR/common.sh"

FORCE=0
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    -h|--help) echo "usage: 60-build-qemu.sh [--force]"; exit 0 ;;
    *) die "unknown argument: $arg" ;;
  esac
done

QEMU_BASE="$BOOT_REPO/emulator/qemu"
QEMU_WORK="$BOOT_WORK/src/qemu-baseline"
QEMU_BUILD="$BOOT_WORK/build/qemu-baseline"
USERMODE_PATCH="$ROOT/patches/qemu/0000-linx-usermode-support.patch"
LOG="$BOOT_LOG_DIR/60-qemu.log"

require_file "$QEMU_BASE/configure"
require_file "$USERMODE_PATCH"

if (( FORCE == 0 )) && [[ -x "$QEMU_USER" && -x "$QEMU_SYSTEM_BASELINE" ]]; then
  log "[60] reusing existing P08 QEMU binaries in $BASELINE/qemu/bin (use --force to rebuild)"
else
  rm -rf "$QEMU_WORK" "$QEMU_BUILD"
  mkdir -p "$QEMU_WORK" "$QEMU_BUILD" "$(dirname "$QEMU_USER")"
  tar -C "$QEMU_BASE" --exclude='.git' -cf - . | tar -C "$QEMU_WORK" -xf -
  purge_qemu_foreign_blobs "$QEMU_WORK"
  patch -d "$QEMU_WORK" -p1 --forward --batch --silent <"$USERMODE_PATCH"

  # 断言源码树中 0 个异构 vDSO
  leftover_blobs="$(find "$QEMU_WORK/linux-user" -name 'vdso*.so' | wc -l)"
  (( leftover_blobs == 0 )) || die "found $leftover_blobs foreign vdso blobs remaining in $QEMU_WORK"

  QEMU_CFG_ENV=()
  if [[ -d "$BASELINE/qemu/model/linx" ]]; then
    QEMU_CFG_ENV+=("LINX_MODEL_INCLUDE=$BASELINE/qemu/model")
  fi

  log "[60] configuring P08 QEMU 10.2.50 (linx64-softmmu,linx64-linux-user, --disable-install-blobs)"
  (
    cd "$QEMU_BUILD"
    env "${QEMU_CFG_ENV[@]}" \
      "$QEMU_WORK/configure" \
        --target-list=linx64-softmmu,linx64-linux-user \
        --extra-cflags="-ffile-prefix-map=$WORKSPACE=. -ffile-prefix-map=$BOOT_WORK=." \
        --extra-cxxflags="-ffile-prefix-map=$WORKSPACE=. -ffile-prefix-map=$BOOT_WORK=." \
        --enable-plugins \
        --disable-download \
        --disable-install-blobs \
        --disable-docs \
        --disable-werror \
        --disable-sdl \
        --disable-spice \
        --disable-brlapi \
        --disable-libusb \
        --disable-vde \
        --disable-blkio \
        --disable-capstone
  ) >"$LOG" 2>&1 || { tail -n 60 "$LOG" >&2; die "QEMU configure failed; see $LOG"; }

  log "[60] building P08 qemu-linx64 & qemu-system-linx64 (-j$BOOTSTRAP_JOBS)"
  ninja -C "$QEMU_BUILD" -j "$BOOTSTRAP_JOBS" qemu-linx64 qemu-system-linx64 \
    >>"$LOG" 2>&1 || { tail -n 80 "$LOG" >&2; die "QEMU ninja build failed; see $LOG"; }

  for bin in qemu-linx64 qemu-system-linx64; do
    require_exec "$QEMU_BUILD/$bin"
    cp -f "$QEMU_BUILD/$bin" "$BASELINE/qemu/bin/$bin"
    strip --strip-debug "$BASELINE/qemu/bin/$bin" 2>/dev/null || true
  done
  cp -f "$QEMU_BASE/COPYING" "$BASELINE/qemu/COPYING"
fi

# 冒烟验证 1：用户态 QEMU 运行 P07 hello-linx64.elf
HELLO_ELF="$BASELINE/hello/hello-linx64.elf"
if [[ -f "$HELLO_ELF" ]]; then
  hello_out="$(timeout --signal=TERM --kill-after=5s 30s "$QEMU_USER" "$HELLO_ELF" 2>&1)" || {
    printf '%s\n' "$hello_out" >&2
    die "P08 qemu-linx64 user-mode smoke test failed"
  }
  [[ "$hello_out" == *"Hello, Linx!"* ]] || die "unexpected hello output: $hello_out"
  log "[60] smoke test PASS: qemu-linx64 -> 'Hello, Linx!'"
fi

# 冒烟验证 2：系统态 QEMU 引导 P04 vmlinux + P05 initramfs-userspace-proof.cpio
if [[ -f "$VMLINUX" && -f "$PROOF_INITRD" ]]; then
  SYS_LOG="$BOOT_LOG_DIR/60-qemu-system-smoke.log"
  : >"$SYS_LOG"
  set +e
  env \
    "LINX_DEBUG_PC_WATCH=0x10000,0x10002" \
    "LINX_DEBUG_PC_WATCH_HIT_LIMIT=1" \
    "LINX_DEBUG_PC_WATCH_PRINT=1" \
    timeout --signal=TERM --kill-after=5s 90s \
    "$QEMU_SYSTEM_BASELINE" \
      -nographic -monitor none -machine virt -m 512M -smp 1 \
      -kernel "$VMLINUX" \
      -initrd "$PROOF_INITRD" \
      -append 'lpj=1000000 loglevel=1 console=ttyS0 panic=-1' \
      -bios none </dev/null >"$SYS_LOG" 2>&1
  set -e
  grep -Fq 'linx_pc_watch: pc=0x10000' "$SYS_LOG" || { tail -n 40 "$SYS_LOG" >&2; die "P04+P08 system smoke missed pc=0x10000"; }
  grep -Fq 'linx_pc_watch: pc=0x10002' "$SYS_LOG" || { tail -n 40 "$SYS_LOG" >&2; die "P04+P08 system smoke missed pc=0x10002"; }
  log "[60] smoke test PASS: qemu-system-linx64 booted P04 vmlinux to userspace pc=0x10000/0x10002"
fi

log "[60] P08 ready (zero P09 foreign blobs): $QEMU_USER & $QEMU_SYSTEM_BASELINE"
