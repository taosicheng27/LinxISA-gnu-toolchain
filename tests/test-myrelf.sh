#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# ELF 结构、节头、符号表、动态段与重定位综合回归验证（tests/myrelf.c）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../scripts/00-env.sh
source "$ROOT/scripts/00-env.sh"

SRC="$ROOT/tests/myrelf.c"
require_file "$SRC"

CROSS_GCC="$LFS/tools/bin/$LFS_TGT-gcc"
QEMU_BIN="$GNU_LFS/build/qemu-static/qemu-linx64"
if [[ ! -x "$QEMU_BIN" ]]; then
  QEMU_BIN="$QEMU_USER"
fi

if [[ ! -x "$CROSS_GCC" || ! -f "$LFS/lib/libc.so.6" ]]; then
  printf 'SKIP: cross toolchain/sysroot not built yet (%s)\n' "$CROSS_GCC"
  exit 0
fi

WORK="$TMP_ROOT/test-myrelf.$$"
mkdir -p "$WORK"
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0
ok()  { printf '  PASS %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '  FAIL %s\n' "$*"; FAIL=$((FAIL + 1)); }

for mode in "pie:-O2 -fPIE -pie" "nopie:-O2 -fno-pie -no-pie" "static:-O2 -static"; do
  name="${mode%%:*}"
  flags="${mode#*:}"
  bin="$WORK/myrelf-$name"
  # shellcheck disable=SC2086
  if "$CROSS_GCC" -std=c17 $flags "$SRC" -o "$bin"; then
    ok "compile myrelf ($name: $flags)"
  else
    bad "compile myrelf ($name: $flags)"
    continue
  fi
  if [[ "$name" == "static" ]]; then
    run_cmd=("$QEMU_BIN" "$bin" "$bin")
  else
    run_cmd=("$QEMU_BIN" -L "$LFS" "$bin" "$bin")
  fi
  if "${run_cmd[@]}" >"$WORK/out-$name.log" 2>&1 && grep -q "after_main_func" "$WORK/out-$name.log"; then
    ok "execute myrelf self-parse ($name)"
  else
    bad "execute myrelf self-parse ($name)"
  fi
done

printf '\nRESULT: %d passed, %d failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
