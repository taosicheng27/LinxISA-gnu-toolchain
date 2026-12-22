#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-3-Clause
"""gen_linx_binutils.py

从 LinxISA 机器可读目录生成 binutils 需要的 opcode 表：
  - include/opcode/linx.h   （枚举 + 结构体）
  - opcodes/linx-opc.c      （全量 773 form 的 mask/match/字段表）
  - opcodes/linx-dis.c      （表驱动反汇编）
  - opcodes/linx-asm.c      （选中子集的汇编编码数据，供 gas 使用）

设计：
  - 全量表保证 objdump 能反汇编任意 canonical form；
  - 汇编只覆盖当前子集（GCC/libc/kernel 会用到的标量/块/系统指令），
    其余 form 由逐步补齐的 `ASM_FORMS` 列表控制。
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

DEFAULT_ISA = Path(__file__).resolve().parent.parent / "vendor/isa/linxisa-v0.58.json"

# 当前 gas 需要支持的 form（按 mnemonic 精确匹配，可继续扩展）。
ASM_FORMS = {
    "ADD", "ADDI", "SUB", "SUBI", "AND", "ANDI", "OR", "ORI", "XOR", "XORI",
    "SLL", "SLLI", "SRL", "SRLI", "SRA", "SRAI",
"SLTU", "SLTI", "SLTIU",
    "MUL", "MULH", "DIV", "DIVU", "REM", "REMU",
    "LUI", "HL.LUI",
    "LDI", "SDI", "LWI", "SWI", "LHI", "SHI", "LBI", "SBI",
    "LBUI", "LHUI", "LWIU",
    "LD", "LW", "LH", "LHU", "LB", "LBU", "LWU",
    "SB", "SH", "SW", "SD",
    "SETC.EQ", "SETC.NE", "SETC.LT", "SETC.GT", "SETC.GE",
    "SETC.LTU", "SETC.GTU", "SETC.GEU",
    "SETC.EQI", "SETC.NEI", "SETC.LTI", "SETC.GEI",
    "SETC.LTUI", "SETC.GEUI",
    "SETC.TGT",
    "C.SETC.EQ", "C.SETC.NE", "C.SETC.LT", "C.SETC.LE", "C.SETC.GE",
    "C.SETC.TGT",
    "BSTART", "BSTART.CALL", "BSTART.ICALL", "BSTOP",
    "C.BSTART", "C.BSTOP",
    "FENTRY", "FRET.STK", "FRET.RA",
    "ACRC",
    "SSRGET", "SSRSET", "C.SSRGET", "HL.SSRGET",
    "CASW", "CASD", "CASH", "CASB",
    "LR.W", "LR.D", "LR.H", "LR.B",
    "SC.W", "SC.D", "SC.H", "SC.B",
    "SWAPW", "SWAPD", "SWAPH", "SWAPB",
    "CMP.EQ", "CMP.NE", "CMP.LT", "CMP.GE", "CMP.LTU", "CMP.GEU",
    "CMP.EQI", "CMP.LTI", "CMP.GEI",
    "C.MOVR", "C.MOVI", "C.ADD", "C.ADDI", "C.LDI", "C.SDI",
    "ADDW", "SUBW", "SUBIW", "CSEL", "C.SEXT.W",
    "ADDIW", "ANDIW", "ORIW", "XORIW",
    "SLLW", "SLLIW", "SRLW", "SRLIW", "SRAW", "SRAIW",
    "MULW", "DIVW", "DIVUW", "REMW", "REMUW", "MADD", "MADDW",
    "MAX", "MAXU", "MIN", "MINU", "CLZ", "CTZ", "REV",
    "C.AND", "C.OR", "C.SUB", "C.SLLI", "C.SRLI",
    "C.SEXT.B", "C.SEXT.H", "C.ZEXT.B", "C.ZEXT.H", "C.ZEXT.W",
    "C.LWI", "C.SWI",
    "CMP.GEUI", "CMP.LTUI", "CMP.NEI",
    "CMP.AND", "CMP.OR", "SETC.AND", "SETC.OR",
    "CLZ", "CTZ", "REV",
    "J", "JR",
    "LD", "ACRE", "ADDTPC", "SSRSWAP", "HL.SSRSET", "HL.ANDI",
    "HL.LD.PCR", "HL.LW.PCR", "HL.SW.PCR", "MSET", "BWI",
    "LW.PCR", "LH.PCR", "LHU.PCR", "LB.PCR", "LBU.PCR", "LD.PCR", "LWU.PCR",
    "SW.PCR", "SH.PCR", "SB.PCR", "SD.PCR",
    "HL.LH.PCR", "HL.LHU.PCR", "HL.LB.PCR", "HL.LBU.PCR", "HL.LWU.PCR",
    "HL.SH.PCR", "HL.SB.PCR", "HL.SD.PCR",
    "TLB.IALL", "FENCE.I", "FENCE.D", "BSTART.STD", "BSTART.SYS",
    "L.BSTART.STD", "L.BSTART.FP", "L.BSTART.SYS",
"FENCE",
}

# 关键字 form 的显式编码覆盖：(mask, match, length_bits)。
# 这些值来自 LLVM MC 对同一 ISA form 的实际输出。
ENCODING_OVERRIDES = {
    "C.BSTART.STD:FALL": (0xffff, 0x0800, 16),
    "C.BSTART.STD:IND":  (0xffff, 0x2800, 16),
    "C.BSTART.STD:RET":  (0xffff, 0x3800, 16),
    "BSTART.STD:FALL":   (0xffffffff, 0x00001001, 32),
    "BSTART.STD:IND":    (0xffffffff, 0x00005001, 32),
    "BSTART.STD:RET":    (0xffffffff, 0x00007001, 32),
    "BSTART.SYS:FALL":   (0xffffffff, 0x00001081, 32),
    # BrType lives in bits 44..47; the catalog mask only covers bits 0..6,
    # so the keyword variants need an explicit composite mask.
    "L.BSTART.STD:FALL":   (0x0000ffffffffffff, 0x000010010000000f, 64),
    "L.BSTART.STD:DIRECT": (0x00000f010000007f, 0x000020010000000f, 64),
    "L.BSTART.STD:COND":   (0x00000f010000007f, 0x000030010000000f, 64),
    "L.BSTART.STD:CALL":   (0x00000f010000007f, 0x000040010000000f, 64),
    # LLVM MC encodes the FP/SYS/FALL headers with the engine byte in
    # bits 40..47; the catalog masks do not distinguish them.
    "L.BSTART.FP:FALL":    (0x0000ffffffffffff, 0x000081010000000f, 64),
    "L.BSTART.FP:DIRECT":  (0x0000ff010000007f, 0x000081010000200f, 64),
    "L.BSTART.FP:COND":    (0x0000ff010000007f, 0x000081010000300f, 64),
    "L.BSTART.FP:CALL":    (0x0000ff010000007f, 0x000081010000400f, 64),
    "L.BSTART.SYS:FALL":   (0x0000ffffffffffff, 0x000011010000000f, 64),
}

# asm 模板里的寄存器名 -> 5 位编码（与 LLVM RegisterInfo 一致）。
REGISTERS = {
    "zero": 0, "sp": 1,
    "a0": 2, "a1": 3, "a2": 4, "a3": 5, "a4": 6, "a5": 7, "a6": 8, "a7": 9,
    "ra": 10,
    "s0": 11, "s1": 12, "s2": 13, "s3": 14, "s4": 15,
    "s5": 16, "s6": 17, "s7": 18, "s8": 19,
    "x0": 20, "x1": 21, "x2": 22, "x3": 23,
    # queue aliases（作为源；作为目标是 push 编码）
    "t#1": 24, "t#2": 25, "t#3": 26, "t#4": 27,
    "u#1": 28, "u#2": 29, "u#3": 30, "u#4": 31,
}
QUEUE_DST = {"t": 31, "u": 30}

# Catalog spellings that differ from the assembly syntax (only the 48-bit
# fused call uses a space instead of a dot).
CATALOG_ALIAS = {"HL.BSTART.CALL": "HL.BSTART CALL"}

# mnemonic -> 操作数模板。只列子集；模板用 Python format 风格描述：
#   R  = 5-bit 寄存器
#   I<n> = 有符号立即数，宽度 n
#   U<n> = 无符号立即数，宽度 n
#   T    = 分支/调用目标（有符号，宽度由 encoding 决定）
# 字段名与 ISA JSON 对齐，便于直接查位域。
ASM_TEMPLATES = {
    # R-type ALU: add SrcL, SrcR, ->Rd
    "ADD":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "SUB":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "AND":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "OR":   ["R:SrcL", "R:SrcR", "R:RegDst"],
    "XOR":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "SLL":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "SRL":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "SRA":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "MUL":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "DIV":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "DIVU": ["R:SrcL", "R:SrcR", "R:RegDst"],
    "REM":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "REMU": ["R:SrcL", "R:SrcR", "R:RegDst"],
    # I-type ALU: addi SrcL, uimm12, ->Rd
    "ADDI": ["R:SrcL", "U:uimm12", "R:RegDst"],
    "SUBI": ["R:SrcL", "U:uimm12", "R:RegDst"],
    "ANDI": ["R:SrcL", "I:simm12", "R:RegDst"],
    "ORI":  ["R:SrcL", "I:simm12", "R:RegDst"],
    "XORI": ["R:SrcL", "I:simm12", "R:RegDst"],
    "SLLI": ["R:SrcL", "U:shamt", "R:RegDst"],
    "SRLI": ["R:SrcL", "U:shamt", "R:RegDst"],
    "SRAI": ["R:SrcL", "U:shamt", "R:RegDst"],
    # LUI
    "LUI":   ["U:imm20", "R:RegDst"],
    "HL.LUI":["U:imm", "R:RegDst"],
    # load/store: the displacement is scaled by the access width.
    "LDI": ["M:SrcL:simm12:3", "R:RegDst"],
    "SDI": ["R:SrcL", "M:SrcR:simm12:3"],
    "LWI": ["M:SrcL:simm12:2", "R:RegDst"],
    "SWI": ["R:SrcL", "M:SrcR:simm12:2"],
    "LHI": ["M:SrcL:simm12:1", "R:RegDst"],
    "SHI": ["R:SrcL", "M:SrcR:simm12:1"],
    "LBI": ["M:SrcL:simm12:0", "R:RegDst"],
    "SBI": ["R:SrcL", "M:SrcR:simm12:0"],
    "LBUI":["M:SrcL:simm12:0", "R:RegDst"],
    "LHUI":["M:SrcL:simm12:1", "R:RegDst"],
    # setc
    "SETC.EQ": ["R:SrcL", "R:SrcR"],
    "SETC.NE": ["R:SrcL", "R:SrcR"],
    "SETC.LT": ["R:SrcL", "R:SrcR"],
    "SETC.GE": ["R:SrcL", "R:SrcR"],
    "SETC.LTU":["R:SrcL", "R:SrcR"],
    "SETC.GEU":["R:SrcL", "R:SrcR"],
    "SETC.TGT":["R:SrcL"],
    "SETC.EQI":["R:SrcL", "I:simm12"],
    "SETC.NEI":["R:SrcL", "I:simm12"],
    "SETC.LTI":["R:SrcL", "I:simm12"],
    "SETC.GEI":["R:SrcL", "I:simm12"],
    "SETC.LTUI":["R:SrcL", "U:uimm12"],
    "SETC.GEUI":["R:SrcL", "U:uimm12"],
    # Register-index loads/stores: [base, index<<shamt].
    "LD":       ["M2:SrcL:SrcR:SrcRType", "R:RegDst"],
    "LW":       ["M2:SrcL:SrcR:SrcRType", "R:RegDst"],
    "LH":       ["M2:SrcL:SrcR:SrcRType", "R:RegDst"],
    "LHU":      ["M2:SrcL:SrcR:SrcRType", "R:RegDst"],
    "LB":       ["M2:SrcL:SrcR:SrcRType", "R:RegDst"],
    "LBU":      ["M2:SrcL:SrcR:SrcRType", "R:RegDst"],
    "LWU":      ["M2:SrcL:SrcR:SrcRType", "R:RegDst"],
    "SB":       ["R:SrcD", "M2:SrcL:SrcR:SrcRType"],
    "SH":       ["R:SrcD", "M2:SrcL:SrcR:SrcRType"],
    "SW":       ["R:SrcD", "M2:SrcL:SrcR:SrcRType"],
    "SD":       ["R:SrcD", "M2:SrcL:SrcR:SrcRType"],
    "ACRE":     ["U:RRA_Type"],
    "ADDTPC":   ["I:imm20", "R:RegDst"],
    "SSRSWAP":  ["R:SrcL", "U:SSR_ID", "R:RegDst"],
    "HL.SSRSET":["R:SrcL", "U:SSR_ID"],
    "HL.ANDI":  ["R:SrcL", "I:simm24", "R:RegDst"],
    "LW.PCR":   ["Y:simm17", "R:RegDst"],
    "LH.PCR":   ["Y:simm17", "R:RegDst"],
    "LHU.PCR":  ["Y:simm17", "R:RegDst"],
    "LB.PCR":   ["Y:simm17", "R:RegDst"],
    "LBU.PCR":  ["Y:simm17", "R:RegDst"],
    "LD.PCR":   ["Y:simm17", "R:RegDst"],
    "LWU.PCR":  ["Y:simm17", "R:RegDst"],
    "SW.PCR":   ["R:SrcL", "Y:simm"],
    "SH.PCR":   ["R:SrcL", "Y:simm"],
    "SB.PCR":   ["R:SrcL", "Y:simm"],
    "SD.PCR":   ["R:SrcL", "Y:simm"],
    "HL.LD.PCR":["Y:simm", "R:RegDst"],
    "HL.LW.PCR":["Y:simm", "R:RegDst"],
    "HL.LH.PCR":["Y:simm", "R:RegDst"],
    "HL.LHU.PCR":["Y:simm", "R:RegDst"],
    "HL.LB.PCR":["Y:simm", "R:RegDst"],
    "HL.LBU.PCR":["Y:simm", "R:RegDst"],
    "HL.LWU.PCR":["Y:simm", "R:RegDst"],
    "HL.SW.PCR":["R:SrcL", "Y:simm"],
    "HL.SH.PCR":["R:SrcL", "Y:simm"],
    "HL.SB.PCR":["R:SrcL", "Y:simm"],
    "HL.SD.PCR":["R:SrcL", "Y:simm"],
    "MSET":     ["L:"],
    "BWI":      ["R:SrcL"],
    "TLB.IALL": [],
    "FENCE.I":  [],
    "FENCE.D":  ["U:PRED_IMM", "U:SUCC_IMM"],
    # Block headers.
    "BSTART.STD:FALL":   [],
    "BSTART.STD:IND":    [],
    "BSTART.STD:RET":    [],
    "BSTART.STD:DIRECT": ["T:simm17"],
    "BSTART.STD:COND":   ["T:simm17"],
    "BSTART.SYS:FALL":   [],
    "HL.BSTART.STD:FALL":   [],
    "HL.BSTART.STD:DIRECT": ["T:simm"],
    "HL.BSTART.STD:COND":   ["T:simm"],
    "HL.BSTART.STD:CALL":   ["T:simm"],
    "L.BSTART.FP:FALL":    [],
    "L.BSTART.FP:DIRECT":  ["T:simm"],
    "L.BSTART.FP:COND":    ["T:simm"],
    "L.BSTART.FP:CALL":    ["T:simm"],
    "L.BSTART.SYS:FALL":   [],
    "L.BSTART.STD:FALL":   ["T:simm"],
    "L.BSTART.STD:DIRECT": ["T:simm"],
    "L.BSTART.STD:COND":   ["T:simm"],
    "L.BSTART.STD:CALL":   ["T:simm"],
    "ADDIW": ["R:SrcL", "U:uimm12", "R:RegDst"],
    "ANDIW": ["R:SrcL", "I:simm12", "R:RegDst"],
    "ORIW":  ["R:SrcL", "I:simm12", "R:RegDst"],
    "XORIW": ["R:SrcL", "I:simm12", "R:RegDst"],
    "SLLW":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "SLLIW": ["R:SrcL", "U:shamt", "R:RegDst"],
    "SRLW":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "SRLIW": ["R:SrcL", "U:shamt", "R:RegDst"],
    "SRAW":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "SRAIW": ["R:SrcL", "U:shamt", "R:RegDst"],
    "MULW":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "DIVW":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "DIVUW": ["R:SrcL", "R:SrcR", "R:RegDst"],
    "REMW":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "REMUW": ["R:SrcL", "R:SrcR", "R:RegDst"],
    "MADD":  ["R:SrcL", "R:SrcR", "R:SrcD", "R:RegDst"],
    "MADDW": ["R:SrcL", "R:SrcR", "R:SrcD", "R:RegDst"],
    "MAX":   ["R:SrcL", "R:SrcR", "R:RegDst"],
    "MAXU":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "MIN":   ["R:SrcL", "R:SrcR", "R:RegDst"],
    "MINU":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "CMP.GEUI":["R:SrcL", "U:uimm12", "R:RegDst"],
    "CMP.AND": ["R:SrcL", "R:SrcR", "R:RegDst"],
    "CMP.OR":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "SETC.AND":["R:SrcL", "R:SrcR"],
    "SETC.OR": ["R:SrcL", "R:SrcR"],
    # CLZ/CTZ take N only; MAX/MIN and the masked ops take M and N.
    "CLZ":     ["R:SrcL", "U:imml", "R:RegDst"],
    "CTZ":     ["R:SrcL", "U:imml", "R:RegDst"],
    "REV":     ["R:SrcL", "U:imml", "U:immr", "R:RegDst"],
    "CMP.LTUI":["R:SrcL", "U:uimm12", "R:RegDst"],
    "CMP.NEI": ["R:SrcL", "I:simm12", "R:RegDst"],
    "J":     ["T:simm22"],
    "JR":    ["R:SrcL", "I:simm12"],
    "C.AND": ["R:SrcL", "R:SrcR"],
    "C.OR":  ["R:SrcL", "R:SrcR"],
    "C.SUB": ["R:SrcL", "R:SrcR"],
    "C.SLLI":["U:uimm5"],
    "C.SRLI":["U:uimm5"],
    "C.SEXT.B":["R:SrcL"],
    "C.SEXT.H":["R:SrcL"],
    "C.ZEXT.B":["R:SrcL"],
    "C.ZEXT.H":["R:SrcL"],
    "C.ZEXT.W":["R:SrcL"],
    "ADDW":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "SUBW":  ["R:SrcL", "R:SrcR", "R:RegDst"],
    "SUBIW": ["R:SrcL", "U:uimm12", "R:RegDst"],
    "CSEL":  ["R:SrcP", "R:SrcL", "R:SrcR", "R:RegDst"],
    "C.SEXT.W": ["R:SrcL"],
    "CMP.EQ": ["R:SrcL", "R:SrcR", "R:RegDst"],
    "CMP.NE": ["R:SrcL", "R:SrcR", "R:RegDst"],
    "CMP.LT": ["R:SrcL", "R:SrcR", "R:RegDst"],
    "CMP.GE": ["R:SrcL", "R:SrcR", "R:RegDst"],
    "CMP.LTU":["R:SrcL", "R:SrcR", "R:RegDst"],
    "CMP.GEU":["R:SrcL", "R:SrcR", "R:RegDst"],
    "CMP.EQI":["R:SrcL", "I:simm12", "R:RegDst"],
    "CMP.LTI":["R:SrcL", "I:simm12", "R:RegDst"],
    "CMP.GEI":["R:SrcL", "I:simm12", "R:RegDst"],
    "C.MOVR": ["R:SrcL", "R:RegDst"],
    "C.MOVI": ["I:simm5", "R:RegDst"],
    "C.ADD":  ["R:SrcL", "R:SrcR"],
    "C.ADDI": ["R:SrcL", "I:simm5"],
    # Atomics: `[base]`, optional source, optional compare value.
    # LR carries a reserved SrcZero field (bits 20..24) that must be 0.
    "LR.W":  ["B:SrcL", "R:RegDst"],
    "LR.D":  ["B:SrcL", "R:RegDst"],
    "LR.H":  ["B:SrcL", "R:RegDst"],
    "LR.B":  ["B:SrcL", "R:RegDst"],
    "SC.W":  ["R:SrcL", "B:SrcR", "R:RegDst"],
    "SC.D":  ["R:SrcL", "B:SrcR", "R:RegDst"],
    "SC.H":  ["R:SrcL", "B:SrcR", "R:RegDst"],
    "SC.B":  ["R:SrcL", "B:SrcR", "R:RegDst"],
    "SWAPW": ["B:SrcL", "R:SrcR", "R:RegDst"],
    "SWAPD": ["B:SrcL", "R:SrcR", "R:RegDst"],
    "SWAPH": ["B:SrcL", "R:SrcR", "R:RegDst"],
    "SWAPB": ["B:SrcL", "R:SrcR", "R:RegDst"],
    "CASW":  ["B:SrcL", "R:SrcR", "R:SrcD", "R:RegDst"],
    "CASD":  ["B:SrcL", "R:SrcR", "R:SrcD", "R:RegDst"],
    "CASH":  ["B:SrcL", "R:SrcR", "R:SrcD", "R:RegDst"],
    "CASB":  ["B:SrcL", "R:SrcR", "R:SrcD", "R:RegDst"],
    "C.LDI":  ["M:SrcL:simm5:3"],
    "C.SDI":  ["M:SrcL:simm5:3"],
    "C.LWI":  ["M:SrcL:simm5:2"],
    "C.SWI":  ["M:SrcL:simm5:2"],
    "C.SETC.EQ": ["R:SrcL", "R:SrcR"],
    "C.SETC.NE": ["R:SrcL", "R:SrcR"],
    "C.SETC.GE": ["R:SrcL", "R:SrcR"],
    "C.SETC.TGT":["R:SrcL"],
    # block control: keys are "mnemonic:keyword" for forms that take one.
    "BSTART:DIRECT":  ["T:simm25"],
    "BSTART:COND":    ["T:simm25"],
    # Fused calls: the return target sits in the instruction's own uimm5
    # field (LLVM spells the 48-bit form `HL.BSTART.CALL`; the catalog
    # mnemonic is `HL.BSTART CALL`).
    "BSTART.CALL":    ["T:simm12", "Q:uimm5"],
    "BSTART.ICALL":   ["Q:uimm5"],
    "HL.BSTART.CALL": ["T:simm25", "Q:uimm5"],
    "BSTOP":          [],
    "C.BSTART:DIRECT": ["T:simm12"],
    "C.BSTART:COND":   ["T:simm12"],
    "C.BSTART.STD:FALL": ["K:"],
    "C.BSTART.STD:IND":  ["K:"],
    "C.BSTART.STD:RET":  ["K:"],
    "HL.BSTART.STD:FALL":   [],
    "HL.BSTART.STD:DIRECT": ["T:simm"],
    "HL.BSTART.STD:COND":   ["T:simm"],
    "HL.BSTART.STD:CALL":   ["T:simm"],
    "C.BSTOP":        [],
    "FENTRY":       ["F:SrcBegin:SrcEnd"],
    "FRET.STK":     ["F:ra:DstEnd"],
    "FRET.RA":      ["F:DstBegin:DstEnd"],
    # system
    "ACRC":     ["U:RST_Type"],
    "SSRGET":   ["U:SSR_ID", "R:RegDst"],
    "SSRSET":   ["R:SrcL", "U:SSR_ID"],
    "C.SSRGET": ["U:SSRID"],
    "HL.SSRGET":["U:SSR_ID", "R:RegDst"],
}


def load_isa(path: Path) -> dict:
    with path.open(encoding="utf-8") as fh:
        return json.load(fh)


def part_info(item: dict) -> tuple[int, int, list[dict]]:
    """返回 (mask, match, fields)；fields 是扁平化的字段列表。"""
    parts = item["encoding"]["parts"]
    # 目前所有 form 都只有一个 part；多 part 的取第一个并标记。
    p = parts[0]
    mask = int(p["mask"], 16) if isinstance(p["mask"], str) else 0
    match = int(p["match"], 16) if isinstance(p["match"], str) else 0
    fields = []
    for f in p.get("fields", []):
        fields.append(
            {
                "name": f["name"],
                "signed": f.get("signed"),
                "pieces": f.get("pieces", []),
            }
        )
    return mask, match, fields


def c_ident(name: str) -> str:
    return re.sub(r"[^A-Za-z0-9_]", "_", name).upper()


# --- disassembly operand descriptors -------------------------------------
#
# The ISA catalog's `asm` string is the canonical spelling.  For disassembly
# we only need to know, for each printed operand, which encoded field to
# read and how to render it.  This resolver maps the catalog text onto the
# field list; anything it cannot classify is printed as a raw selector.

_REG_FIELDS = {
    "SrcL", "SrcR", "SrcP", "SrcD", "SrcZero", "SrcBegin", "SrcEnd",
    "RegSrc", "RegSrc0", "RegSrc1", "RegSrc2", "DstBegin", "DstEnd",
}
_DST_FIELDS = {"RegDst", "RegDst0", "RegDst1"}

# Hand-written immediate operand names in the catalog asm text.
HAND_IMM_NAMES = {
    "CLZ": {"M": "imml"},
    "CTZ": {"M": "imml"},
    "REV": {"M": "imml", "N": "immr"},
}

# Access width (log2) of the immediate-form load/store mnemonics.  The
# encoded displacement is in units of the access size, not bytes.
IMM_SCALE = {
    "LBI": 0, "SBI": 0, "LBUI": 0,
    "LHI": 1, "SHI": 1, "LHUI": 1,
    "LWI": 2, "SWI": 2, "LWIU": 2,
    "LDI": 3, "SDI": 3,
    "C.LWI": 2, "C.SWI": 2,
    "C.LDI": 3, "C.SDI": 3,
}


def _strip_modifiers(text: str) -> str:
    out = []
    depth = 0
    i = 0
    while i < len(text):
        ch = text[i]
        # `<<N` is the element shift; the `<...>` that follows belongs to
        # it, not to the modifier nesting.
        if ch == "<" and i + 1 < len(text) and text[i + 1] == "<":
            out.append("<<")
            i += 2
            if i < len(text) and text[i] == "<":
                j = text.find(">", i)
                if j < 0:
                    j = len(text)
                out.append(text[i + 1:j])
                i = j + 1
            continue
        if ch == "<":
            depth += 1
            i += 1
            continue
        if ch == ">":
            depth = max(0, depth - 1)
            i += 1
            continue
        if depth == 0:
            out.append(ch)
        i += 1
    return "".join(out)


def _split_operands(asm: str) -> list[str]:
    body = asm.split(" ", 1)[1] if " " in asm else ""
    parts, cur, depth = [], "", 0
    i = 0
    while i < len(body):
        ch = body[i]
        # `<<N` (element shift) is not a nested modifier block.
        if ch == "<" and i + 1 < len(body) and body[i + 1] == "<":
            cur += "<<"
            i += 2
            continue
        if ch in "[{<":
            depth += 1
        elif ch in "]}>":
            depth = max(0, depth - 1)
        if ch == "," and depth == 0:
            parts.append(cur)
            cur = ""
        else:
            cur += ch
        i += 1
    if cur.strip():
        parts.append(cur)
    return parts


def _is_imm_name(name: str) -> bool:
    return bool(re.match(r"^(simm|uimm|imm)", name, re.I))


def describe_operands(item: dict, fields: list[dict], base: int,
                      field_index: dict[str, int]) -> list[dict]:
    """Return one descriptor per printed operand, in catalog order."""
    asm = item["asm"]
    fnames = [f["name"] for f in fields]
    fby_lower = {n.lower(): n for n in fnames}
    descs: list[dict] = []
    consumed: set[str] = set()

    # Fused calls print the call target, the in-instruction return target
    # and the implicit `->ra` link destination.  The return target's base
    # is the instruction end minus two bytes (P+2 for 32-bit, P+4 for
    # 48-bit), which the disassembler derives from the instruction length.
    if "<rt_label>" in asm:
        if "<br_label>" in asm:
            br = next(n for n in fnames if n.startswith("simm"))
            base_f = fields[fnames.index(br)]
            descs.append({"kind": "T", "field": base + fnames.index(br),
                          "field2": 0, "signed": 1,
                          "width": base_f["pieces"][0]["width"], "scale": 1})
        rt = fields[fnames.index("uimm5")]
        descs.append({"kind": "Q", "field": base + fnames.index("uimm5"),
                      "field2": 0, "signed": 0,
                      "width": rt["pieces"][0]["width"], "scale": 1})
        descs.append({"kind": "a", "field": 0, "field2": 0, "signed": 0,
                      "width": 0, "scale": 0})
        return descs

    def idx(name: str) -> int:
        return base + fnames.index(name)

    def pick(tokens, predicate):
        for t in tokens:
            if t in fnames and predicate(t):
                return t
            if t.lower() in fby_lower:
                real = fby_lower[t.lower()]
                if predicate(real):
                    return real
        return None

    def width_of(name: str) -> int:
        f = fields[fnames.index(name)]
        return f["pieces"][0]["width"] if f["pieces"] else 0

    def signed_of(name: str) -> int:
        f = fields[fnames.index(name)]
        return 1 if f["signed"] else 0

    chunks = _split_operands(asm)
    for ci, chunk in enumerate(chunks):
        raw = chunk.strip()
        if not raw or raw.startswith("<"):
            continue
        clean = _strip_modifiers(raw)
        is_mem = "[" in raw
        is_dest = "->" in raw
        tokens = re.findall(r"[A-Za-z_][A-Za-z0-9_]*", clean)

        # List operands: `[r1, r2, r3]` or `[A=..., B=..., C=...]`.
        if is_mem and "=" in raw:
            inside = raw[raw.index("[") + 1: raw.rindex("]")]
            names = [t for t in re.findall(r"[A-Za-z_][A-Za-z0-9_]*", inside)
                     if t in fnames and t not in consumed]
            if names:
                for n in names:
                    consumed.add(n)
                    descs.append({"kind": "R", "field": idx(n), "field2": 0,
                                  "signed": 0, "width": width_of(n),
                                  "scale": 0})
                continue

        # Memory operands: `[base, disp]`, `[base, index<<shift]`, `[<sym>]`.
        if is_mem:
            inside = raw[raw.index("[") + 1: raw.rindex("]")]
            inner_tokens = re.findall(r"[A-Za-z_][A-Za-z0-9_]*", inside)
            reg = pick(inner_tokens, lambda n: n in _REG_FIELDS)
            if reg is None:
                reg = next((n for n in fnames if n in _REG_FIELDS
                            and n not in consumed), None)
            disp = pick(inner_tokens, _is_imm_name)
            if disp is None:
                disp = next((n for n in fnames if _is_imm_name(n)
                             and n not in consumed), None)
            if reg is None and disp is None:
                continue
            if reg:
                consumed.add(reg)
            if disp:
                consumed.add(disp)
            # `[symbol]` (no base register) is a PC-relative access.
            # `[base, index<<shamt]`: a second register plus a shift.
            if (disp is None and reg is not None
                    and ("<<" in raw
                         or len(re.findall(r"[A-Za-z_][A-Za-z0-9_]*", inside)) >= 2)):
                ireg = pick(inner_tokens, lambda n: n in _REG_FIELDS
                            and n != reg and n not in consumed)
                shf = next((n for n in fnames if n == "shamt"
                            and n not in consumed), None)
                if ireg is not None:
                    consumed.add(reg)
                    consumed.add(ireg)
                    if shf:
                        consumed.add(shf)
                    cshift = 0
                    if shf is None:
                        m = re.search(r"<<\s*(\d+)", raw)
                        if m is not None:
                            cshift = int(m.group(1))
                    descs.append({
                        "kind": "X",
                        "field": idx(reg),
                        "field2": idx(ireg),
                        "field3": idx(shf) if shf else 0,
                        "signed": 0, "width": width_of(ireg),
                        "scale": cshift,
                    })
                    if is_dest:
                        dst = next((n for n in fnames if n in _DST_FIELDS
                                    and n not in consumed), None)
                        if dst:
                            consumed.add(dst)
                            descs.append({"kind": "D", "field": idx(dst),
                                          "field2": 0, "signed": 0,
                                          "width": width_of(dst), "scale": 0})
                    continue

            if disp is None and reg is not None and len(inner_tokens) <= 1:
                consumed.add(reg)
                descs.append({
                    "kind": "b",
                    "field": idx(reg),
                    "field2": 0, "signed": 0, "width": width_of(reg),
                    "scale": 0,
                })
                if is_dest:
                    dst = next((n for n in fnames if n in _DST_FIELDS
                                and n not in consumed), None)
                    if dst:
                        consumed.add(dst)
                        descs.append({"kind": "D", "field": idx(dst),
                                      "field2": 0, "signed": 0,
                                      "width": width_of(dst), "scale": 0})
                continue

            if reg is None:
                descs.append({
                    "kind": "Y",
                    "field": idx(disp) if disp else 0,
                    "field2": 0,
                    "signed": signed_of(disp) if disp else 1,
                    "width": width_of(disp) if disp else 0,
                    "scale": 0,
                })
                if is_dest:
                    dst = next((n for n in fnames if n in _DST_FIELDS
                                and n not in consumed), None)
                    if dst:
                        consumed.add(dst)
                        descs.append({"kind": "D", "field": idx(dst),
                                      "field2": 0, "signed": 0,
                                      "width": width_of(dst), "scale": 0})
                continue

            descs.append({
                "kind": "M" if is_dest else "M",
                "field": idx(reg) if reg else 0,
                "field2": idx(disp) if disp else 0,
                "signed": signed_of(disp) if disp else 0,
                "width": width_of(disp) if disp else 0,
                # IMM_SCALE supplies the access-width scaling for the
                # immediate-form loads/stores, whose mnemonics are the
                # only place that width appears.
                "scale": IMM_SCALE.get(item["mnemonic"], 0),
            })
            if is_dest:
                dst = next((n for n in fnames if n in _DST_FIELDS
                            and n not in consumed), None)
                if dst:
                    consumed.add(dst)
                    descs.append({"kind": "D", "field": idx(dst),
                                  "field2": 0, "signed": 0,
                                  "width": width_of(dst), "scale": 0})
                elif ci + 1 < len(chunks) and "->" in chunks[ci + 1]:
                    tail = chunks[ci + 1].split("->", 1)[1].strip().rstrip("}").strip()
                    if tail in ("t", "u"):
                        descs.append({"kind": "q",
                                      "field": 31 if tail == "t" else 30,
                                      "field2": 0, "signed": 0,
                                      "width": 5, "scale": 0})
                        chunks[ci + 1] = ""
            else:
                # Loads spell the destination in the next chunk (`->t`).
                if ci + 1 < len(chunks) and "->" in chunks[ci + 1]:
                    tail = chunks[ci + 1].split("->", 1)[1].strip().rstrip("}").strip()
                    if tail in ("t", "u"):
                        descs.append({"kind": "q",
                                      "field": 31 if tail == "t" else 30,
                                      "field2": 0, "signed": 0,
                                      "width": 5, "scale": 0})
                        chunks[ci + 1] = ""
                    else:
                        dst = next((n for n in fnames if n in _DST_FIELDS
                                    and n not in consumed), None)
                        if dst:
                            consumed.add(dst)
                            descs.append({"kind": "D", "field": idx(dst),
                                          "field2": 0, "signed": 0,
                                          "width": width_of(dst), "scale": 0})
                            chunks[ci + 1] = ""
            continue

        # Some forms spell their immediates `M`/`N` by hand, and not every
        # declared name exists in the encoding (CLZ/CTZ take only one).
        mnemonics = item["mnemonic"]
        hand = HAND_IMM_NAMES.get(mnemonics)
        if hand is not None and clean.strip().upper() in ("M", "N"):
            field = hand.get(clean.strip().upper())
            if field is None:
                continue
            if field in fnames and field not in consumed:
                consumed.add(field)
                descs.append({"kind": "I", "field": idx(field),
                              "field2": 0, "signed": signed_of(field),
                              "width": width_of(field), "scale": 0})
            continue

        field = None
        for tok in tokens:
            if tok in fnames:
                field = tok
                break
            if tok.lower() in fby_lower:
                field = fby_lower[tok.lower()]
                break

        if field is None and not is_dest:
            imm_left = [n for n in fnames if _is_imm_name(n)
                        and n not in consumed]
            if not imm_left and clean.strip().upper() in ("M", "N"):
                # These forms name their immediates by hand: the first is
                # imml, the second imms (REV uses immr).  Assign one per
                # chunk so each operand lands in its encoded field.
                rest = [n for n in fnames
                        if n in ("imml", "imms", "immr")
                        and n not in consumed]
                imm_left = rest[:1]
            if not imm_left and clean.strip().upper() in ("M", "N"):
                # These forms number their immediates by hand: the first
                # immediate is imml, the second imms (or immr).
                rest = [n for n in fnames
                        if n in ("imml", "imms", "immr")
                        and n not in consumed]
                imm_left = rest[:1]
            if not imm_left and clean.strip().upper() in ("M", "N"):
                pass
            if len(imm_left) == 1:
                field = imm_left[0]

        if field is None:
            if is_dest:
                cands = [n for n in fnames if n in _DST_FIELDS
                         and n not in consumed]
            elif re.match(r"^[a-z_]+$", clean.strip()):
                cands = [n for n in fnames if n not in consumed
                         and n not in _REG_FIELDS and n not in _DST_FIELDS]
                # prefer a field whose lowercased name matches the text
                exact = [n for n in cands if n.lower() == clean.strip().lower()]
                cands = exact or cands
            else:
                cands = [n for n in fnames if n not in consumed]
            field = cands[0] if len(cands) == 1 else None

        if field is None:
            rest = [n for n in fnames if n not in consumed]
            if len(rest) == 1:
                field = rest[0]
            else:
                continue

        if field is None and is_dest:
            tail = clean.replace("->", "").strip().rstrip("}").strip()
            if tail in ("t", "u"):
                descs.append({"kind": "q", "field": 31 if tail == "t" else 30,
                              "field2": 0, "signed": 0, "width": 5,
                              "scale": 0})
                continue

        consumed.add(field)
        if field in _REG_FIELDS:
            kind = "R"
        elif field in _DST_FIELDS:
            kind = "D"
        elif _is_imm_name(field):
            kind = "I"
            # Branch/call targets are PC-relative and halfword-scaled.
            if (item["mnemonic"].upper().endswith("BSTART")
                    or item["mnemonic"].upper().endswith("BSTART.STD")):
                kind = "T"
            if kind == "T":
                descs.append({"kind": "T", "field": idx(field), "field2": 0,
                              "signed": signed_of(field),
                              "width": width_of(field),
                              "scale": 1})
                continue
        else:
            # Single-bit ordering selectors (aq/rl/far) are printed as a
            # mnemonic suffix, not as an operand.
            if width_of(field) == 1:
                continue
            kind = "S"

        scale = 0
        if field == "uimm" and item["mnemonic"] in ("FENTRY", "FRET.STK",
                                                    "FRET.RA"):
            scale = 3

        descs.append({"kind": kind, "field": idx(field),
                      "field2": (idx("shamt")
                                 if field == "SrcR" and "shamt" in fnames
                                 and "shamt" not in consumed else 0),
                      "signed": signed_of(field), "width": width_of(field),
                      "scale": scale})

    if item["mnemonic"] == "C.BSTART.STD":
        return []
    # FALL headers print no operands (`fixup_label` is a relocation slot,
    # not an architectural operand).
    if any(c.strip().startswith("FALL") for c in _split_operands(item["asm"])):
        return []

    # FENTRY/FRET print as `[lo ~ hi], sp!, size`.
    if item["mnemonic"] in ("FENTRY", "FRET.STK", "FRET.RA"):
        begin = "SrcBegin" if "SrcBegin" in fnames else (
            "DstBegin" if "DstBegin" in fnames else None)
        end = "SrcEnd" if "SrcEnd" in fnames else (
            "DstEnd" if "DstEnd" in fnames else None)
        size = "uimm" if "uimm" in fnames else None
        if end and size:
            return [{"kind": "F", "field": idx(size),
                     "field2": idx(begin) if begin else idx(end),
                     "field3": idx(end),
                     "signed": 0, "width": width_of(size), "scale": 3}]

    return descs


def emit_header(out: Path) -> None:
    out.write_text(
        """/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Copyright (C) 2026 taosicheng.  */
