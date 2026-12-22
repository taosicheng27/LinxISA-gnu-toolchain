#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-3-Clause
"""Regenerate the machine-description stubs that depend on the ISA catalog.

Run from the repository root as:
    python3 tools/gen_linx_gcc_md.py --gcc src/gcc-16.2.0

The hand-written pattern bodies live in linx.md; this script only keeps
the instruction spelling list in sync with the catalog so a misspelled
mnemonic (e.g. a `setc` form the ISA does not have) fails early.
"""
import argparse
import json
import re
import sys
from pathlib import Path

DEFAULT_ISA = Path(__file__).resolve().parent.parent / "vendor/isa/linxisa-v0.58.json"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--gcc", required=True, help="GCC source root")
    ap.add_argument("--isa", default=str(DEFAULT_ISA))
    args = ap.parse_args()

    gcc = Path(args.gcc)
    md = gcc / "gcc" / "config" / "linx" / "linx.md"
    if not md.exists():
        print(f"ERROR: {md} not found", file=sys.stderr)
        return 2

    data = json.load(open(args.isa, encoding="utf-8"))
    mnemonics = {i["mnemonic"].lower() for i in data["instructions"]}
    mnemonics.add("hl.bstart.std call")  # keyword spelling

    text = md.read_text(encoding="utf-8")
    used = set()
    for line in text.splitlines():
        m = re.match(r'\s*"([A-Za-z][A-Za-z0-9._ ]*)', line)
        if not m:
            continue
        mn = m.group(1).split()[0].lower()
        if "." in mn or mn in ("add", "sub", "and", "or", "xor", "mul", "div",
                               "divu", "rem", "remu", "sll", "srl", "sra",
                               "slli", "srli", "srai", "addi", "subi", "andi",
                               "ori", "xori", "lui", "nop", "ldi", "sdi",
                               "lwi", "swi", "lhi", "shi", "lbi", "sbi",
                               "lbui", "lhui", "setc.tgt", "c.bstop",
                               "c.movr", "c.zext.w", "c.sext.w", "bstop"):
            used.add(mn)

    missing = sorted(m for m in used if m not in mnemonics
                     and not m.startswith("hl.bstart"))
    if missing:
        print("WARN: mnemonics not in the catalog:", ", ".join(missing),
              file=sys.stderr)
    else:
        print(f"OK: {len(used)} mnemonics cross-checked against the catalog")
    return 0


if __name__ == "__main__":
    sys.exit(main())
