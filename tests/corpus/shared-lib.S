/* SPDX-License-Identifier: BSD-3-Clause */
.text
.globl libfn
.type libfn,@function
libfn:
FENTRY [ra ~ ra], sp!, 8
addi zero, 7, ->a0
FRET.STK [ra ~ ra], sp!, 8
