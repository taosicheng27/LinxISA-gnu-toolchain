#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# binfmt_misc + chroot dynamic execution validation.
#
# Registers linx64 -> static qemu-linx64 (private binfmt_misc instance inside
# a user+mount namespace when not root) and validates inside a minimal chroot:
#   - static linx binary
#   - dynamic (PIE) linx binary with signals/fork/pipe
#   - bash command substitution + pipeline (exercise rt_sigreturn)
#   - ldd against the chroot's /lib/ld-linux-linx64.so.1
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../scripts/00-env.sh
source "$ROOT/scripts/00-env.sh"

QEMU_STATIC="${QEMU_STATIC_BIN:-$GNU_LFS/build/qemu-static/qemu-linx64}"
if [[ ! -x "$QEMU_STATIC" && -x "$QEMU_USER" ]]; then
  QEMU_STATIC="$QEMU_USER"
fi
GCC="$LFS/tools/bin/$LFS_TGT-gcc"
BINFMT_DIR=/proc/sys/fs/binfmt_misc
NAME=linx64

# 非 root：优先进入私有 user+mount namespace（不需要 sudo）；若系统不支持
# userns 且 sudo 不可用则跳过（避免误报失败）。
if (( EUID != 0 )) && [[ "${E2_5_IN_NS:-0}" != 1 ]]; then
  if unshare -Ur -m true 2>/dev/null; then
    export E2_5_IN_NS=1
    exec unshare -Ur -m "$0" "$@"
  elif sudo -n true 2>/dev/null; then
    exec sudo -E "$0" "$@"
  else
    printf 'SKIP: 需要 root/sudo 或可用 unprivileged user namespace 才能做 binfmt+chroot 验证\n'
    exit 0
  fi
fi

if [[ "${E2_5_IN_NS:-0}" == 1 ]]; then
  mount -t binfmt_misc binfmt_misc "$BINFMT_DIR" ||
    die "failed to mount private binfmt_misc"
fi

if [[ ! -x "$QEMU_STATIC" ]]; then
  printf 'SKIP: static qemu missing: %s (run make qemu-static)\n' "$QEMU_STATIC"
  exit 0
fi
require_exec "$GCC"
require_dir "$BINFMT_DIR"

