# LinxISA GNU 工具链与 LFS 13.1-systemd — 技术架构介绍（V0.7.0）

> - **工程版本**：[`V0.7.0`](../VERSION)
> - **开源许可证**：[`BSD-3-Clause`](../LICENSE)（上游补丁与外部组件归属声明见 [`../NOTICE`](../NOTICE) 与 [`../LICENSES/`](../LICENSES/)）
> - **文档索引**：[`../README.md`](../README.md)（快速开始）、[`status.md`](status.md)（完成状态与路线图）、[`building.md`](building.md)（构建与运行指南）、[`workspace-layout.md`](workspace-layout.md)（目录治理规范）、[`bootstrap-dependencies.md`](bootstrap-dependencies.md)（上游源码引导与双模式依赖说明）、[`psabi/linx64-elf-abi.md`](psabi/linx64-elf-abi.md)（ELF psABI 规范）

---

## 1. 工程概述

本工程基于 `vendor/lfs13.1sd/` 中的 GNU 与 Linux From Scratch（LFS 13.1-systemd）官方原版源码包，以纯补丁叠加方式为 LinxISA（`linx64`）64 位块结构指令集构建完整 GNU 工具链（**Binutils 2.47 + GCC 16.2.0 + glibc 2.44**），并在此基础上完成 LFS 13.1-systemd 全 30 个阶段的交叉构建、自举与系统启动闭环。

全部架构移植改动均收敛于 `patches/` 下的标准 unified diff 补丁集，不篡改上游原版源码包，保证架构改动边界清晰、许可证合规且完全可复现。

### 1.1 V0.7.0 模块能力矩阵

| 子系统 | 目标规格 | V0.7.0 状态与验证标准 |
|---|---|---|
| 汇编器与链接器 | GNU Binutils 2.47 `linx64` 全链路（`as/ld/readelf/objdump/nm/ar/strip`） | **已闭环**，`make binutils-test` **25/25** |
| C 编译器与运行库 | GCC 16.2.0 `cc1` + `libgcc`（IEEE 软浮点与原子辅助） | **已闭环**，`make gcc-test` **29/29**（含 GCC↔Clang 双向混链） |
| C++ 编译器与标准库 | `cc1plus`/`g++` + `libstdc++`（静态/共享）+ DWARF 异常展开 | **已闭环**，`make cxx-eh-test` **3/3** + 客户机原生 C++17 STL/异常通过 |
| C 标准库与动态加载器 | glibc 2.44 静态库、共享库 `libc.so.6` 与 `/lib/ld-linux-linx64.so.1` | **已闭环**，`make dynamic-test` **3/3**，`make pto-note-test` **22/22** |
| 用户态 chroot 动态环境 | `binfmt_misc` + 静态 `qemu-linx64` + chroot 动态执行与 `ldd` | **已闭环**，`make chroot-test` **4/4** |
| LFS 第 5/6/7/8 章 | 交叉工具链、pass2 自举、15 个核心 GNU 工具、systemd 261.2、登录与网络工具 | **已闭环（28/28 阶段）** |
| LFS 第 10 章内核与镜像 | `CONFIG_LINX_INTC=n` 正常初始化内核 + 4G ext4 可启动镜像（含原生 `gcc`/`g++`） | **已闭环（30/30 阶段）**，`make systemd-boot-test` **10/10** |

### 1.2 核心工程设计支点

