#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# 异地工作区自动重定位工具（幂等）。
#
# 解决预构建交叉工具链（build/lfs/tools）与目标 sysroot（build/lfs）在异地目录
# 运行时的编译期硬编码前缀问题：
#   1. 自动探测旧工作区前缀（来自交叉 gcc 编译期 --print-sysroot、ldscripts 与上次记录）；
#   2. 为交叉编译器（build/lfs/tools/lib/gcc/$LFS_TGT/*/specs）写入 *self_spec 默认
#      --sysroot=$LFS（调用方显式传 --sysroot=* 时仍可覆盖）；目标机原生 gcc 的
#      build/lfs/usr/lib/gcc/.../specs 保持 --sysroot=/ 不变；
#   3. 替换 ldscripts、libtool .la、mkheaders、gdb python 钩子及插件头文件中的旧工作区前缀；
#   4. 修正目标 sysroot 中 dbus session.conf 误带入的主机 TMPDIR 为标准 /tmp；
#   5. 记录当前 $WORKSPACE 到 build/.relocated-workspace，移动目录后下次运行任意脚本自动重定位。
set -euo pipefail

GNU_LFS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../config/versions.env
source "$GNU_LFS_ROOT/config/versions.env"

FORCE=0
QUIET=0
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    --quiet) QUIET=1 ;;
    -h|--help)
      echo "usage: relocate-workspace.sh [--force] [--quiet]"
      exit 0
      ;;
    *)
      echo "ERROR: unknown argument: $arg" >&2
      exit 2
      ;;
  esac
done

info() { (( QUIET )) || printf '[%s] [relocate] %s\n' "$(date '+%F %T')" "$*"; }

STAMP="$GNU_LFS_ROOT/build/.relocated-workspace"
if [[ ! -d "$LFS" ]]; then
  exit 0
fi
TARGET_WS="$WORKSPACE"
TARGET_LFS="$LFS"
if (( FORCE == 0 )) && [[ -f "$STAMP" ]] && [[ "$(cat "$STAMP" 2>/dev/null || true)" == "$WORKSPACE" ]]; then
  exit 0
fi

# 1. 收集所有可能残留的旧工作区根路径（无任何硬编码或虚拟路径字面量）
declare -A OLD_PREFIXES=()
if [[ -f "$STAMP" ]]; then
  prev_ws="$(cat "$STAMP" 2>/dev/null || true)"
  [[ -n "$prev_ws" && "$prev_ws" != "$TARGET_WS" ]] && OLD_PREFIXES["$prev_ws"]=1
fi

CROSS_GCC="$LFS/tools/bin/$LFS_TGT-gcc"
if [[ -x "$CROSS_GCC" ]]; then
  raw_sysroot="$("$CROSS_GCC" -print-sysroot 2>/dev/null || true)"
  if [[ "$raw_sysroot" == */build/lfs ]]; then
    cand="${raw_sysroot%/build/lfs}"
    [[ -n "$cand" && "$cand" != "$TARGET_WS" ]] && OLD_PREFIXES["$cand"]=1
  fi
fi

LDSCRIPT_MAIN="$LFS/tools/$LFS_TGT/lib/ldscripts/elf64linx.x"
if [[ -f "$LDSCRIPT_MAIN" ]]; then
  while IFS= read -r cand; do
    [[ -n "$cand" && "$cand" != "$TARGET_WS" ]] && OLD_PREFIXES["$cand"]=1
  done < <(sed -n 's|.*SEARCH_DIR("=\([^"]*\)/build/lfs/tools/.*|\1|p' "$LDSCRIPT_MAIN")
fi

