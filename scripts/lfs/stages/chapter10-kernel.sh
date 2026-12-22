#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# LFS 10.x: Linx kernel (linux-6.18.8-linx) with linx_lfs_defconfig.
#
# INTC graduation: CONFIG_LINX_INTC is off so the kernel uses the normal
# do_basic_setup()/initcall path; CONFIG_LINX_INTC_DRIVER builds the irqchip
# drivers, CONFIG_SERIAL_EARLYCON enables earlycon.  linx_lfs_defconfig also
# enables the systemd-required subsystems (cgroups/memcg, epoll/signalfd/
# timerfd/eventfd, inotify, ext4, seccomp, namespaces, unix98 ptys, loop,
# virtio-net).  MachineSink is disabled for clang in arch/linx/Makefile so
# ADDTPC/LO12 pairs are not split across blocks (see patches/kernel/).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../../00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

STAMP="$LFS_STAMPS/chapter10-kernel.done"
if [[ -f "$STAMP" ]]; then
  log "already done: $STAMP"
  exit 0
fi

KERNEL_ROOT="${KERNEL_ROOT:-$GNU_LFS_ROOT/src/linux-6.18.8-linx}"
PREBUILT_LFS_KERNEL="${PREBUILT_LFS_KERNEL:-$BASELINE/kernel/lfs-6.18.8-linx}"
if [[ ! -d "$KERNEL_ROOT" && -f "$PREBUILT_LFS_KERNEL/vmlinux-6.18.8-linx" ]]; then
  log "kernel source tree not present; installing preserved LFS kernel from $PREBUILT_LFS_KERNEL"
  require_file "$PREBUILT_LFS_KERNEL/System.map-6.18.8-linx"
  require_file "$PREBUILT_LFS_KERNEL/config-6.18.8-linx"
  if grep -q '^CONFIG_LINX_INTC=y$' "$PREBUILT_LFS_KERNEL/config-6.18.8-linx"; then
    die "preserved kernel config has CONFIG_LINX_INTC=y"
  fi
  mkdir -p "$LFS/boot" "$GNU_LFS_ROOT/out/kernel"
  cp -a "$PREBUILT_LFS_KERNEL/vmlinux-6.18.8-linx" "$LFS/boot/vmlinux-6.18.8-linx"
  cp -a "$PREBUILT_LFS_KERNEL/System.map-6.18.8-linx" "$LFS/boot/System.map-6.18.8-linx"
  cp -a "$PREBUILT_LFS_KERNEL/config-6.18.8-linx" "$LFS/boot/config-6.18.8-linx"
  cp -a "$PREBUILT_LFS_KERNEL/vmlinux-6.18.8-linx" "$GNU_LFS_ROOT/out/kernel/vmlinux"
  cp -a "$PREBUILT_LFS_KERNEL/System.map-6.18.8-linx" "$GNU_LFS_ROOT/out/kernel/System.map"
  cp -a "$PREBUILT_LFS_KERNEL/config-6.18.8-linx" "$GNU_LFS_ROOT/out/kernel/config"
  touch "$STAMP"
  log "kernel ok (from preserved baseline): $LFS/boot/vmlinux-6.18.8-linx"
  exit 0
fi