/* Generated by gen_linx_binutils.py.  Do not edit.  */
#ifndef LINX_OPCODE_H
#define LINX_OPCODE_H

#include <stdint.h>

#define LINX_MAX_INSN_BYTES 8
#define LINX_MAX_ASM_OPERANDS 4

struct linx_field_piece
{
  unsigned char lsb;
  unsigned char width;
};

struct linx_field
{
  const char *name;
  unsigned char npieces;
  struct linx_field_piece pieces[2];
  signed char is_signed;
};

struct linx_opcode
{
  const char *mnemonic;
  const char *keyword;		/* DIRECT/COND/FALL/RET/IND/CALL, or "" */
  const char *asm_template;
  unsigned short length_bits;
  unsigned int group;
  uint64_t mask;
  uint64_t match;
  unsigned char nfields;
  unsigned int field_base;
  unsigned char ndisp;
  unsigned int disp_base;
};

/* One printed operand of a disassembly form.  FIELD indexes linx_fields.  */
struct linx_disp_op
{
  char kind;			/* R source reg, D dest reg, I/U imm, M memory,
				   T control-flow target, S raw selector,
				   F FENTRY/FRET range.  */
  unsigned short field;		/* primary field (base reg or value) */
  unsigned short field2;	/* secondary field (memory displacement) */
  unsigned short field3;	/* third field (upper end of a range) */
  unsigned char is_signed;
  unsigned char width;
  unsigned char scale;		/* left shift applied before printing */
};

