# GNU Binutils 2.47 LinxISA 移植技术说明（V0.7.0）

- **上游基线**：GNU Binutils 2.47（`vendor/lfs13.1sd/binutils-2.47.tar.xz`）
- **移植补丁**：`patches/binutils/0001-linx-port.patch`（38 个文件）
- **回归套件**：`tests/test-binutils.sh`（`make binutils-test`，25 项全链路校验）

## 1. 组件支持矩阵

| 子组件 | 实现范围 |
|---|---|
| `config.sub` | 识别 `linx64-*` 目标三元组 |
| `bfd` | `linx_elf64_vec`、`bfd_linx_arch`、`EM_LINXISA=233`、20 种 `R_LINX_*` 重定位及动态链接后端 |
| `opcodes` | 由 `vendor/isa/linxisa-v0.58.json` 自动生成全量 773 条指令反汇编掩码与操作数格式表 |
| `gas` | 212 条指令形式汇编支持、伪指令展开、184B `.note.pto.isa` 自动注入、融合调用与原子修饰后缀 |
| `ld` | `elf64linx` 链接仿真、默认链接脚本、24B GPR PLT、GOT、PIE、RELRO 与 COPY 重定位 |
| `binutils` | `readelf`、`objdump`（最长掩码优先匹配，`bytes_per_line=8`）、`nm`、`ar`、`strip`、`objcopy` |

## 2. 指令编码与汇编语义要点

1. **ISA 目录自动生成**（`tools/gen_linx_binutils.py`）：773 条规范指令的 `mask`/`match` 与分段立即数字段直接由 `linxisa-v0.58.json` 派生；C 标量语料（538 字节）与原子语料（88 字节）汇编编码与 LLVM MC 逐字节一致，`objdump` 输出与 `llvm-objdump` 逐操作数一致。
2. **`.note.pto.isa` 自动注入与规范化**：
   - `gas` 在首个指令节前自动生成 184 字节规范记录（`namesz=4`、`descsz=165`、`type=1`、`PTO\0` + JSON 负载），禁止手写同名节；
   - BFD 对该节启用 `SEC_MERGE` 定长合并，最终链接（可执行文件或共享库）自动去重为单条记录；
   - 对 `ld -r` 可重定位合并产生的重复记录（如 `libc_pic.os`），构建镜像时由 `scripts/normalize-pto-note.py` 折叠为单条 184B 记录。
3. **访存偏移缩放与分段立即数**：`lbi/sbi`（×1）、`lhi/shi`（×2）、`lwi/swi/c.lwi`（×4）、`ldi/sdi/c.ldi`（×8）按访问字节宽度自动缩放立即数偏移；寄存器索引访存 `[base, index<<N]` 直接编码移位量 `N`。
4. **注释语法与数据伪指令**：`#` 仅作为行首注释符，行内注释统一使用 `//`（避开队列寄存器 `t#1`/`u#1`）；`.word` 对齐平台约定设为 4 字节（32 位），并完整支持 `.dword`/`.half`/`.byte`。
5. **融合调用指令**：支持 48 位 `HL.BSTART.CALL <sym>, <ret>, ->ra` 与 32 位 `BSTART.CALL`/`BSTART.ICALL`，目标偏移使用 `R_LINX_B25_PCREL`/`R_LINX_CBSTART12_PCREL`，同指令内嵌返回标签通过 `R_LINX_CSETRET5_PCREL` 原地重定位。
6. **核心常数指令硬件语义**：
   - `lui imm, ->rd`：`rd = sext20(imm) << 12`（汇编操作数为高 20 位）；
   - `hl.lui imm, ->rd`：`rd = imm32 << 32`（专用于 64 位常数高 32 位物化，低 32 位清零）；
   - `addi zero, uimm12, ->rd`：`uimm12` 为无符号零扩展，`subi` 为对应取负运算。

### 支持的汇编伪指令

| 伪指令 | 展开形式 |
|---|---|
| `nop` | `c.movr zero, ->zero` |
| `ret` | `C.BSTART.STD RET` |
| `mv rd, rs` | `c.movr rs, ->rd` |
| `li rd, imm` | `0..4095` → `addi zero`；`-1..-2048` → `subi zero`；12 位对齐常数 → `lui` |
| `la rd, sym` | `1: addtpc %tpcrel_hi(sym), ->rd` + `addi rd, %tpcrel_lo(1b), ->rd` |

## 3. 动态链接与重定位实现

### 3.1 `bfd/elf64-linx.c` 链接器接口

- 实现 `linx_elf_check_relocs`、`linx_elf_adjust_dynamic_symbol`、`linx_allocate_dynrelocs`、`linx_elf_late_size_sections`、`linx_elf_finish_dynamic_symbol`、`linx_elf_finish_dynamic_sections` 与 `linx_elf_relocate_section`。
- 动态解释器路径固定为 `/lib/ld-linux-linx64.so.1`，开启 `dtrel_excludes_plt=1`（分离 `.rela.plt` 与 `.rela.dyn`）及 `plt_readonly=1`。

### 3.2 24 字节 GPR PLT 表项

```asm
BSTART.STD IND
addtpc  %pcrel_hi(.got.plt slot), ->x0
addi    x0, %pcrel_lo(...), ->x0
ldi     [x0, 0], ->x0
setc.tgt x0
BSTOP
```

因 `CALL` 进入 `IND` 块时硬件会复位隐式 `T/U` 队列，PLT 表项统一使用临时通用寄存器 `x0` 加载 `.got.plt` 槽位并提交间接跳转目标，采用启动期非惰性绑定（`-z now` 语义）。

### 3.3 `HI20` / `LO12` 配对重定位与符号策略

- `addtpc` + `addi` 地址对分别生成 `R_LINX_PCREL_HI20` + `R_LINX_LO12`（GOT 引用为 `R_LINX_GOT_HI20` + `R_LINX_GOT_LO12`）；链接期计算 `LO12` 时取配对 `HI20` 指令所在 PC 作为基准地址。
- PIE 模式下对未导出动态索引的本地全局符号补发 `R_LINX_RELATIVE`；非 PIC 可执行文件引用共享库数据时生成 `R_LINX_COPY` 并抑制重复的 `R_LINX_64` 动态重定位。

## 4. 构建与验证命令

```bash
cd "$WORKSPACE"
make binutils
make binutils-test
```