WORK="$GNU_LFS/build/chroot-test"
REGISTERED=0
cleanup() {
  if (( REGISTERED )) && [[ -e "$BINFMT_DIR/$NAME" ]]; then
    echo -1 >"$BINFMT_DIR/$NAME" 2>/dev/null || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

rm -rf "$WORK"
mkdir -p "$WORK"/lib "$WORK"/usr/bin "$WORK"/dev "$WORK"/tmp "$WORK"/etc
ln -s usr/bin "$WORK/bin"
cp "$LFS/lib/ld-linux-linx64.so.1" "$LFS/lib/libc.so.6" "$WORK/lib/"
cp "$LFS/usr/bin/bash" "$LFS/usr/bin/ldd" "$WORK/usr/bin/"
: >"$WORK/dev/null"
chmod 666 "$WORK/dev/null"

MAGIC='\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\xe9\x00'
MASK='\xff\xff\xff\xff\xff\xff\xff\x00\x00\x00\x00\x00\x00\x00\x00\x00\xfe\xff\xff\xff'
# 注意：magic/mask 里的 \xNN 由内核 binfmt_misc 自行解码；这里必须用 %s
# 原样写入（%b 会先被 shell 解成 NUL 字节，导致 kernel 只截到 7 字节 magic，
# 误匹配所有 64-bit ELF）。
ENTRY=":${NAME}:M::${MAGIC}:${MASK}:${QEMU_STATIC}:F"
if [[ -e "$BINFMT_DIR/$NAME" ]]; then
  echo -1 >"$BINFMT_DIR/$NAME" 2>/dev/null || true
fi
printf '%s\n' "$ENTRY" >"$BINFMT_DIR/register"
REGISTERED=1
require_file "$BINFMT_DIR/$NAME"

cat >"$WORK/tmp/e25.c" <<'CEOF'
#include <stdio.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static volatile sig_atomic_t got_usr1 = 0;
static void on_usr1(int sig)
{
  (void)sig;
  got_usr1++;
}

int main(void)
{
  struct sigaction sa;
  memset(&sa, 0, sizeof sa);
  sa.sa_handler = on_usr1;
  sigemptyset(&sa.sa_mask);
  if (sigaction(SIGUSR1, &sa, NULL) != 0)
    return 11;
  if (raise(SIGUSR1) != 0)
    return 12;
  if (got_usr1 != 1)
    return 13;

  int fds[2];
  if (pipe(fds) != 0)
    return 14;
  pid_t p = fork();
  if (p < 0)
    return 15;
  if (p == 0) {
    close(fds[0]);
    const char *msg = "pipe-ok";
    if (write(fds[1], msg, strlen(msg)) != (ssize_t)strlen(msg))
      _exit(16);
    close(fds[1]);
    _exit(7);
  }
  close(fds[1]);
  char buf[16] = {0};
  ssize_t n = read(fds[0], buf, sizeof(buf) - 1);
  close(fds[0]);
  int st = 0;
  if (waitpid(p, &st, 0) != p)
    return 17;
  if (!WIFEXITED(st) || WEXITSTATUS(st) != 7)
    return 18;
  if (n != 7 || strcmp(buf, "pipe-ok") != 0)
    return 19;
  puts("dynamic chroot linx");
  fflush(stdout);
  return 42;
}
CEOF
"$GCC" -fPIE -pie "$WORK/tmp/e25.c" -o "$WORK/usr/bin/e25-dyn" ||
  die "failed to compile dynamic chroot test"
if [[ -f "$GNU_LFS/out/demos/hello" ]]; then
  cp "$GNU_LFS/out/demos/hello" "$WORK/usr/bin/hello-static"
else
  cat >"$WORK/tmp/hello.c" <<'HEOF'
#include <stdio.h>
int main(void) { puts("hello linx"); return 0; }
HEOF
  "$GCC" -static "$WORK/tmp/hello.c" -o "$WORK/usr/bin/hello-static" ||
    die "failed to compile static chroot hello"
fi

PASS=0
FAIL=0
ok()  { printf '  PASS %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '  FAIL %s\n' "$*"; FAIL=$((FAIL + 1)); }

run_chroot() {
  local out rc
  set +e
  out="$(timeout 20 chroot "$WORK" "$@" 2>&1)"
  rc=$?
  set -e
  printf '%s\n' "$out" >"$WORK/tmp/last.out"
  LAST_OUT="$out"
  LAST_RC="$rc"
}

# 1. static linx binary in chroot
run_chroot /usr/bin/hello-static
if (( LAST_RC == 0 )) && [[ "$LAST_OUT" == "hello linx" ]]; then
  ok "static chroot hello (rc=0)"
else
  bad "static chroot hello: rc=$LAST_RC out='$LAST_OUT'"
fi

# 2. dynamic linx binary: signal handler restore, fork/pipe/wait, return 42
run_chroot /usr/bin/e25-dyn
if (( LAST_RC == 42 )) && [[ "$LAST_OUT" == "dynamic chroot linx" ]]; then
  ok "dynamic chroot dyn-smoke (rc=42, signal+fork+pipe)"
else
  bad "dynamic chroot e25-dyn: rc=$LAST_RC out='$LAST_OUT'"
fi

# 3. bash command substitution and pipeline (rt_sigreturn / SIGCHLD path)
run_chroot /usr/bin/bash -c 'x=$(echo subst-ok); echo "$x"; echo pipe-ok | { read l; echo "$l"; }'
if (( LAST_RC == 0 )) && [[ "$LAST_OUT" == $'subst-ok\npipe-ok' ]]; then
  ok "bash command substitution + pipe (rc=0)"
else
  bad "bash command substitution + pipe: rc=$LAST_RC out='$LAST_OUT'"
fi

# 4. ldd script via shebang (/bin/bash -> /usr/bin/bash)
run_chroot /usr/bin/ldd /usr/bin/e25-dyn
if (( LAST_RC == 0 )) && [[ "$LAST_OUT" == *"libc.so.6 => /lib/libc.so.6"* ]]; then
  ok "ldd e25-dyn (libc.so.6 => /lib/libc.so.6)"
else
  bad "ldd e25-dyn: rc=$LAST_RC out='$LAST_OUT'"
fi

printf 'RESULT: %d passed, %d failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
