#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# 验证 V0.7.0 内核/镜像的 systemd 启动闭环：
#   - QEMU -kernel 启动 ext4 镜像（systemd 作 init）
#   - 无 Oops / LINX_DIE / Kernel panic
#   - 到达 Login Prompts、Serial Getty 启动
#   - D-Bus System Message Bus 与 systemd-logind 启动成功
#   - serial-getty 经 /bin/login 以 root/linx 登录进入 bash，
#     systemctl is-system-running 返回 running
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../scripts/00-env.sh
source "$ROOT/scripts/00-env.sh"

if [[ -z "${KERNEL:-}" ]]; then
  if [[ -f "$LFS/boot/vmlinux-6.18.8-linx" ]]; then
    KERNEL="$LFS/boot/vmlinux-6.18.8-linx"
  else
    KERNEL="$BASELINE/kernel/lfs-6.18.8-linx/vmlinux-6.18.8-linx"
  fi
fi
if [[ -z "${IMAGE:-}" ]]; then
  if [[ -f "$GNU_LFS/images/lfs-linx.img" ]]; then
    IMAGE="$GNU_LFS/images/lfs-linx.img"
  else
    IMAGE="$GNU_LFS/build/lfs-build/chapter10-image/lfs-linx.img"
  fi
fi
if [[ -n "${QEMU_SYSTEM_BIN:-}" ]]; then
  QEMU_BIN="$QEMU_SYSTEM_BIN"
elif [[ -x "$GNU_LFS/build/qemu-system-gtk/qemu-system-linx64" ]] && \
     "$GNU_LFS/build/qemu-system-gtk/qemu-system-linx64" --version >/dev/null 2>&1; then
  QEMU_BIN="$GNU_LFS/build/qemu-system-gtk/qemu-system-linx64"
elif [[ -x "$GNU_LFS/build/qemu-system/qemu-system-linx64" ]] && \
     "$GNU_LFS/build/qemu-system/qemu-system-linx64" --version >/dev/null 2>&1; then
  QEMU_BIN="$GNU_LFS/build/qemu-system/qemu-system-linx64"
else
  QEMU_BIN="$QEMU_SYSTEM"
fi
LOG="${SYSTEMD_BOOT_LOG:-$LOGS_ROOT/lfs/test-systemd-boot.log}"
CLEAN="${SYSTEMD_BOOT_CLEAN_LOG:-$LOGS_ROOT/lfs/test-systemd-boot.clean.log}"
TIMEOUT="${SYSTEMD_BOOT_TIMEOUT:-220}"
FIFO="${SYSTEMD_BOOT_FIFO:-$TMP_ROOT/systemd-boot-stdin.fifo}"