1. **ISA 机器可读目录驱动代码生成**：基于 `vendor/isa/linxisa-v0.58.json`（源自纯文本 `config/isa/linxisa-v0.58.json`）中 773 条指令规范形式，`tools/gen_linx_binutils.py` 自动生成 `opcodes` 反汇编掩码表与 `gas` 汇编编码规则，避免手工抄录位域错误。
2. **双工具链交叉差分验证**：以 LinxISA LLVM/Clang/LLD 23 作为指令编码与调用约定参照基准，对汇编字节流、反汇编文本、重定位语义与跨编译器目标文件混链进行自动化比对。
3. **非侵入式基本块重组（Blockification）**：针对 LinxISA 显式块头（`BSTART.*`）与块尾提交的硬件契约，GCC 后端通过 `linx-blockify.cc`（`TARGET_MACHINE_DEPENDENT_REORG`）在最终 RTL 阶段统一完成入口头注入、条件块组织、每 16 条指令防 TB 分裂回退头插入以及块尾 `c.bstop` 封口。
4. **纯软浮点收敛实现**：平台不设硬件浮点寄存器（`CONFIG_FPU=n`），`float`/`double` 通过通用寄存器传递并接入 `libgcc` soft-fp（`sfp-machine.h` + `t-softfp-sfdf`）。

---

## 2. LinxISA 平台 ABI 与动态链接契约

### 2.1 核心 ABI 参数（详见 [`psabi/linx64-elf-abi.md`](psabi/linx64-elf-abi.md)）

| 项目 | 规范定义 |
|---|---|
| 目标三元组 | `linx64-unknown-linux-gnu` |
| ELF 对象标识 | ELF64 Little-Endian，`e_machine = EM_LINXISA = 233 (0xE9)` |
| 通用寄存器组 | 24 个 64 位 GPR：`zero, sp, a0–a7, ra, s0–s8, x0–x3` |
| 标量传参与返回 | 参数使用 `a0–a7`，返回值使用 `a0/a1`，栈指针 `sp` 按 16 字节对齐；32 位整型在寄存器内符号扩展 |
| 聚合类型（struct/union） | 统一采用调用方复制的隐式指针传参（byval）与隐藏首参返回（sret） |
| 可变参数函数（varargs） | 全部参数（含具名固定参数）按自然对齐入栈（32 位 4B 槽、64 位 8B 槽），`va_list = void *` |
| 系统调用契约 | `a7` 存放系统调用号，`a0–a5` 传递参数，`BSTART.SYS` 块内执行 `acrc 1` 后紧跟 `c.bstop` |
| 动态链接器路径 | `/lib/ld-linux-linx64.so.1` |
| ISA 身份标识节 | `.note.pto.isa`（PTO `0.58.6`，规范化单条记录固定 184 字节） |

### 2.2 动态链接与 PTO Note 契约

- **24 字节 GPR PLT 表项**：由于 `CALL` 进入 `IND` 块时硬件语义会清空隐式 `T/U` 队列，GNU ld 生成 24 字节 `x0` 通用寄存器路径 PLT 表项（`BSTART.STD IND` → `addtpc/addi` → `ldi [x0,0]` → `setc.tgt x0` → `BSTOP`），采用启动期即时绑定（非惰性），`.rela.plt` 与 `.rela.dyn` 严格分离。
- **PTO ISA Note 去重与折叠**：`gas` 为每个汇编单元自动注入 184B `.note.pto.isa`；GNU ld 在最终链接时按定长合并去重；对 `ld -r` 部分链接聚合产生的多条记录（如 `libc.so.6`），由 `scripts/normalize-pto-note.py` 无损折叠为单条 184B 规范记录，满足内核 `binfmt_elf` 与 `ld.so` 双重身份校验。

---

## 3. 构建数据流与补丁分层

### 3.1 构建流水线拓扑