case "$KERNEL_ROOT" in
  "$LINX_ISA"/*|"$BASELINE"/*)
    die "refusing to patch read-only vendor kernel: $KERNEL_ROOT" ;;
esac
require_dir "$KERNEL_ROOT"
require_file "$KERNEL_ROOT/include/linux/linx_vuart.h"
require_file "$LLVM_BIN/clang"
require_file "$QEMU_SYSTEM"
require_file "$PROOF_INITRD"

kernel_patches=()
for kernel_patch in "$ROOT"/patches/kernel/*.patch; do
  [[ -f "$kernel_patch" ]] && kernel_patches+=("$kernel_patch")
done
lfs_apply_patch_series "linux-6.18.8-linx" "$KERNEL_ROOT" "${kernel_patches[@]}"

BUILD="${KERNEL_BUILD:-$LFS_BUILD/kernel-lfs}"
rm -rf "$BUILD"
mkdir -p "$BUILD"

MAKE_KERNEL=(make -C "$KERNEL_ROOT" O="$BUILD" ARCH=linx
  "LLVM=$LLVM_BIN/"
  "CC=$LLVM_BIN/clang --target=linx64-unknown-linux-gnu -fintegrated-as"
  "HOSTCC=cc" "HOSTCXX=c++")

log "configure linx_lfs_defconfig (O=$BUILD)"
"${MAKE_KERNEL[@]}" linx_lfs_defconfig

for opt in LINX_INTC_DRIVER SERIAL_EARLYCON CGROUPS MEMCG CGROUP_SCHED \
           CGROUP_PIDS CGROUP_FREEZER CGROUP_DEVICE CGROUP_CPUACCT \
           BLK_CGROUP BPF_SYSCALL CGROUP_BPF EPOLL SIGNALFD TIMERFD EVENTFD \
           AIO INOTIFY_USER FANOTIFY SYSVIPC POSIX_MQUEUE PID_NS USER_NS \
           IPC_NS SECCOMP SECCOMP_FILTER EXT4_FS EXT4_FS_POSIX_ACL \
           UNIX98_PTYS BLK_DEV_LOOP VIRTIO_NET; do
  grep -q "^CONFIG_${opt}=y$" "$BUILD/.config" ||
    die "linx_lfs_defconfig: CONFIG_${opt} is not enabled"
done
if grep -q '^CONFIG_LINX_INTC=y$' "$BUILD/.config"; then
  die "linx_lfs_defconfig: CONFIG_LINX_INTC must stay disabled (INTC graduation)"
fi
log "config ok: CONFIG_LINX_INTC=n, INTC driver + earlycon + systemd options on"

log "build vmlinux (clang/lld, jobs=$JOBS)"
"${MAKE_KERNEL[@]}" "KALLSYMS_EXTRA_PASS=128" -j"$JOBS" vmlinux

require_file "$BUILD/vmlinux"
if grep -q '^#define CONFIG_LINX_INTC 1' "$BUILD/include/generated/autoconf.h" 2>/dev/null; then
  die "CONFIG_LINX_INTC is still enabled in the built kernel"
fi

log "boot smoke test (QEMU system + proof initrd)"
BOOT_LOG="$LOGS_ROOT/lfs/chapter10-kernel-boot.log"
: >"$BOOT_LOG"
set +e
env \
  "LINX_DEBUG_PC_WATCH=0x10000,0x10002" \
  "LINX_DEBUG_PC_WATCH_HIT_LIMIT=1" \
  "LINX_DEBUG_PC_WATCH_PRINT=1" \
  timeout --signal=TERM --kill-after=5s 60s \
  "$QEMU_SYSTEM" \
    -nographic -monitor none -machine virt -m 512M -smp 1 \
    -kernel "$BUILD/vmlinux" \
    -initrd "$PROOF_INITRD" \
    -append "lpj=1000000 loglevel=7 console=ttyS0 earlycon panic=-1" \
    -bios none </dev/null \
    >"$BOOT_LOG" 2>&1
boot_rc=$?
set -e
log "qemu exit=$boot_rc (124 = timeout expected: proof /init exits 5 and panic=-1 keeps QEMU alive)"

if grep -Eq 'Unable to handle kernel paging request|Oops|Kernel panic - not syncing: Attempted to kill init' "$BOOT_LOG" &&
   ! grep -Fq 'linx_pc_watch: pc=0x10000' "$BOOT_LOG"; then
  tail -n 40 "$BOOT_LOG" >&2
  die "kernel failed before userspace; see $BOOT_LOG"
fi
if grep -Eq 'Unable to handle kernel paging request|Oops' "$BOOT_LOG"; then
  tail -n 40 "$BOOT_LOG" >&2
  die "kernel oops during boot; see $BOOT_LOG"
fi
grep -Fq 'linx_pc_watch: pc=0x10000' "$BOOT_LOG" ||
  { tail -n 40 "$BOOT_LOG" >&2; die "did not reach userspace pc=0x10000"; }
grep -Fq 'linx_pc_watch: pc=0x10002' "$BOOT_LOG" ||
  { tail -n 40 "$BOOT_LOG" >&2; die "did not reach userspace pc=0x10002"; }
if grep -q 'sysctl table check failed' "$BOOT_LOG"; then
  tail -n 40 "$BOOT_LOG" >&2
  die "sysctl table check failed during boot"
fi

log "install vmlinux into $LFS/boot and out/kernel"
mkdir -p "$LFS/boot" "$GNU_LFS_ROOT/out/kernel"
cp "$BUILD/vmlinux" "$LFS/boot/vmlinux-6.18.8-linx"
cp "$BUILD/System.map" "$LFS/boot/System.map-6.18.8-linx"
cp "$BUILD/.config" "$LFS/boot/config-6.18.8-linx"
cp "$BUILD/vmlinux" "$GNU_LFS_ROOT/out/kernel/vmlinux"
cp "$BUILD/System.map" "$GNU_LFS_ROOT/out/kernel/System.map"
cp "$BUILD/.config" "$GNU_LFS_ROOT/out/kernel/config"

require_file "$LFS/boot/vmlinux-6.18.8-linx"
touch "$STAMP"
log "kernel ok: $LFS/boot/vmlinux-6.18.8-linx (INTC graduated, linx_lfs_defconfig)"