struct linx_asm_form
{
  const char *mnemonic;
  const char *keyword;
  unsigned short length_bits;
  uint64_t mask;
  uint64_t match;
  const char *operands[LINX_MAX_ASM_OPERANDS];
  unsigned char noperands;
  unsigned int opcode;
};

extern const struct linx_opcode linx_opcodes[];
extern const struct linx_field linx_fields[];
extern const unsigned int linx_num_opcodes;
extern const struct linx_disp_op linx_disp_ops[];
extern const struct linx_asm_form linx_asm_forms[];
extern const unsigned int linx_num_asm_forms;

#endif /* LINX_OPCODE_H */
""",
        encoding="utf-8",
    )


def emit_note_header(out: Path, release: str, abi: str, projection: str) -> None:
    payload = (
        '{"encoding_abi":"%s","encoding_projection_sha256":"%s",'
        '"release":"%s"}' % (abi, projection, release)
    )
    escaped = payload.replace("\\", "\\\\").replace('"', '\\"')
    out.write_text(
        "/* SPDX-License-Identifier: GPL-3.0-or-later */\n"
        "/* Copyright (C) 2026 taosicheng.  */\n"
        "/* Generated by gen_linx_binutils.py.  Do not edit.  */\n"
        "#ifndef LINX_NOTE_H\n"
        "#define LINX_NOTE_H\n\n"
        "#define LINX_PTO_ISA_IDENTITY_JSON \\\n"
        f'  "{escaped}"\n\n'
        "#endif\n",
        encoding="utf-8",
    )


def emit_opc(data: dict, out: Path) -> dict[str, int]:
    insns = data["instructions"]
    groups = sorted({i.get("group", "?") for i in insns})
    gidx = {g: n for n, g in enumerate(groups)}

    field_rows: list[str] = []
    disp_rows: list[str] = []
    rows: list[str] = []
    uid_row: dict[str, int] = {}
    uid_first_row: dict[str, int] = {}

    def keyword_of(asm: str) -> str:
        for kw in ("DIRECT", "COND", "FALL", "RET", "IND", "CALL"):
            if re.search(r"(^|\s)" + kw + r"([,<\s]|$)", asm):
                return kw
        return ""

    for item in insns:
        mask, match, fields = part_info(item)
        base = len(field_rows)
        for f in fields:
            pieces = [(p["insn_lsb"], p["width"]) for p in f["pieces"]]
            while len(pieces) < 2:
                pieces.append((0, 0))
            sgn = -1 if f["signed"] is None else int(bool(f["signed"]))
            field_rows.append(
                '  {{"{name}", {np}, {{{{{p0}, {w0}}}, {{{p1}, {w1}}}}}, {sgn}}},'.format(
                    name=f["name"], np=len(f["pieces"]),
                    p0=pieces[0][0], w0=pieces[0][1],
                    p1=pieces[1][0], w1=pieces[1][1], sgn=sgn,
                )
            )
        field_index = {f["name"]: base + n for n, f in enumerate(fields)}
        descs = describe_operands(item, fields, base, field_index)
        dbase = len(disp_rows)
        for d in descs:
            disp_rows.append(
                "  {{'{k}', {f}, {f2}, {f3}, {s}, {w}, {sc}}},".format(
                    k=d["kind"], f=d["field"], f2=d["field2"],
                    f3=d.get("field3", 0),
                    s=d["signed"], w=d["width"], sc=d["scale"]))
        kw = keyword_of(item["asm"])
        prim_key = "%s:%s" % (item["mnemonic"], kw) if kw else ""
        if prim_key.upper() in ENCODING_OVERRIDES:
            mask, match, _l = ENCODING_OVERRIDES[prim_key.upper()]
        variants = [(kw, mask, match, len(descs))]
        if kw:
            # `C.BSTART.STD {FALL, IND, RET}` etc. share one catalog row;
            # expand to one opcode row per keyword using the explicit
            # encodings captured in ENCODING_OVERRIDES.
            for other in ("FALL", "IND", "RET", "DIRECT", "COND", "CALL"):
                k2 = "%s:%s" % (item["mnemonic"], other)
                if k2.upper() not in ENCODING_OVERRIDES:
                    continue
                m2, v2, _l2 = ENCODING_OVERRIDES[k2.upper()]
                variants.append((other, m2, v2, len(descs)))

        # `C.BSTART.STD {FALL, IND, RET}` lists several keywords in one
        # catalog form; the generic row would be a duplicate, so emit only
        # the per-keyword rows there.  A single keyword (e.g.
        # `C.BSTART DIRECT, label`) keeps its own row.
        kw_count = sum(
            1 for other in ("FALL", "IND", "RET", "DIRECT", "COND", "CALL")
            if re.search(r"(^|[\s{])" + other + r"([,<}\s]|$)", item["asm"]))
        for vkw, vmask, vmatch, nd in variants:
            if kw_count > 1 and vkw == kw:
                continue
            if item["uid"] not in uid_first_row:
                uid_first_row[item["uid"]] = len(rows)
            rows.append(
                '  {{"{mn}", "{kw}", 0, {len}, {grp}, 0x{mask:016x}U, 0x{match:016x}U, {nf}, {base}, {nd}, {db}}},'.format(
                    # The catalog writes the 48-bit fused call as
                    # `HL.BSTART CALL`; the assembly/disassembly spelling
                    # uses a dot like every other mnemonic.
                    mn=item["mnemonic"].lower().replace(" ", "."), kw=vkw.lower(),
                    len=item["length_bits"],
                    grp=gidx[item.get("group", "?")],
                    mask=vmask, match=vmatch, nf=len(fields), base=base,
                    nd=nd, db=dbase,
                )
            )

    text = [
        "/* SPDX-License-Identifier: GPL-3.0-or-later */",
        "/* Copyright (C) 2026 taosicheng.  */",
        "/* Generated by gen_linx_binutils.py.  Do not edit.  */",
        '#include "opcode/linx.h"',
        "",
        "const struct linx_field linx_fields[] = {",
        *field_rows,
        "};",
        "",
        "const struct linx_disp_op linx_disp_ops[] = {",
        *disp_rows,
        "};",
        "",
        "const struct linx_opcode linx_opcodes[] = {",
        *rows,
        "};",
        "",
        f"const unsigned int linx_num_opcodes = {len(rows)};",
        "",
    ]
    out.write_text("\n".join(text), encoding="utf-8")

    return dict(uid_first_row)


def emit_dis(out: Path) -> None:
    """生成表驱动反汇编器，打印助记符 + 操作数。"""
    out.write_text(
        """/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Copyright (C) 2026 taosicheng.  */
