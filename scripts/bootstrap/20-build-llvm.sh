#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# 阶段 20：从 LinxISA/llvm-project 锁定源码 + patches/llvm/0001-lld-linx-reloc-fixes.patch
#          编译生成 P03（vendor/llvm/：Clang/LLD/LLVM-MC 23 工具链与内置头文件）。
# 并发策略：编译期 --parallel $BOOTSTRAP_JOBS（<=8），链接期强制 -DLLVM_PARALLEL_LINK_JOBS=1。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./common.sh
source "$SCRIPT_DIR/common.sh"

FORCE=0
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    -h|--help) echo "usage: 20-build-llvm.sh [--force]"; exit 0 ;;
    *) die "unknown argument: $arg" ;;
  esac
done

LLVM_SRC="$BOOT_REPO/compiler/llvm"
LLVM_BUILD="$BOOT_WORK/build/llvm-23"
LLVM_PATCH="$ROOT/patches/llvm/0001-lld-linx-reloc-fixes.patch"
LLVM_DEST="$BASELINE/llvm"
LOG="$BOOT_LOG_DIR/20-llvm.log"

REQUIRED_EXECS=(
  clang clang-23 clang++ clang-cpp clang-cl
  lld ld.lld ld64.lld lld-link wasm-ld
  llvm-ar llvm-ranlib llvm-mc llvm-nm
  llvm-objcopy llvm-strip llvm-objdump
  llvm-readobj llvm-readelf
  clang-tblgen llvm-tblgen llvm-min-tblgen
)

if (( FORCE == 0 )); then
  all_ok=1
  for t in "${REQUIRED_EXECS[@]}"; do
    [[ -x "$LLVM_DEST/bin/$t" ]] || { all_ok=0; break; }
  done
  if (( all_ok )) && [[ -d "$LLVM_DEST/lib/clang/23/include" ]]; then
    log "[20] reusing existing P03 LLVM toolchain in $LLVM_DEST (use --force to rebuild)"
    exit 0
  fi
fi

require_file "$LLVM_SRC/llvm/CMakeLists.txt"
require_file "$LLVM_PATCH"

apply_patch_series "llvm-project" "$LLVM_SRC" "$LLVM_PATCH"

host_target="X86"
case "$(uname -m)" in
  aarch64|arm64) host_target="AArch64" ;;
esac

if (( FORCE )); then
  rm -rf "$LLVM_BUILD"
fi
mkdir -p "$LLVM_BUILD"

log "[20] configuring LLVM/Clang/LLD 23 (targets=${host_target}+LinxISA, link_jobs=1, build_jobs=$BOOTSTRAP_JOBS)"
cmake -S "$LLVM_SRC/llvm" -B "$LLVM_BUILD" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  '-DLLVM_ENABLE_PROJECTS=clang;lld' \
  "-DLLVM_TARGETS_TO_BUILD=$host_target" \
  -DLLVM_EXPERIMENTAL_TARGETS_TO_BUILD=LinxISA \
  -DLLVM_DEFAULT_TARGET_TRIPLE=linx64-unknown-linux-gnu \
  -DLLVM_PARALLEL_LINK_JOBS=1 \
  -DLLVM_APPEND_VC_REV=ON \
  -DLLVM_ENABLE_ZSTD=OFF \
  -DLLVM_INCLUDE_TESTS=OFF \
  -DLLVM_INCLUDE_BENCHMARKS=OFF \
  -DLLVM_INCLUDE_EXAMPLES=OFF \
  -DLLVM_INCLUDE_DOCS=OFF \
  >"$LOG" 2>&1 || { tail -n 60 "$LOG" >&2; die "LLVM cmake configure failed; see $LOG"; }

BUILD_TARGETS=(
  clang lld llvm-ar llvm-ranlib llvm-nm llvm-strip llvm-readobj llvm-readelf
  llvm-objdump llvm-mc llvm-objcopy clang-tblgen llvm-tblgen llvm-min-tblgen
  clang-resource-headers
)

log "[20] building LLVM/Clang/LLD 23 (--parallel $BOOTSTRAP_JOBS, see $LOG)"
cmake --build "$LLVM_BUILD" --parallel "$BOOTSTRAP_JOBS" --target "${BUILD_TARGETS[@]}" \
  >>"$LOG" 2>&1 || { tail -n 80 "$LOG" >&2; die "LLVM build failed; see $LOG"; }

log "[20] staging P03 into $LLVM_DEST"
rm -rf "$LLVM_DEST"
mkdir -p "$LLVM_DEST/bin" "$LLVM_DEST/lib/clang/23"

REAL_BINS=(
  clang-23 lld llvm-ar llvm-mc llvm-nm llvm-objcopy llvm-objdump llvm-readobj
  clang-tblgen llvm-tblgen llvm-min-tblgen
)
for b in "${REAL_BINS[@]}"; do
  require_exec "$LLVM_BUILD/bin/$b"
  cp -f "$LLVM_BUILD/bin/$b" "$LLVM_DEST/bin/$b"
  strip --strip-debug "$LLVM_DEST/bin/$b" 2>/dev/null || true
done

if [[ -f "$LLVM_BUILD/bin/llvm-lit" ]]; then
  cp -f "$LLVM_BUILD/bin/llvm-lit" "$LLVM_DEST/bin/llvm-lit"
  sed -i "s|$WORKSPACE|@WORKSPACE@|g" "$LLVM_DEST/bin/llvm-lit" 2>/dev/null || true
fi

ln -sfn clang-23 "$LLVM_DEST/bin/clang"
ln -sfn clang-23 "$LLVM_DEST/bin/clang++"
ln -sfn clang-23 "$LLVM_DEST/bin/clang-cpp"
ln -sfn clang-23 "$LLVM_DEST/bin/clang-cl"
ln -sfn lld "$LLVM_DEST/bin/ld.lld"
ln -sfn lld "$LLVM_DEST/bin/ld64.lld"
ln -sfn lld "$LLVM_DEST/bin/lld-link"
ln -sfn lld "$LLVM_DEST/bin/wasm-ld"
ln -sfn llvm-ar "$LLVM_DEST/bin/llvm-ranlib"
ln -sfn llvm-readobj "$LLVM_DEST/bin/llvm-readelf"
ln -sfn llvm-objcopy "$LLVM_DEST/bin/llvm-strip"

require_dir "$LLVM_BUILD/lib/clang/23/include"
cp -a "$LLVM_BUILD/lib/clang/23/include" "$LLVM_DEST/lib/clang/23/include"
cp -f "$LLVM_SRC/llvm/LICENSE.TXT" "$LLVM_DEST/LICENSE"

for t in "${REQUIRED_EXECS[@]}"; do
  require_exec "$LLVM_DEST/bin/$t"
done

ver_line="$("$LLVM_DEST/bin/clang" --version | head -n 1)"
log "[20] P03 ready: $ver_line"
