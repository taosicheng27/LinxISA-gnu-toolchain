#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# LFS 10.x: bootable ext4 root image for Linx (no GRUB; QEMU -kernel loads
# build/lfs/boot/vmlinux-6.18.8-linx directly).
#
# Inputs:
#   - $LFS (chapter10-kernel done, systemd base system installed)
#   - $LFS/boot/vmlinux-6.18.8-linx
#   - $GNU_LFS_ROOT/build/qemu-system/qemu-system-linx64 (patched QEMU system)
#
# Steps:
#   1. stage the trimmed rootfs (scripts/lfs/rootfs-stage.sh: prune, rootfs
#      fixes, hwdb, PTO note normalization to 184B, bash smoke)
#   2. pack it into an ext4 image (mke2fs -d root.tar, uid/gid 0)
#   3. verify the filesystem (e2fsck + debugfs metadata assertions) and that
#      image copies of libc.so.6 / ld.so carry the canonical 184B PTO note
#   4. boot the image with QEMU -kernel and a bash-init smoke command
#      (snapshot=on so the image file is not modified by the boot)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../../00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

STAMP="$LFS_STAMPS/chapter10-image.done"
if [[ -f "$STAMP" ]]; then
  log "already done: $STAMP"
  exit 0
fi

require_file "$LFS_STAMPS/chapter10-kernel.done"
KERNEL="$LFS/boot/vmlinux-6.18.8-linx"
require_file "$KERNEL"
require_file "$LFS/lib/libc.so.6"
require_file "$LFS/usr/lib/systemd/systemd"
require_file "$ROOT/scripts/lfs/rootfs-stage.sh"
require_file "$ROOT/scripts/normalize-pto-note.py"

if [[ -n "${QEMU_SYSTEM_BIN:-}" ]]; then
  QEMU_BIN="$QEMU_SYSTEM_BIN"
elif [[ -x "$GNU_LFS_ROOT/build/qemu-system-gtk/qemu-system-linx64" ]] && \
     "$GNU_LFS_ROOT/build/qemu-system-gtk/qemu-system-linx64" --version >/dev/null 2>&1; then
  QEMU_BIN="$GNU_LFS_ROOT/build/qemu-system-gtk/qemu-system-linx64"
elif [[ -x "$GNU_LFS_ROOT/build/qemu-system/qemu-system-linx64" ]] && \
     "$GNU_LFS_ROOT/build/qemu-system/qemu-system-linx64" --version >/dev/null 2>&1; then
  QEMU_BIN="$GNU_LFS_ROOT/build/qemu-system/qemu-system-linx64"
else
  QEMU_BIN="$QEMU_SYSTEM"
fi
if [[ ! -x "$QEMU_BIN" ]] || ! "$QEMU_BIN" --version >/dev/null 2>&1; then
  die "patched QEMU system binary not found or not runnable: $QEMU_BIN (run: make qemu-system)"
fi
for tool in mke2fs debugfs e2fsck tar truncate sha256sum python3; do
  command -v "$tool" >/dev/null || die "host tool not found: $tool"
done

IMG_DIR="$LFS_BUILD/chapter10-image"
STAGE_DIR="${STAGE_DIR:-$IMG_DIR/root}"
IMG="$IMG_DIR/lfs-linx.img"
ROOT_TAR="$IMG_DIR/root.tar"
BOOT_LOG="$LOGS_ROOT/lfs/chapter10-image-boot.log"
IMAGE_SIZE_MB="${IMAGE_SIZE_MB:-4096}"
IMAGE_LABEL="${IMAGE_LABEL:-linx-lfs}"
# Fixed UUID keeps the label/identity stable across rebuilds.
IMAGE_UUID="${IMAGE_UUID:-5b1e7a3c-9d42-4f68-a0c1-2e7d8b6f4a10}"
BOOT_TIMEOUT="${BOOT_TIMEOUT:-90}"

log "chapter10-image: kernel=$KERNEL qemu=$QEMU_BIN"
log "image: $IMG (${IMAGE_SIZE_MB}M, label=$IMAGE_LABEL, uuid=$IMAGE_UUID)"

# --- 1. staging rootfs (includes PTO note normalization) -------------------
log "staging rootfs"
STAGE_DIR="$STAGE_DIR" bash "$ROOT/scripts/lfs/rootfs-stage.sh"
require_dir "$STAGE_DIR"
require_file "$STAGE_DIR/usr/lib/systemd/systemd"
require_file "$STAGE_DIR/etc/fstab"
require_file "$STAGE_DIR/usr/lib/udev/hwdb.bin"