```text
vendor/lfs13.1sd/ (LFS 13.1 官方源码包池)        vendor/{llvm,qemu,kernel,musl,isa} (只读引导依赖)
         │                                                │
         │ 解包 + patches/*                               │ LLVM 23 (差分基准), QEMU,
         ▼                                                ▼ 内核 UAPI 头与基线, ISA JSON
┌──────────────────────────────────────────────────────────────────────────┐
│ LinxISA-gnu-toolchain 工程根目录（版本 V0.7.0，100% 纯文本纳入 Git 管理）│
│   bootstrap.sh + scripts/bootstrap/*.sh  (双模式上游源码引导与依赖准备)  │
│   scripts/lfs/run-lfs.sh + stages/*.sh   (LFS 第 5/6/7/8/10 章 30 阶段)   │
│   scripts/relocate-workspace.sh          (构建目录移动后的动态路径同步)   │
│   tests/*.sh + tests/myrelf.c            (工具链、系统启动与 ELF 验证)    │
└──────────────────────────────────────────────────────────────────────────┘
         │
         ▼ (运行时按需生成，均由 .gitignore 忽略)
build/lfs/tools        x86_64 → linx64 交叉工具链
build/lfs/{usr,lib}    glibc 2.44 sysroot + 目标机原生 gcc/g++ + systemd 系统
images/lfs-linx.img    4G ext4 可启动根文件系统镜像
```

### 3.2 补丁集概览

| 补丁路径 | 上游基线 | 规模 | 核心架构改动 |
|---|---|---:|---|
| `patches/binutils/0001-linx-port.patch` | binutils 2.47 | 38 文件 | BFD `elf64-linx`、`gas` 汇编与自动 note 注入、`ld` `elf64linx` 动态重定位与 PLT/GOT、`opcodes` 773 form 表 |
| `patches/gcc/0001..0002-*.patch` | GCC 16.2.0 | 20 文件 | `gcc/config/linx/` 后端、`linx-blockify.cc`、soft-fp、子字 CAS、TLS 降低、`libstdc++` 配置、`-shared` 自动补 `-lc` |
| `patches/glibc/0001..0003-*.patch` | glibc 2.44 | 63 文件 | `sysdeps/linx` 与 Linux 系统调用层移植、动态加载器重定位、`prctl` 5 参数固定元数、`SA_RESTORER` 信号恢复 |
| `patches/kernel/0000..0014-*.patch` | linux 6.18.8-linx | 15 文件 | PTO ISA 0.58.6 对齐、UART/earlycon/INTC 驱动解耦、禁用 MachineSink、`linx_lfs_defconfig`、32 位负错误码及 `execveat` `AT_FDCWD` 符号扩展 |
| `patches/qemu/0000..0005-*.patch` | QEMU 10.2.50 | 29 文件 | `linx64-linux-user` 移植与无异构 blob 离线构建、sigtramp `a7` 修正、跨页 look-ahead 非故障探测、IRQ 保留 ICALL 目标、任务块状态快照、零大小 TB 规避 |
| `patches/llvm/0001-*.patch` | LLVM 23 | 3 文件 | `ADDTPC` floor quotient 与 `R_LINX_GOT_HI20` LLD 重定位修正 |
| `patches/musl/0001-*.patch` | musl 1.2.5 | 5 文件 | musl 动态加载器与自检工具对齐 PTO ISA 0.58.6 |
| `patches/systemd/0001..0003-*.patch` | systemd 261.2 | 6 文件 | `linx64` 架构识别/GPT 分区宏定义、`DT_STRTAB` 动态字符串表偏置修正及 Meson `< 1.4` `-Dtests=false` 兼容 |
| `patches/libcap/0001-*.patch` | libcap 2.78 | 1 文件 | `psx_calls.c` 增加 `__LINX__`/`__linx__` 架构分支 |

---

## 4. 演进路线（后续增强项）

1. **块结构跳转表支持**：在 GCC 后端与 `linx-blockify.cc` 中实现只读偏移跳转表 + `IND` 块分发，解除 `-fno-jump-tables` 默认限制。
2. **多线程原生 TLS**：打通线程指针（TP）硬件寄存器、`PT_TLS` 程序头与 `R_LINX_TLS_*` 动态重定位，支持多线程并发 `thread_local`。
3. **静态 PIE 与扩展软件包**：启用 glibc `--enable-static-pie`（生成 `rcrt1.o`），并按 `manifest/lfs-packages.tsv` 扩展 Python/Perl 等运行环境与源码自动化拉取构建流程。