for la_probe in "$LFS/tools/$LFS_TGT/lib/libstdc++.la" "$LFS/usr/lib/libmpfr.la" "$LFS/tools/lib/gcc/$LFS_TGT"/*/plugin/include/configargs.h; do
  [[ -f "$la_probe" ]] || continue
  while IFS= read -r cand; do
    [[ -n "$cand" && "$cand" != "$TARGET_WS" ]] && OLD_PREFIXES["$cand"]=1
  done < <(grep -oE "/[^[:space:]'\"]+/build/lfs" "$la_probe" 2>/dev/null \
             | sed 's|/build/lfs$||' | sort -u || true)
done

# 2. 更新宿主机交叉 GCC specs：注入默认 --sysroot 与 startfile 搜索路径 -B（保留 *lib 段）
for gccdir in "$LFS/tools/lib/gcc/$LFS_TGT"/*; do
  [[ -d "$gccdir" ]] || continue
  cat >"$gccdir/specs" <<SPECS
*lib:
%{pthread:-lpthread} %{shared:-lc} %{!shared:%{profile:-lc_p}%{!profile:-lc}}

*self_spec:
%{!--sysroot=*:--sysroot=$TARGET_LFS -B$TARGET_LFS/usr/lib/ -B$TARGET_LFS/lib/}
SPECS
  info "updated cross-gcc specs: $gccdir/specs (default --sysroot=$TARGET_LFS)"
done

# 3. 批量重写文本配置/元数据文件中的旧工作区前缀
if (( ${#OLD_PREFIXES[@]} > 0 )); then
  RELOCATE_QUIET="$QUIET" python3 - "$TARGET_WS" "$LFS" "${!OLD_PREFIXES[@]}" <<'PY'
import os
import sys
from pathlib import Path

new_ws = sys.argv[1]
lfs = Path(sys.argv[2])
old_prefixes = [p for p in sys.argv[3:] if p and p != new_ws]

candidates: list[Path] = []
for pattern in (
    "tools/*/lib/ldscripts/*",
    "tools/*/lib/*.la",
    "tools/*/lib/*-gdb.py",
    "tools/lib/gcc/*/*/install-tools/mkheaders.conf",
    "tools/libexec/gcc/*/*/install-tools/mkheaders",
    "tools/libexec/gcc/*/*/*.la",
    "tools/lib/gcc/*/*/plugin/include/*.h",
    "tools/lib/gcc/*/*/plugin/gtype.state",
    "usr/lib/*.la",
    "usr/lib/gcc/*/*/install-tools/mkheaders.conf",
    "usr/lib/gcc/*/*/plugin/include/*.h",
    "usr/lib/gcc/*/*/plugin/gtype.state",
    "usr/include/curses.h",
):
    candidates.extend(lfs.glob(pattern))

updated = 0
for path in candidates:
    if not path.is_file() or path.is_symlink():
        continue
    try:
        raw = path.read_bytes()
    except OSError:
        continue
    if b"\x00" in raw[:4096]:
        continue
    text = raw.decode("utf-8", "surrogateescape")
    orig = text
    for old in old_prefixes:
        text = text.replace(old, new_ws)
    if text != orig:
        path.write_bytes(text.encode("utf-8", "surrogateescape"))
        updated += 1

if updated and os.environ.get("RELOCATE_QUIET") != "1":
    print(f"[relocate] updated {updated} metadata/script file(s) under {lfs}")
PY
fi

# 4. 修正目标 sysroot 中 dbus session.conf 的 tmpdir（目标系统内应为 /tmp）
DBUS_SESSION="$LFS/usr/share/dbus-1/session.conf"
if [[ -f "$DBUS_SESSION" ]] && grep -q 'unix:tmpdir=.*/tmp' "$DBUS_SESSION"; then
  sed -i -E 's|<listen>unix:tmpdir=[^<]+</listen>|<listen>unix:tmpdir=/tmp</listen>|g' "$DBUS_SESSION"
  info "normalized target dbus session.conf tmpdir -> /tmp"
fi

# 5. 确保 out/qemu-linx64-static 相对软链有效
if [[ -x "$GNU_LFS_ROOT/build/qemu-static/qemu-linx64" ]]; then
  mkdir -p "$GNU_LFS_ROOT/out"
  ln -sfn "../build/qemu-static/qemu-linx64" "$GNU_LFS_ROOT/out/qemu-linx64-static"
fi

mkdir -p "$(dirname "$STAMP")"
printf '%s\n' "$WORKSPACE" >"$STAMP"
info "workspace relocated cleanly to $WORKSPACE"
