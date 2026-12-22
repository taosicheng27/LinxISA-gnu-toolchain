#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# 生成 chapter10-image 用的 staging rootfs（幂等、可重复）。
#
# 输入：$LFS（已由 scripts/lfs/rootfs-fix.sh 固化 systemd 修复）
# 输出：$STAGE_DIR（默认 $LFS_BUILD/chapter10-image/root）
#
# 处理内容：
#   - 裁剪交叉工具链（tools/）、文档与本地化（man/doc/info/locale/i18n）、
#     libtool .la、GCC 插件/安装辅助目录；保留目标机 GCC/G++ 开发环境
#     （gcc/g++/cpp/cc1/cc1plus、头文件、静态/动态运行库、binutils）
#   - 对目标工具链与静态库做 --strip-debug 裁剪调试信息（控制镜像尺寸）
#   - 固化 rootfs 修复（调用 rootfs-fix.sh，幂等）
#   - 生成 /usr/lib/udev/hwdb.bin（宿主 systemd-hwdb --root --usr update）
#   - 清理 /root、/run、/tmp、/var/log 等易变目录
#   - 尺寸与关键文件断言
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=./00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

STAGE_DIR="${STAGE_DIR:-$LFS_BUILD/chapter10-image/root}"
require_file "$LFS/usr/lib/systemd/systemd"
require_file "$LFS/usr/bin/bash"
require_file "$LFS/lib/ld-linux-linx64.so.1"
require_file "$LFS/lib/libc.so.6"
require_file "$LFS/sbin/agetty"
require_file "$ROOT/scripts/lfs/rootfs-fix.sh"
command -v systemd-hwdb >/dev/null ||
  die "host systemd-hwdb not found (needed to build hwdb.bin)"

log "staging rootfs: $LFS -> $STAGE_DIR"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR"

# 1. 复制并裁剪。tar 保留符号链接/权限。只裁掉交叉工具链（tools/）、
#    文档/本地化、.la 与 GCC 插件/安装辅助目录；保留目标机 gcc/g++ 开发环境。
tar -C "$LFS" \
  --exclude='./tools' \
  --exclude='./usr/share/doc' \
  --exclude='./usr/share/info' \
  --exclude='./usr/share/locale' \
  --exclude='./usr/share/i18n' \
  --exclude='./usr/share/man' \
  --exclude='./usr/share/gcc-*' \
  --exclude='*.la' \
  --exclude='./usr/libexec/gcc/*/*/plugin' \
  --exclude='./usr/libexec/gcc/*/*/install-tools' \
  --exclude='./usr/lib/gcc/*/*/plugin' \
  --exclude='./usr/lib/gcc/*/*/install-tools' \
  --exclude='./usr/sbin/iconvconfig' \
  -cf - . | tar -C "$STAGE_DIR" -xf -

# 1.1 裁剪调试信息：工具链可执行文件、静态库（.a）与 C++ 运行库。
#     保留符号表/动态符号与 .note.pto.isa；仅去掉 DWARF，可把 cc1/cc1plus
#     从 ~350M 降到 ~45M，保证镜像尺寸可控。
STRIP="$LFS_TOOLS/bin/$LFS_TGT-strip"
if [[ ! -x "$STRIP" ]]; then
  STRIP="$GNU_LFS_ROOT/out/binutils/bin/$LFS_TGT-strip"
fi
require_exec "$STRIP"
strip_one() {
  local f="$1"
  [[ -f "$f" && ! -L "$f" ]] || return 0
  [[ "$(head -c 4 "$f" 2>/dev/null)" == $'\x7fELF' ]] || return 0
  "$STRIP" --strip-debug "$f"
}
while IFS= read -r -d '' f; do strip_one "$f"; done < <(
  find "$STAGE_DIR/usr/bin" -maxdepth 1 -type f \( \
      -name 'gcc' -o -name 'g++' -o -name 'c++' -o -name 'cpp' \
      -o -name 'gcc-ar' -o -name 'gcc-nm' -o -name 'gcc-ranlib' \
      -o -name 'gcov' -o -name 'gcov-dump' -o -name 'gcov-tool' \
      -o -name 'gprof' -o -name 'ld.bfd' -o -name 'lto-dump' \
      -o -name 'linx64-unknown-linux-gnu-*' \) -print0
)
for dir in "$STAGE_DIR/usr/libexec/gcc" "$STAGE_DIR/usr/lib/gcc"; do
  [[ -d "$dir" ]] || continue
  while IFS= read -r -d '' f; do strip_one "$f"; done < <(
    find "$dir" -type f \( -name '*.a' -o -name '*.o' -o -perm -u+x \) -print0
  )
