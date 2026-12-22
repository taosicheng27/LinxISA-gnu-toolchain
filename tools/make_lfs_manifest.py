#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-3-Clause
"""make_lfs_manifest.py

从 LFS 13.1 的 md5sums 生成包清单，并标注 Linx 适配状态。
输出 TSV：md5  package  category  linx_status  note
"""

from __future__ import annotations

import argparse
import re
import sys
from collections import Counter
from pathlib import Path


def classify(name: str) -> tuple[str, str, str]:
    n = name.lower()
    if re.match(r"^(binutils|gcc|glibc)-", n):
        return "toolchain", "port-required", "Linx 后端/移植是核心工作"
    if n.startswith("linux-"):
        return "kernel", "replace-with-linx-6.18.8", "上游 7.1.8 无 arch/linx"
    if n.startswith("grub-"):
        return "boot", "skip-first-version", "无 linx 平台；首版用 QEMU -kernel"
    if n.startswith("libffi-"):
        return "runtime", "port-required", "需新增 linx64 ffi/sysv"
    if n.startswith("elfutils-"):
        return "runtime", "adapt", "ebl/backtrace 需 linx backend"
    if n.startswith("openssl-"):
        return "runtime", "adapt", "可用 no-asm C 路径"
    if re.match(r"^(systemd|dbus|util-linux|kmod|e2fsprogs|procps-ng|psmisc|iproute2)-", n):
        return "system", "verify-kernel-features", "依赖 cgroups/epoll/inotify/virtio 等"
    if re.match(r"^(python|perl|tcl|expect|dejagnu)-", n):
        return "language", "verify", "可能需 arch hints/跨构建适配"
    if n.endswith(".patch") or "-patch" in n:
        return "patch", "review", "确认与 Linx 修改兼容"
    return "userland", "portable", "通常可移植"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--md5sums", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--force", action="store_true", help="overwrite even if existing manifest has more packages")
    args = ap.parse_args()

    if not args.md5sums.exists():
        print(f"ERROR: not found: {args.md5sums}", file=sys.stderr)
        return 2

    rows = []
    for line in args.md5sums.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        parts = line.split(None, 1)
        if len(parts) != 2:
            continue
        md5, name = parts
        category, status, note = classify(name)
        rows.append((md5, name, category, status, note))

    rows.sort(key=lambda r: (r[2], r[1]))
    if args.out.exists() and not args.force:
        existing_lines = [
            ln for ln in args.out.read_text(encoding="utf-8").splitlines()
            if ln.strip() and not ln.startswith("#") and not ln.startswith("md5\t")
        ]
        if len(existing_lines) > len(rows):
            print(
                f"kept existing full catalog {args.out} "
                f"({len(existing_lines)} packages > {len(rows)} local subset; pass --force to overwrite)"
            )
            return 0

    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("w", encoding="utf-8") as fh:
        fh.write("# SPDX-License-Identifier: BSD-3-Clause\n")
        fh.write("md5\tpackage\tcategory\tlinx_status\tnote\n")
        for row in rows:
            fh.write("\t".join(row) + "\n")

    counts = Counter(r[2] for r in rows)
    print(f"wrote {args.out} ({len(rows)} packages)")
    for category, count in sorted(counts.items()):
        print(f"  {category:12s} {count}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
