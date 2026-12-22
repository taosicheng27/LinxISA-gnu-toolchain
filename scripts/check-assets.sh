#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# 资产完整性检查：离线纯文本仓库资产（--static）或引导依赖 + LFS 包池 + note 一致性。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=./00-env.sh
source "$ROOT/scripts/00-env.sh"

FAST=0
NO_NOTE=0
REQUIRE_GLIBC=0
STATIC=0
for arg in "$@"; do
  case "$arg" in
    --fast) FAST=1 ;;
    --no-note) NO_NOTE=1 ;;
    --require-glibc) REQUIRE_GLIBC=1 ;;
    --static) STATIC=1 ;;
    -h|--help)
      echo "usage: check-assets.sh [--fast] [--no-note] [--require-glibc] [--static]"
      exit 0
      ;;
    *) die "unknown argument: $arg" ;;
  esac
done

FAIL=0
WARN=0
ok()   { printf '  OK   %s\n' "$*"; }
warn() { printf '  WARN %s\n' "$*"; WARN=$((WARN + 1)); }
bad()  { printf '  FAIL %s\n' "$*"; FAIL=$((FAIL + 1)); }

check_file() {
  if [[ -f "$1" ]]; then ok "$1"; else bad "missing file: $1"; fi
}
check_exec() {
  if [[ -x "$1" ]]; then ok "$1"; else bad "missing executable: $1"; fi
}