# --- 2. build ext4 image ---------------------------------------------------
log "packing rootfs.tar (uid/gid 0)"
rm -f "$ROOT_TAR"
tar --numeric-owner --owner=0 --group=0 -C "$STAGE_DIR" -cf "$ROOT_TAR" .
tar_mb=$(( ($(stat -c '%s' "$ROOT_TAR") + 1024 * 1024 - 1) / (1024 * 1024) ))
log "root.tar: ${tar_mb}M"

rm -f "$IMG"
truncate -s "${IMAGE_SIZE_MB}M" "$IMG"
log "mke2fs -t ext4 -d root.tar"
if ! mke2fs -q -F -t ext4 -L "$IMAGE_LABEL" -U "$IMAGE_UUID" -d "$ROOT_TAR" "$IMG" 2>/dev/null; then
  command -v fakeroot >/dev/null || die "mke2fs does not support -d tarball (e2fsprogs < 1.47.1) and fakeroot is missing"
  log "mke2fs < 1.47.1 detected; populating ext4 image via fakeroot -d STAGE_DIR"
  rm -f "$IMG"
  truncate -s "${IMAGE_SIZE_MB}M" "$IMG"
  FAKEROOTDONTTRYCHOWN=1 fakeroot -- sh -c '
    set -e
    chown -hR 0:0 "$1"
    chmod 1777 "$1/tmp" "$1/var/tmp"
    for sb in usr/bin/ping usr/bin/ping6 usr/bin/traceroute; do
      [ -f "$1/$sb" ] && chmod 4755 "$1/$sb" || true
    done
    /usr/sbin/mke2fs -q -F -t ext4 -L "$2" -U "$3" -d "$1" "$4"
  ' _ "$STAGE_DIR" "$IMAGE_LABEL" "$IMAGE_UUID" "$IMG"
fi
rm -f "$ROOT_TAR"

img_bytes=$(stat -c '%s' "$IMG")
img_mb=$(( img_bytes / (1024 * 1024) ))
log "image written: ${img_mb}M bytes=$img_bytes"
du_mb=$(du -m "$IMG" | awk '{print $1}')
log "image on-disk (sparse): ${du_mb}M"

# --- 3. filesystem/content verification ------------------------------------
log "e2fsck -fn"
e2fsck -fn "$IMG" >/dev/null

dstat() { debugfs -R "stat $1" "$IMG" 2>/dev/null; }
dcheck() { debugfs -R "$1" "$IMG" 2>/dev/null; }

dstat /sbin/init | grep -q 'Type: symlink' ||
  die "image: /sbin/init is not a symlink"
dstat /sbin/init | grep -q 'Fast link dest: "../usr/lib/systemd/systemd"' ||
  die "image: /sbin/init target mismatch"
dstat /etc/systemd/system/systemd-journal-flush.service | grep -q 'Fast link dest: "/dev/null"' ||
  die "image: journal-flush service not masked"
dstat /usr/lib/systemd/systemd | grep -q 'Type: regular' ||
  die "image: /usr/lib/systemd/systemd missing"
dstat /usr/lib/systemd/systemd | grep -q 'User:     0   Group:     0' ||
  die "image: systemd not owned by root"
dstat /usr/bin/bash | grep -q 'Type: regular' ||
  die "image: /usr/bin/bash missing"
dstat /usr/bin/bash | grep -q 'User:     0   Group:     0' ||
  die "image: bash not owned by root"
dstat /tmp | grep -q 'Mode:  01777' ||
  die "image: /tmp is not 1777 (got: $(dstat /tmp | head -1))"
dstat /var/tmp | grep -q 'Mode:  01777' ||
  die "image: /var/tmp is not 1777"
dstat /etc/fstab | grep -q 'Type: regular' || die "image: /etc/fstab missing"
dstat /etc/machine-id | grep -q 'Type: regular' || die "image: /etc/machine-id missing"
dstat /usr/lib/udev/hwdb.bin | grep -q 'Type: regular' || die "image: hwdb.bin missing"
# 目标机 gcc/g++ 开发环境必须在镜像内（回归：曾裁剪掉编译器）。
dstat /usr/bin/gcc | grep -q 'Type: regular' || die "image: /usr/bin/gcc missing"
dstat /usr/bin/cc | grep -q 'Type: symlink' || die "image: /usr/bin/cc symlink missing"
dstat /usr/bin/g++ | grep -q 'Type: regular' || die "image: /usr/bin/g++ missing"
dstat /usr/libexec/gcc/linx64-unknown-linux-gnu/16.2.0/cc1 | grep -q 'Type: regular' ||
  die "image: cc1 missing"