/* Generated by gen_linx_binutils.py.  Do not edit.  */
#include "sysdep.h"
#include "disassemble.h"
#include "opcode/linx.h"
#include "linx-dis.h"

static unsigned int
popcount64 (uint64_t v)
{
  unsigned int n = 0;
  while (v)
    {
      v &= v - 1;
      n++;
    }
  return n;
}

static const char *
linx_register_name (unsigned int num)
{
  static const char *const names[] = {
    "zero", "sp", "a0", "a1", "a2", "a3", "a4", "a5",
    "a6", "a7", "ra", "s0", "s1", "s2", "s3", "s4",
    "s5", "s6", "s7", "s8", "x0", "x1", "x2", "x3",
    "t#1", "t#2", "t#3", "t#4", "u#1", "u#2", "u#3", "u#4"
  };
  unsigned int n = sizeof (names) / sizeof (names[0]);

  return num < n ? names[num] : "?";
}

/* Assemble a (possibly split) field value, least-significant piece first.  */
static uint64_t
linx_field_value (uint64_t word, const struct linx_field *f,
		  unsigned int *nbits)
{
  uint64_t raw = 0;
  unsigned int shift = 0;
  unsigned int i;

  for (i = 0; i < f->npieces; i++)
    {
      unsigned int lsb = f->pieces[i].lsb;
      unsigned int width = f->pieces[i].width;
      uint64_t mask;

      if (width == 0)
	continue;
      mask = (width >= 64 ? ~(uint64_t) 0 : (((uint64_t) 1 << width) - 1));
      raw |= ((word >> lsb) & mask) << shift;
      shift += width;
    }
  if (nbits)
    *nbits = shift;
  return raw;
}