if (( STATIC == 1 )); then
  echo "== static repository assets =="
  for f in \
    VERSION LICENSE NOTICE CITATION.cff SECURITY.md CHANGELOG.md CONTRIBUTING.md README.md \
    linx-gnu-lfs-plan.md linx-gnu-lfs-stage.md \
    .editorconfig .gitattributes .gitignore \
    .github/workflows/ci.yml .github/pull_request_template.md \
    .github/ISSUE_TEMPLATE/bug_report.md .github/ISSUE_TEMPLATE/feature_request.md \
    LICENSES/BSD-3-Clause.txt LICENSES/GPL-3.0-or-later.txt LICENSES/GCC-exception-3.1.txt \
    LICENSES/LGPL-2.1-or-later.txt LICENSES/GPL-2.0-only.txt LICENSES/GPL-2.0-or-later.txt \
    LICENSES/Apache-2.0-WITH-LLVM-exception.txt LICENSES/MIT.txt \
    config/versions.env config/components.lock config/upstream-repos.tsv \
    config/external-sources.tsv config/lfs-stages.tsv config/other-projects.deny \
    config/isa/linxisa-v0.58.json config/kernel/config-linx-fixed \
    examples/README.md examples/hello.c examples/cxx_eh.cpp; do
    check_file "$ROOT/$f"
  done
  for x in \
    bootstrap.sh scripts/normalize-pto-note.py tests/test-pto-note-normalize.sh \
    scripts/lfs/rootfs-fix.sh scripts/lfs/rootfs-stage.sh \
    scripts/lfs/stages/chapter07-chroot.sh scripts/lfs/stages/chapter08-system.sh \
    scripts/lfs/stages/chapter10-image.sh; do
    check_exec "$ROOT/$x"
  done
  patch_count=0
  for p in "$ROOT"/patches/*/*.patch; do
    [[ -f "$p" ]] || bad "missing patch: $p"
    [[ -f "$p" ]] && patch_count=$((patch_count + 1))
  done
  if (( patch_count == 33 )); then
    ok "patches: 33"
  else
    bad "patches: expected 33, got $patch_count"
  fi
  if python3 - "$ROOT/config/isa/linxisa-v0.58.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as fh:
    data = json.load(fh)
assert len(data.get("instructions", [])) == 773
PY
  then
    ok "config/isa/linxisa-v0.58.json: 773 instructions parsed cleanly"
  else
    bad "config/isa/linxisa-v0.58.json: parse failed or instruction count != 773"
  fi
  echo
  if (( FAIL == 0 )); then
    printf 'RESULT: PASS (warnings: %d)\n' "$WARN"
    exit 0
  fi
  printf 'RESULT: FAIL (%d failures, %d warnings)\n' "$FAIL" "$WARN"
  exit 1
fi

check_boot_file() {
  if [[ -f "$1" ]]; then ok "$1"; else bad "missing file: $1 (run ./bootstrap.sh --from-source or --from-release)"; fi
}
check_boot_exec() {
  if [[ -x "$1" ]]; then ok "$1"; else bad "missing executable: $1 (run ./bootstrap.sh --from-source or --from-release)"; fi
}

echo "== baseline =="
check_boot_exec "$LLVM_BIN/clang"
check_boot_exec "$LLVM_BIN/ld.lld"
check_boot_exec "$LLVM_BIN/llvm-mc"
check_boot_exec "$QEMU_USER"
check_boot_exec "$QEMU_SYSTEM"
check_boot_file "$VMLINUX"
check_boot_file "$PROOF_INITRD"
check_boot_file "$INTERACTIVE_INITRD"
check_boot_file "$ISA_JSON"
check_boot_file "$MUSL_SYSROOT/lib/libc.a"
check_boot_file "$BASELINE/hello/hello-linx64.elf"
check_file "$BASE_KERNEL_CONFIG"

echo "== LFS package pool =="
check_boot_file "$LFS_PACKAGES/md5sums"
check_boot_file "$LFS_PACKAGES/wget-list"
check_boot_file "$LFS_PACKAGES/check.sh"
for pkg in "binutils-${BINUTILS_VERSION}.tar.xz" "gcc-${GCC_VERSION}.tar.xz" "glibc-${GLIBC_VERSION}.tar.xz"; do
  if [[ ! -s "$LFS_PACKAGES/$pkg" ]]; then
    bad "missing $pkg"
  else
    ok "$pkg"
  fi
done

if ((FAST == 0)) && [[ -f "$LFS_PACKAGES/md5sums" ]]; then
  echo "== md5 =="
  mkdir -p "$LOGS_ROOT"
  set +e
  (cd "$LFS_PACKAGES" && md5sum -c md5sums) >"$LOGS_ROOT/md5sum.log" 2>&1
  md5_rc=$?
  set -e
  md5_ok=$(grep -c ': OK$' "$LOGS_ROOT/md5sum.log" || true)
  md5_bad=$(grep -c ': FAILED$' "$LOGS_ROOT/md5sum.log" || true)
  if ((md5_rc == 0 && md5_bad == 0)); then
    ok "md5sum: ${md5_ok} ok, 0 failed"
  else
    bad "md5sum: ${md5_ok} ok, ${md5_bad} failed (see $LOGS_ROOT/md5sum.log)"
  fi

  if [[ -f "$LFS_PACKAGES/check.sh" ]]; then
    echo "== wget-list presence =="
    set +e
    missing=$(cd "$LFS_PACKAGES" && bash check.sh)
    set -e
    if [[ -z "$missing" ]]; then
      ok "wget-list: no missing files"
    else
      bad "wget-list missing: $missing"
    fi
  fi
fi

echo "== linx sources =="
for p in \
  "$GNU_LFS/src/binutils-2.47/bfd/elf64-linx.c" \
  "$GNU_LFS/src/gcc-16.2.0/gcc/config/linx/linx.h" \
  "$GNU_LFS/src/gcc-16.2.0/gcc/config/linx/linx.md" \
  "$GNU_LFS/src/glibc-2.44/version.h" \
  "$GNU_LFS/src/qemu-linx/meson.build" \
  "$GNU_LFS/src/linux-6.18.8-linx/arch/linx/Kconfig"; do
  if [[ -e "$p" ]]; then ok "$p"; else warn "not extracted yet: $p"; fi
done

if ((NO_NOTE == 0)); then
  echo "== note identity =="
  note_args=()
  ((REQUIRE_GLIBC)) && note_args+=(--require-glibc)
  if ! python3 "$ROOT/scripts/check-note-identity.py" "${note_args[@]}"; then
    bad "note identity mismatch"
  fi
fi

echo
if ((FAIL == 0)); then
  printf 'RESULT: PASS (warnings: %d)\n' "$WARN"
  exit 0
else
  printf 'RESULT: FAIL (%d failures, %d warnings)\n' "$FAIL" "$WARN"
  exit 1
fi