PASS=0
FAIL=0
ok()  { printf '  PASS %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '  FAIL %s\n' "$*"; FAIL=$((FAIL + 1)); }

[[ -x "$QEMU_BIN" ]] || { printf 'SKIP: qemu-system-linx64 missing: %s\n' "$QEMU_BIN"; exit 0; }
"$QEMU_BIN" --version >/dev/null 2>&1 || { printf 'SKIP: qemu-system-linx64 not runnable on this host (run make qemu-system): %s\n' "$QEMU_BIN"; exit 0; }
[[ -f "$KERNEL" ]] || { printf 'SKIP: kernel missing: %s\n' "$KERNEL"; exit 0; }
[[ -f "$IMAGE" ]] || { printf 'SKIP: image missing: %s\n' "$IMAGE"; exit 0; }

mkdir -p "$(dirname "$LOG")" "$(dirname "$CLEAN")" "$(dirname "$FIFO")"
rm -f "$FIFO" "$LOG" "$CLEAN"
mkfifo "$FIFO"
cleanup() {
  exec 9>&- 2>/dev/null || true
  [[ -n "${QPID:-}" ]] && kill "$QPID" 2>/dev/null || true
  rm -f "$FIFO"
}
trap cleanup EXIT

set +e
timeout --signal=TERM --kill-after=5s "$TIMEOUT" \
  "$QEMU_BIN" \
    -nographic -monitor none -machine virt -m 512M -smp 1 \
    -kernel "$KERNEL" \
    -drive if=none,id=vd0,file="$IMAGE",format=raw,snapshot=on \
    -device virtio-blk-device,drive=vd0 \
    -append 'lpj=1000000 loglevel=7 console=ttyS0 earlycon panic=-1 root=/dev/vda rw init=/sbin/init' \
    -bios none <"$FIFO" >"$LOG" 2>&1 &
QPID=$!
set -e
exec 9>"$FIFO"

# 等待 serial-getty 的 /bin/login 提示（最多 180s），再以 root/linx 登录
prompt_seen=0
for _ in $(seq 1 180); do
  if grep -aq 'linx login:' "$LOG"; then
    prompt_seen=1
    break
  fi
  kill -0 "$QPID" 2>/dev/null || break
  sleep 1
done

if (( prompt_seen )); then
  ok "serial-getty login prompt reached"
  printf 'root\n' >&9
  pwd_seen=0
  for _ in $(seq 1 30); do
    if grep -aq 'Password:' "$LOG"; then
      pwd_seen=1
      break
    fi
    sleep 1
  done
  if (( pwd_seen )); then
    printf 'linx\n' >&9
  else
    bad "login password prompt not reached"
  fi
else
  bad "serial-getty login prompt not reached"
fi

# 等待登录后进入 bash（最多 60s）
bash_seen=0
for _ in $(seq 1 60); do
  if grep -aq 'bash-5\.3#' "$LOG"; then
    bash_seen=1
    break
  fi
  kill -0 "$QPID" 2>/dev/null || break
  sleep 1
done
if (( bash_seen )); then
  ok "root login reached bash prompt"
else
  bad "root login did not reach bash prompt"
fi

sleep 2
if (( bash_seen )); then
  {
    printf '/usr/bin/systemctl status systemd-logind --no-pager\n'
    printf 'echo DBUS_STATE=$(/usr/bin/systemctl is-active dbus)\n'
    printf '/usr/bin/systemctl is-system-running\n'
    printf 'echo CHECK_DONE\n'
  } >&9
  sleep 6
fi
exec 9>&-
set +e
wait "$QPID" 2>/dev/null
qemu_rc=$?
set -e
QPID=""

# 去除 ANSI 颜色控制序列与 CR，便于稳定断言
sed -E $'s/\x1B\\[[0-9;]*[A-Za-z]//g' "$LOG" | tr -d '\r' >"$CLEAN"

# 基础断言
if grep -aEq 'Oops|LINX_DIE|Unable to handle kernel|Kernel panic' "$CLEAN"; then
  bad "kernel error in boot log"
else
  ok "no Oops/LINX_DIE/Kernel panic"
fi

grep -aq 'Reached target Login Prompts' "$CLEAN" && ok "reached Login Prompts" || bad "did not reach Login Prompts"
grep -aq 'Started Serial Getty on ttyS0' "$CLEAN" && ok "serial getty started" || bad "serial getty not started"
if grep -aq 'DBUS_STATE=active' "$CLEAN"; then
  ok "D-Bus system bus active"
else
  bad "D-Bus system bus not active"
fi

if grep -aq 'systemd-logind.service - User Login Management' "$CLEAN" &&
   grep -aq 'Active: active (running)' "$CLEAN"; then
  ok "systemd-logind active (running)"
else
  bad "systemd-logind not active"
fi
if grep -aq 'New seat seat0' "$CLEAN"; then
  ok "systemd-logind created seat0"
else
  bad "systemd-logind did not create seat0"
fi
if grep -aq '^running$' "$CLEAN"; then
  ok "systemctl is-system-running = running"
else
  bad "systemctl is-system-running != running"
fi
if grep -aq 'CHECK_DONE' "$CLEAN"; then
  ok "login shell command execution works"
else
  bad "login shell command execution failed"
fi

printf '\nRESULT: %d passed, %d failed (qemu exit %s; log: %s)\n' \
  "$PASS" "$FAIL" "$qemu_rc" "$LOG"
(( FAIL == 0 ))