dstat /usr/libexec/gcc/linx64-unknown-linux-gnu/16.2.0/cc1plus | grep -q 'Type: regular' ||
  die "image: cc1plus missing"
dstat /usr/include/stdio.h | grep -q 'Type: regular' || die "image: /usr/include/stdio.h missing"
dstat /usr/include/c++/16.2.0/iostream | grep -q 'Type: regular' ||
  die "image: C++ headers missing"
dstat /usr/lib/libc.a | grep -q 'Type: regular' || die "image: libc.a missing"
dstat /usr/lib/libstdc++.a | grep -q 'Type: regular' || die "image: libstdc++.a missing"
dstat /usr/lib/libstdc++.so.6.0.36 | grep -q 'Type: regular' ||
  die "image: libstdc++.so missing"
dstat /usr/lib/gcc/linx64-unknown-linux-gnu/16.2.0/libgcc_eh.a | grep -q 'Type: regular' ||
  die "image: libgcc_eh.a missing"

# PTO note canonical check on files extracted from the image.
CHECK_DIR="$IMG_DIR/.check"
rm -rf "$CHECK_DIR"
mkdir -p "$CHECK_DIR"
for f in /lib/libc.so.6 /lib/ld-linux-linx64.so.1; do
  base="$(basename "$f")"
  debugfs -R "dump $f $CHECK_DIR/$base" "$IMG" >/dev/null 2>&1 ||
    die "image: cannot dump $f"
  require_file "$CHECK_DIR/$base"
done
note_out="$(python3 "$ROOT/scripts/normalize-pto-note.py" --check \
  "$CHECK_DIR/libc.so.6" "$CHECK_DIR/ld-linux-linx64.so.1" 2>&1)" ||
  { printf '%s\n' "$note_out" >&2; die "image: PTO note check failed"; }
log "image PTO note: $(printf '%s\n' "$note_out" | tail -1)"
rm -rf "$CHECK_DIR"

# --- 4. boot smoke on the image (bash as init, snapshot overlay) -----------
log "QEMU boot smoke (bash init, log=$BOOT_LOG)"
: >"$BOOT_LOG"
set +e
timeout --signal=TERM --kill-after=5s "$BOOT_TIMEOUT" \
  "$QEMU_BIN" \
    -nographic -monitor none -machine virt -m 512M -smp 1 \
    -kernel "$KERNEL" \
    -drive if=none,id=vd0,file="$IMG",format=raw,snapshot=on \
    -device virtio-blk-device,drive=vd0 \
    -append 'lpj=1000000 loglevel=7 console=ttyS0 earlycon panic=-1 root=/dev/vda rw init=/usr/bin/bash -- -c "echo CHAPTER10_IMAGE_BOOT_OK; poweroff -f"' \
    -bios none </dev/null \
    >"$BOOT_LOG" 2>&1
boot_rc=$?
set -e
log "qemu exit=$boot_rc"

grep -aq 'EXT4-fs (vda): mounted filesystem' "$BOOT_LOG" ||
  { tail -n 30 "$BOOT_LOG" >&2; die "image boot: ext4 root not mounted"; }
grep -aq 'CHAPTER10_IMAGE_BOOT_OK' "$BOOT_LOG" ||
  { tail -n 30 "$BOOT_LOG" >&2; die "image boot: bash init did not run"; }
grep -aq 'reboot: Power down' "$BOOT_LOG" ||
  { tail -n 30 "$BOOT_LOG" >&2; die "image boot: poweroff did not complete"; }
if grep -aEq 'Oops|Kernel panic|Unable to handle kernel|user fault' "$BOOT_LOG"; then
  tail -n 40 "$BOOT_LOG" >&2
  die "image boot: kernel error in boot log"
fi
if (( boot_rc != 0 )); then
  die "image boot: qemu exit=$boot_rc (want 0 after poweroff)"
fi

# --- 5. publish image link and stamp --------------------------------------
mkdir -p "$GNU_LFS_ROOT/images"
ln -sfn "../build/lfs-build/chapter10-image/lfs-linx.img" \
  "$GNU_LFS_ROOT/images/lfs-linx.img"
img_sha="$(sha256sum "$IMG" | awk '{print $1}')"
log "image sha256: $img_sha"
touch "$STAMP"
log "chapter10-image done: $IMG -> $GNU_LFS_ROOT/images/lfs-linx.img"