int
print_insn_linx (bfd_vma memaddr, struct disassemble_info *info)
{
  bfd_byte buffer[LINX_MAX_INSN_BYTES];
  unsigned int i, len;
  int status;
  unsigned int best = linx_num_opcodes;
  unsigned int best_len = 0;

  memset (buffer, 0, sizeof (buffer));

  /* Print up to a full long instruction per line (the default is 4
     octets, which splits 48/64-bit forms).  */
  info->bytes_per_line = LINX_MAX_INSN_BYTES;

  /* Longest form first, like LLVM's disassembler: encodings overlap across
     lengths (a 48-bit `hl.bstart.call` starts with bytes that also match a
     32-bit `bstart direct`), and the wider form is the intended reading.
     A read that runs past the end falls through to the shorter lengths, so
     a trailing partial instruction still decodes; among equally-sized
     matches the most specific mask wins.  */
  for (len = 8; len >= 2; len -= 2)
    {
      uint64_t word = 0;
      unsigned int best_bits = 0;

      status = info->read_memory_func (memaddr, buffer, len, info);
      if (status != 0)
	continue;

      for (i = 0; i < len; i++)
	word |= ((uint64_t) buffer[i]) << (8 * i);

      for (i = 0; i < linx_num_opcodes; i++)
	{
	  const struct linx_opcode *op = &linx_opcodes[i];
	  unsigned int bits;

	  if ((op->length_bits / 8) != len)
	    continue;
	  if ((word & op->mask) != op->match)
	    continue;
	  bits = popcount64 (op->mask);
	  if (best == linx_num_opcodes || bits > best_bits)
	    {
	      best = i;
	      best_len = len;
	      best_bits = bits;
	    }
	}
      if (best != linx_num_opcodes)
	break;
    }

  if (best == linx_num_opcodes)
    {
      if (info->read_memory_func (memaddr, buffer, 1, info) != 0)
	{
	  info->memory_error_func (1, memaddr, info);
	  return -1;
	}
      (*info->fprintf_func) (info->stream, ".byte 0x%02x", buffer[0]);
      return 1;
    }

  {
    const struct linx_opcode *op = &linx_opcodes[best];
    uint64_t word = 0;
    unsigned int k;

    for (i = 0; i < best_len; i++)
      word |= ((uint64_t) buffer[i]) << (8 * i);

    (*info->fprintf_func) (info->stream, "%s", op->mnemonic);
    /* Atomic ordering qualifiers are part of the mnemonic.  */
    if ((strncasecmp (op->mnemonic, "lr.", 3) == 0
	 || strncasecmp (op->mnemonic, "sc.", 3) == 0
	 || strncasecmp (op->mnemonic, "swap", 4) == 0
	 || strncasecmp (op->mnemonic, "cas", 3) == 0)
	&& (word & ((uint64_t) 7 << 25)) != 0)
      {
	const char *suf = NULL;
	unsigned int aq = (word >> 26) & 1;
	unsigned int rl = (word >> 25) & 1;
	unsigned int fr = (word >> 27) & 1;

	if (aq && rl && fr)
	  suf = ".aqrlf";
	else if (aq && rl)
	  suf = ".aqrl";
	else if (aq && fr)
	  suf = ".aqf";
	else if (rl && fr)
	  suf = ".rlf";
	else if (aq)
	  suf = ".aq";
	else if (rl)
	  suf = ".rl";
	else
	  suf = ".f";
	(*info->fprintf_func) (info->stream, "%s", suf);
      }
    if (op->keyword && op->keyword[0]
	&& strcmp (op->keyword, "fall") != 0)
      (*info->fprintf_func) (info->stream, " %s", op->keyword);

    for (k = 0; k < op->ndisp; k++)
      {
	const struct linx_disp_op *d = &linx_disp_ops[op->disp_base + k];
	const struct linx_field *f = &linx_fields[d->field];
	unsigned int nbits = 0;
	uint64_t raw = linx_field_value (word, f, &nbits);
	int64_t value = (int64_t) raw;

	if (d->is_signed && nbits > 0 && nbits < 64
	    && (raw & ((uint64_t) 1 << (nbits - 1))))
	  value = (int64_t) (raw | (~(uint64_t) 0 << nbits));
	if (d->scale)
	  value <<= d->scale;

	(*info->fprintf_func) (info->stream, "%s", k == 0 ? "\t" : ", ");

	switch (d->kind)
	  {
	  case 'R':
	    {
	      (*info->fprintf_func) (info->stream, "%s",
				     linx_register_name ((unsigned) raw));
	      /* Scalar ALU forms carry an element shift on SrcR.  */
	      if (d->field2 && linx_fields[d->field2].name[0] == 's'
		  && strcmp (linx_fields[d->field2].name, "shamt") == 0)
		{
		  uint64_t sh = linx_field_value (word,
						  &linx_fields[d->field2], NULL);

		  if (sh)
		    (*info->fprintf_func) (info->stream, "<<%llu",
					   (unsigned long long) sh);
		}
	      break;
	    }
	  case 'D':
	    /* Destination encodings 30/31 are queue pushes (`->u`/`->t`).  */
	    if (raw == 31)
	      (*info->fprintf_func) (info->stream, "->t");
	    else if (raw == 30)
	      (*info->fprintf_func) (info->stream, "->u");
	    else
	      (*info->fprintf_func) (info->stream, "->%s",
				     linx_register_name ((unsigned) raw));
	    break;
	  case 'T':
	    /* Halfword-scaled delta from the header's own address.  */
	    (*info->fprintf_func) (info->stream, "0x%llx",
				   (unsigned long long) (memaddr + value));
	    break;
	  case 'Q':
	    /* Fused-call return target: the uimm5 field is relative to the
	       instruction end minus two bytes (P+2 for 32-bit, P+4 for
	       48-bit), matching LLVM's `HL.BSTART.CALL` printing.  */
	    (*info->fprintf_func) (info->stream, "0x%llx",
				   (unsigned long long) (memaddr + best_len - 2
							 + value));
	    break;
	  case 'a':
	    /* The implicit link destination of a fused call.  */
	    (*info->fprintf_func) (info->stream, "->ra");
	    break;
	  case 'F':
	    {
	      uint64_t lo = linx_field_value (word, &linx_fields[d->field2], NULL);
	      uint64_t hi = linx_field_value (word, &linx_fields[d->field3], NULL);
	      (*info->fprintf_func) (info->stream, "[%s ~ %s], sp!, %llu",
				     linx_register_name ((unsigned) lo),
				     linx_register_name ((unsigned) hi),
				     (unsigned long long) value);
	      break;
	    }
	  case 'q':
	    (*info->fprintf_func) (info->stream, "%s",
				   d->field == 31 ? "->t" : "->u");
	    break;
	  case 'X':
	    {
	      uint64_t idx = linx_field_value (word, &linx_fields[d->field2],
					       NULL);
	      uint64_t shf = d->field3
		? linx_field_value (word, &linx_fields[d->field3], NULL) : 0;

	      if (shf)
		(*info->fprintf_func) (info->stream, "[%s, %s<<%llu]",
				       linx_register_name ((unsigned) raw),
				       linx_register_name ((unsigned) idx),
				       (unsigned long long) shf);
	      else if (d->scale)
		(*info->fprintf_func) (info->stream, "[%s, %s<<%u]",
				       linx_register_name ((unsigned) raw),
				       linx_register_name ((unsigned) idx),
				       d->scale);
	      else
		(*info->fprintf_func) (info->stream, "[%s, %s]",
				       linx_register_name ((unsigned) raw),
				       linx_register_name ((unsigned) idx));
	      break;
	    }
	  case 'b':
	    /* Bare `[reg]` addressing (atomics).  */
	    (*info->fprintf_func) (info->stream, "[%s, 0]",
				   linx_register_name ((unsigned) raw));
	    break;
	  case 'Y':
	    /* PC-relative access: the field holds the byte delta.  */
	    (*info->fprintf_func) (info->stream, "[0x%llx]",
				   (unsigned long long) (memaddr + value));
	    break;
	  case 'M':
	    {
	      uint64_t base = linx_field_value (word, &linx_fields[d->field], NULL);
	      int64_t disp = value;
	      unsigned int dbit = 0;

	      if (d->field2)
		{
		  const struct linx_field *df = &linx_fields[d->field2];
		  uint64_t draw = linx_field_value (word, df, &dbit);

		  disp = (int64_t) draw;
		  if (df->is_signed && dbit > 0 && dbit < 64
		      && (draw & ((uint64_t) 1 << (dbit - 1))))
		    disp = (int64_t) (draw | (~(uint64_t) 0 << dbit));
		  if (d->scale)
		    disp <<= d->scale;
		}
	      if (!d->field)
		{
		  (*info->fprintf_func) (info->stream, "0x%llx",
					 (unsigned long long) disp);
		  break;
		}
	      (*info->fprintf_func) (info->stream, "[%s, %lld]",
				     linx_register_name ((unsigned) base),
				     (long long) disp);
	      break;
	    }
	  default:
	    /* Immediates read best in decimal; targets stay hex.  */
	    if (value < 0)
	      (*info->fprintf_func) (info->stream, "-%lld",
				     (long long) -value);
	    else
	      (*info->fprintf_func) (info->stream, "%lld",
				     (long long) value);
	    break;
	  }
      }
  }

  return best_len;
}
""",
        encoding="utf-8",
    )
    (out.parent / "linx-dis.h").write_text(
        """/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Copyright (C) 2026 taosicheng.  */