done
while IFS= read -r -d '' f; do strip_one "$f"; done < <(
  find "$STAGE_DIR/usr/lib" -maxdepth 1 -type f \( \
      -name '*.a' -o -name 'libstdc++.so.*' -o -name 'libgcc_s.so.*' \) -print0
)
log "toolchain debug info stripped"

# 2. 固化 rootfs 修复（对 staging 再跑一次，保证独立可用）。
bash "$ROOT/scripts/lfs/rootfs-fix.sh" "$STAGE_DIR"

# 3. 清理易变/临时内容，保留必须目录。
rm -rf "$STAGE_DIR/root"/* "$STAGE_DIR/tmp"/* "$STAGE_DIR/var/tmp"/* \
       "$STAGE_DIR/var/log"/* "$STAGE_DIR/var/cache"/* "$STAGE_DIR/run"/* 2>/dev/null || true
install -d -m 1777 "$STAGE_DIR/tmp" "$STAGE_DIR/var/tmp"
install -d -m 0755 "$STAGE_DIR/root" "$STAGE_DIR/run" "$STAGE_DIR/var/log" \
  "$STAGE_DIR/var/log/journal" "$STAGE_DIR/dev" "$STAGE_DIR/proc" \
  "$STAGE_DIR/sys"

# 4. 生成 udev hwdb（宿主 systemd-hwdb 可用；目标端 udevd 读取），并抹除字符串表中的宿主机 staging 前缀。
rm -f "$STAGE_DIR/usr/lib/udev/hwdb.bin"
systemd-hwdb --root="$STAGE_DIR" --usr update
require_file "$STAGE_DIR/usr/lib/udev/hwdb.bin"
chmod 0644 "$STAGE_DIR/usr/lib/udev/hwdb.bin"
python3 - "$STAGE_DIR" "$STAGE_DIR/usr/lib/udev/hwdb.bin" <<'PY'
import re, sys
from pathlib import Path
stage_prefix = sys.argv[1].rstrip("/").encode("utf-8")
hwdb_path = Path(sys.argv[2])
raw = bytearray(hwdb_path.read_bytes())
pat = re.compile(re.escape(stage_prefix) + rb"(/usr/lib/udev/hwdb\.d/[^\x00]+)")
for m in pat.finditer(bytes(raw)):
    guest_path = m.group(1)
    span_len = m.end() - m.start()
    raw[m.start():m.end()] = guest_path + (b"\x00" * (span_len - len(guest_path)))
hwdb_path.write_bytes(raw)
PY
chmod 0444 "$STAGE_DIR/usr/lib/udev/hwdb.bin"
hwdb_size=$(stat -c '%s' "$STAGE_DIR/usr/lib/udev/hwdb.bin")
(( hwdb_size > 1000000 )) || die "hwdb.bin too small: $hwdb_size bytes"
log "hwdb.bin generated and sanitized: $hwdb_size bytes"

# 5. PTO note 规范化：ld -r 产物（libc.so.6/ld.so/gcrt1.o）折叠为单条 184B
#    规范记录，保证镜像内所有 Linx ELF 的 .note.pto.isa 大小一致。
NORMALIZE="$ROOT/scripts/normalize-pto-note.py"
OBJCOPY="${PTO_NOTE_OBJCOPY:-$LFS_TOOLS/bin/$LFS_TGT-objcopy}"
if [[ ! -x "$OBJCOPY" ]]; then
  OBJCOPY="$GNU_LFS_ROOT/out/binutils/bin/$LFS_TGT-objcopy"
fi
require_file "$NORMALIZE"
require_exec "$OBJCOPY"
normalize_log="$(python3 "$NORMALIZE" --objcopy "$OBJCOPY" --tmp-dir "$TMP_ROOT" \
  "$STAGE_DIR" 2>&1)" || {
  printf '%s\n' "$normalize_log" >&2
  die "PTO note normalization failed"
}
log "PTO note: $(printf '%s\n' "$normalize_log" | tail -1)"
python3 "$NORMALIZE" --check "$STAGE_DIR" >/dev/null ||
  die "PTO note check failed after normalization"

# 6. 断言：关键运行时文件与裁剪结果。
for f in \
  "$STAGE_DIR/usr/lib/systemd/systemd" \
  "$STAGE_DIR/usr/bin/bash" \
  "$STAGE_DIR/usr/bin/systemctl" \
  "$STAGE_DIR/lib/ld-linux-linx64.so.1" \
  "$STAGE_DIR/lib/libc.so.6" \
  "$STAGE_DIR/sbin/agetty" \
  "$STAGE_DIR/usr/lib/udev/hwdb.bin" \
  "$STAGE_DIR/etc/fstab" \
  "$STAGE_DIR/etc/machine-id" \
  "$STAGE_DIR/etc/shadow" \
  "$STAGE_DIR/etc/nsswitch.conf" \
  "$STAGE_DIR/usr/bin/login" \
  "$STAGE_DIR/usr/bin/gcc" \
  "$STAGE_DIR/usr/bin/g++" \
  "$STAGE_DIR/usr/bin/cpp" \
  "$STAGE_DIR/usr/include/stdio.h" \
  "$STAGE_DIR/usr/include/c++/16.2.0/iostream" \
  "$STAGE_DIR/usr/libexec/gcc/linx64-unknown-linux-gnu/16.2.0/cc1" \
  "$STAGE_DIR/usr/libexec/gcc/linx64-unknown-linux-gnu/16.2.0/cc1plus" \
  "$STAGE_DIR/usr/lib/gcc/linx64-unknown-linux-gnu/16.2.0/libgcc.a" \
  "$STAGE_DIR/usr/lib/gcc/linx64-unknown-linux-gnu/16.2.0/libgcc_eh.a" \
  "$STAGE_DIR/usr/lib/libc.a" \
  "$STAGE_DIR/usr/lib/libm.a" \
  "$STAGE_DIR/usr/lib/libstdc++.a" \
  "$STAGE_DIR/usr/lib/libstdc++.so.6.0.36" \
  "$STAGE_DIR/usr/lib/libsupc++.a" \
  "$STAGE_DIR/usr/lib/libgcc_s.so.1" \
  "$STAGE_DIR/usr/sbin/ip" \
  "$STAGE_DIR/usr/bin/ping" \
  "$STAGE_DIR/etc/systemd/network/10-eth0.network" \
  "$STAGE_DIR/etc/systemd/system/serial-getty@ttyS0.service.d/login.conf"; do
  require_file "$f"
done
[[ -L "$STAGE_DIR/sbin/init" ]] || die "missing /sbin/init symlink"
[[ -L "$STAGE_DIR/usr/sbin/agetty" ]] || die "missing /usr/sbin/agetty symlink"
[[ -L "$STAGE_DIR/usr/bin/cc" ]] || die "missing /usr/bin/cc symlink"
[[ -L "$STAGE_DIR/etc/systemd/system/systemd-journal-flush.service" ]] ||
  die "systemd-journal-flush.service not masked"
grep -q '^systemd-network:' "$STAGE_DIR/etc/passwd" || die "systemd-network account missing"
for p in tools usr/share/man usr/share/doc usr/share/locale usr/share/info usr/share/i18n; do
  [[ ! -e "$STAGE_DIR/$p" ]] || die "should be pruned: /$p"
done
if find "$STAGE_DIR" -name '*.la' | grep -q .; then
  die "libtool .la files leaked into stage"
fi
# 目标机 gcc 静态链接必须带 -lgcc_eh，否则 libc.a 的 unwind 符号未解析。
static_trace="$("$QEMU_USER" -L "$STAGE_DIR" "$STAGE_DIR/usr/bin/gcc" -static -### \
  -x c /dev/null -o /dev/null 2>&1 || true)"
grep -q 'start-group -lgcc -lgcc_eh -lc --end-group' <<<"$static_trace" ||
  die "stage gcc specs missing -lgcc_eh in static link group"
if ! grep -q '^\*self_spec:' "$STAGE_DIR/usr/lib/gcc/linx64-unknown-linux-gnu/16.2.0/specs"; then
  die "stage gcc specs missing default --sysroot=/ self_spec"
fi

# 7. 尺寸预算（含目标 gcc/g++ 开发环境，strip-debug 后约 450M）。
stage_mb=$(du -sm "$STAGE_DIR" | awk '{print $1}')
log "stage size: ${stage_mb}M"
(( stage_mb <= 700 )) || die "stage too large: ${stage_mb}M (>700M)"

# 8. 目标二进制烟测：staging 内动态 bash 可运行。
smoke="$("$QEMU_USER" -L "$STAGE_DIR" "$STAGE_DIR/usr/bin/bash" -c 'echo STAGE_BASH_OK')" ||
  die "staging bash smoke failed"
grep -qx 'STAGE_BASH_OK' <<<"$smoke" || die "staging bash smoke unexpected: $smoke"
log "staging bash smoke OK"

log "staging rootfs ready: $STAGE_DIR"