#ifndef LINX_DIS_H
#define LINX_DIS_H
int print_insn_linx (bfd_vma, struct disassemble_info *);
#endif
""",
        encoding="utf-8",
    )


def emit_asm(out: Path, data: dict, uid_row: dict[str, int]) -> None:
    """生成 gas 使用的子集表。键可以是 `mnemonic:KEYWORD`。"""
    by_mn: dict[str, list[dict]] = {}
    for item in data["instructions"]:
        by_mn.setdefault(item["mnemonic"], []).append(item)
    by_asm: dict[str, list[dict]] = {}
    for item in data["instructions"]:
        by_asm.setdefault(item["asm"], []).append(item)

    uid_fallback = {item["mnemonic"].lower(): n
                    for n, item in enumerate(data["instructions"])}

    def pick(key: str):
        mn, _, kw = key.partition(":")
        # The catalog spells the 48-bit fused call with a space.
        cat_mn = CATALOG_ALIAS.get(mn, mn)
        if not kw:
            cands = by_mn.get(cat_mn, [])
            return (min(cands, key=lambda i: i["length_bits"]) if cands else None)
        for item in by_mn.get(cat_mn, []):
            asm = item["asm"]
            if re.search(r"(^|\s)" + re.escape(kw) + r"([,<\s]|$)", asm):
                return item
        for asm, items in by_asm.items():
            if kw in asm and mn.replace(".STD", "") in asm:
                return min(items, key=lambda i: i["length_bits"])
        return None

    rows: list[str] = []
    missing: list[str] = []
    for key, tmpl in sorted(ASM_TEMPLATES.items()):
        mn, _, kw = key.partition(":")
        item = pick(key)
        if item is None:
            missing.append(key)
            continue
        mask, match, fields = part_info(item)
        if key.upper() in ENCODING_OVERRIDES:
            mask, match, _ = ENCODING_OVERRIDES[key.upper()]
        ops = [t for t in tmpl if not t.startswith("K:")]
        tmpl_c = ", ".join(f'"{t}"' for t in ops) or "0"
        rows.append(
            '  {{"{mn}", "{kw}", {len}, 0x{mask:016x}U, 0x{match:016x}U, {{ {tmpl}}}, {nf}, {idx}}},'.format(
                mn=mn.lower(), kw=kw.lower(), len=item["length_bits"],
                mask=mask, match=match, tmpl=tmpl_c, nf=len(ops),
                idx=uid_row.get(item["uid"], 0),
            )
        )
    if missing:
        print("WARN: unmapped asm forms: " + ", ".join(missing), file=sys.stderr)

    out.write_text(
        "/* SPDX-License-Identifier: GPL-3.0-or-later */\n"
        "/* Copyright (C) 2026 taosicheng.  */\n"
        "/* Generated by gen_linx_binutils.py.  Do not edit.  */\n"
        '#include "opcode/linx.h"\n\n'
        "const struct linx_asm_form linx_asm_forms[] = {\n"
        + "\n".join(rows)
        + "\n};\n\n"
        + f"const unsigned int linx_num_asm_forms = {len(rows)};\n",
        encoding="utf-8",
    )


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--isa", default=str(DEFAULT_ISA))
    ap.add_argument("--binutils", required=True, help="binutils source root")
    args = ap.parse_args()

    isa = Path(args.isa)
    root = Path(args.binutils)
    if not isa.exists():
        print(f"ERROR: ISA JSON missing: {isa}", file=sys.stderr)
        return 2
    for sub in ("include/opcode", "opcodes"):
        (root / sub).mkdir(parents=True, exist_ok=True)

    data = load_isa(isa)
    emit_header(root / "include/opcode/linx.h")
    emit_note_header(
        root / "gas/config/linx-note.h",
        release=data.get("version", "0.58.6"),
        abi="pto-isa-%s-mode-function-v1" % data.get("version", "0.58.6"),
        projection="a757f2e50ec8050d2131b6b9ad38657511df80cf3f9424d5f009ea6e0cc35839",
    )
    uid_row = emit_opc(data, root / "opcodes/linx-opc.c")
    emit_dis(out=root / "opcodes/linx-dis.c")
    emit_asm(root / "opcodes/linx-asm.c", data, uid_row)

    print(f"wrote include/opcode/linx.h")
    print(f"wrote gas/config/linx-note.h")
    print(f"wrote opcodes/linx-opc.c ({len(data['instructions'])} forms)")
    print(f"wrote opcodes/linx-dis.c")
    print(f"wrote opcodes/linx-asm.c ({len(ASM_TEMPLATES)} asm forms)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
