<!-- SPDX-License-Identifier: BSD-3-Clause -->
# LinxISA GNU 工具链与 LFS 13.1-systemd 阶段完成度评估书

- **文档定位**：工程阶段完成度量化评估与差距分析报告（对照总体规划书 [`linx-gnu-lfs-plan.md`](linx-gnu-lfs-plan.md)）
- **评估基线版本**：`V0.7.0`（见根目录 [`VERSION`](VERSION)、[`CHANGELOG.md`](CHANGELOG.md) 与 [`config/components.lock`](config/components.lock)）
- **策略基线版本**：`policy.version = V0.7.0`（100% 纯文本版本库治理 + 双模式源码/Release 引导 + 路径中性发布审计）
- **原创文档许可**：`BSD-3-Clause`（详见根目录 [`LICENSE`](LICENSE)、[`NOTICE`](NOTICE) 与 [`LICENSES/`](LICENSES/)）

> **独立开源研究与评估准则声明**
>
> 本项目是独立的开源工具链移植与操作系统构建研究工程，非 Huawei、LinxISA 官方组织、Free Software Foundation（FSF）或 Linux From Scratch（LFS）官方产品。本评估书严格以当前版本库内**可审计的补丁、幂等构建脚本、静态门禁及自动化回归测试**为唯一采信证据，客观界定已闭环能力、工程演进偏差与剩余待建项。

---

## 1. 总体完成度结论（Executive Summary）

截至 `V0.7.0` 基线，本仓库已完成 **100% 纯文本版本库治理**（零预置二进制入库，提供 `./bootstrap.sh --from-source|--from-release` 双模式依赖引导，`make bootstrap-verify` **17/17** 通过），且 **30/30 个 LFS 阶段均已通过独立端到端全量实测并标记 `done`**：第 5 章交叉引导（5 个）、第 6 章目标工具链与基础用户态（21 个）、`chapter07-chroot`、`chapter08-system`（`systemd 261.2` + `dbus 1.16.2` + `shadow 4.20.2` + `iproute2 7.1.0` + `inetutils 2.8`）、`chapter10-kernel` 与 `chapter10-image`（集成客户机原生 GCC 16.2.0 C/C++ 编译器的确定性 4G ext4 镜像 `images/lfs-linx.img`）。技术主干完整打通：纯文本机器可读 ISA 目录 → GNU Binutils 2.47 → GCC 16.2.0（C/C++ 与 DWARF 异常展开）→ glibc 2.44（静态/共享/PIE 与动态加载器 `ld.so`）→ LFS 第 5/6/7/8 章 → Linux 6.18.8-linx 内核 `CONFIG_LINX_INTC=n` 正常初始化毕业与 32 位负返回符号扩展修复 → QEMU 全系统引导至 `systemd` 多用户运行态（**零内核 Oops**、`D-Bus` 与 `systemd-logind` active、`is-system-running=running`、`root`/`linx` 串口交互式登录，`make systemd-boot-test` **10/10**）。全仓维护 **9 类组件、33 个标准补丁** 并完成 PTO note 184B 规范化、离线静态合规门禁与 GitHub Release 模块化路径中性归档分发；同时存在下文 §5 与 §5.1 诚实披露的已知技术边界与过渡期规避项。

### 1.1 规划里程碑（P0–P6）对标评估总表

对照 [`linx-gnu-lfs-plan.md`](linx-gnu-lfs-plan.md) §4.3 定义的七个里程碑，当前仓库完成度如下：

| 里程碑 | 规划阶段名称 | 当前状态 | 完成度评估摘要 | 核心仓内证据 |
|---|---|---|---|---|
| **P0** | 基线冻结与合规门禁 | **已完成** | 扁平化单根纯文本工作区、组件与上游 Commit 锁、39 条官方源码包 SHA-256 核验表、`--from-source`/`--from-release` 双模式引导、内置纯文本 773 条 ISA JSON、`.note.pto.isa` `0.58.6` 对齐与 184B 规范化工具、零异构固件 QEMU 构建及 GitHub Actions 离线 CI 门禁全部落地。 | [`bootstrap.sh`](bootstrap.sh)、[`config/components.lock`](config/components.lock)、[`scripts/check-policy.sh`](scripts/check-policy.sh)、[`tests/test-bootstrap-equivalence.sh`](tests/test-bootstrap-equivalence.sh) |
| **P1** | Binutils 2.47 移植 | **已完成** | 全量 773 form 表驱动反汇编、212 form 汇编子集（覆盖内核与用户态助记符）、184B note 自动注入合并、24B GPR PLT 动态/PIE/共享链接及 `myrelf.c` 三态 ELF64 自解析全部通过差分与运行回归。 | [`patches/binutils/0001-linx-port.patch`](patches/binutils/0001-linx-port.patch)、[`tools/gen_linx_binutils.py`](tools/gen_linx_binutils.py)、[`tests/test-binutils.sh`](tests/test-binutils.sh)、[`tests/test-myrelf.sh`](tests/test-myrelf.sh) |
| **P2** | GCC 16.2.0 标量后端 | **已完成主干** | `cc1`/`cc1plus`、`linx-blockify` 块结构重组（含入口头注入与每 16 条指令防 TB 分裂回退头）、结构体 `byval`/`sret` 与变参 ABI、软浮点 `libgcc`、原生 `cas{b,h,w,d}.aqrl` 原子操作均已闭环；跳转表与 128 位 `long double` 留待完备化阶段。 | [`patches/gcc/0001-linx-skeleton.patch`](patches/gcc/0001-linx-skeleton.patch)、[`tests/test-gcc-cc1.sh`](tests/test-gcc-cc1.sh) |
| **P3** | glibc 2.44 与动态链接 | **已完成主干** | 完成 glibc 2.44 `sysdeps/linx` overlay 迁移、固定 5 参数 `prctl` 与 `SA_RESTORER` 信号恢复桩，静态 `libc.a`、共享 `libc.so.6`、`/lib/ld-linux-linx64.so.1`、`Scrt1.o` 构建及 PIE/`ldd`/chroot 动态执行闭环；多线程 TP 相对 TLS 与 `-static-pie` 待补齐。 | [`patches/glibc/`](patches/glibc/)、[`tests/test-dynamic-hello.sh`](tests/test-dynamic-hello.sh)、[`tests/test-chroot-dynamic.sh`](tests/test-chroot-dynamic.sh) |
| **P4** | LFS 第 5/6 章交叉流水线 | **已完成** | 第 5 章（5 个阶段）与第 6 章（21 个阶段）共 26 个交叉与目标工具链阶段全部实现并通过，成功交叉产出目标架构 `binutils-pass2` 与 `gcc-pass2`。 | [`config/lfs-stages.tsv`](config/lfs-stages.tsv)、[`scripts/lfs/stages/`](scripts/lfs/stages/) |
| **P5** | 内核毕业与 LFS 第 7/8/10 章 | **已完成（30/30 阶段 + systemd 稳态实证）** | 内核 `CONFIG_LINX_INTC=n` 正常初始化毕业、`linx_lfs_defconfig` 及 32 位负返回/`execveat` `AT_FDCWD` 符号扩展修复消除 VFS/dcache Oops；`chapter07-chroot`、`chapter08-system`（`systemd 261.2` + `dbus` + `shadow` + `iproute2` + `inetutils`）、`chapter10-image`（集成客户机原生 GCC 16.2.0 的 4G ext4 镜像 `images/lfs-linx.img`）全部完成，QEMU 全系统引导验证 `is-system-running=running` 与 `root`/`linx` 登录（`10/10 PASS`）。 | [`patches/kernel/`](patches/kernel/)、[`patches/qemu/`](patches/qemu/)、[`patches/systemd/`](patches/systemd/)、[`scripts/lfs/stages/chapter08-system.sh`](scripts/lfs/stages/chapter08-system.sh)、[`scripts/lfs/stages/chapter10-image.sh`](scripts/lfs/stages/chapter10-image.sh)、[`tests/test-systemd-boot.sh`](tests/test-systemd-boot.sh) |
| **P6** | C++ 异常、自举与测试完备化 | **部分完成** | **已提前完成** C++ DWARF 跨帧异常展开（`_dl_find_object`）、`libstdc++`、客户机内原生 `gcc -O2`/`g++` 编译执行及路径中性 Release 分包审计；**待完成** 多线程原生 TLS、跳转表、客户机内三阶段工具链原生自举重建与 DejaGnu 全量套件接入。 | [`tests/test-cxx-eh.sh`](tests/test-cxx-eh.sh)、[`scripts/make-release.sh`](scripts/make-release.sh) |

---

## 2. 分模块工程产出与技术深度评估

### 2.1 仓内补丁资产量化统计

所有 LinxISA 移植改动均严格遵循“只读官方源码 + 幂等标准补丁”规范，全仓共维护 **9 类组件、33 个原子补丁文件**，均具备完整的 `git format-patch` 标准头部、DCO `Signed-off-by` 及新建文件匹配的上游 `SPDX-License-Identifier`，并全部通过正向应用与反向回退零冲突验证：

| 组件 | 补丁路径 | 涉及文件数 | 变更规模（增/删行） | 许可证（SPDX） | 当前成熟度 |
|---|---|---:|---:|---|---|
| **Binutils 2.47** | [`patches/binutils/0001-linx-port.patch`](patches/binutils/0001-linx-port.patch) | 38 | `+9726 / -1` | `GPL-3.0-or-later` | 生产可用（标量 + 24B PLT 动态链接 + 184B note） |
| **GCC 16.2.0** | [`patches/gcc/`](patches/gcc/)（`0001..0002`，2 个补丁） | 19 | `+3988 / -4` | `GPL-3.0-or-later`（运行时附 `GCC-exception-3.1`） | 核心闭环（C/C++ + DWARF EH + 共享库 `-lc`） |
| **glibc 2.44** | [`patches/glibc/`](patches/glibc/)（`0001..0003`，3 个补丁） | 66 | `+3090 / -13` | `LGPL-2.1-or-later` | 静态/共享/PIE 闭环（`prctl` + `SA_RESTORER`，单线程 TLS） |
| **Linux 6.18.8-linx** | [`patches/kernel/`](patches/kernel/)（`0000..0014`，15 个补丁） | 35 | `+573 / -140` | `GPL-2.0-only` | `CONFIG_LINX_INTC=n` 与 `systemd` PID 1 多用户稳态闭环（零内核 Oops） |
| **QEMU 10.2.50** | [`patches/qemu/`](patches/qemu/)（`0000..0005`，6 个补丁） | 30 | `+1411 / -38` | `GPL-2.0-or-later` | 用户态/系统态、零异构固件构建、信号恢复与零大小 TB 防护闭环（`0004` 为仿真补偿） |
| **LLVM / LLD 23** | [`patches/llvm/0001-lld-linx-reloc-fixes.patch`](patches/llvm/0001-lld-linx-reloc-fixes.patch) | 3 | `+74 / -35` | `Apache-2.0 WITH LLVM-exception` | Oracle 对照与纯源码内核引导就绪 |
| **musl 1.2.5** | [`patches/musl/0001-linx-musl-pto-0.58.6.patch`](patches/musl/0001-linx-musl-pto-0.58.6.patch) | 5 | `+38 / -38` | `MIT` | 源码引导期基线冒烟验证就绪（不进入 LFS 目标系统） |
| **libcap 2.78** | [`patches/libcap/0001-linx-psx-signal-arch.patch`](patches/libcap/0001-linx-psx-signal-arch.patch) | 1 | `+1 / -1` | `BSD-3-Clause OR GPL-2.0-only` | 已通过第 8 章与全系统镜像端到端实测 |
| **systemd 261.2** | [`patches/systemd/`](patches/systemd/)（`0001..0003`，3 个补丁） | 6 | `+26 / -14` | `LGPL-2.1-or-later` | 架构识别、`DT_STRTAB` 修正、Meson `< 1.4` 兼容与 QEMU 全系统 `running` 态实测通过 |

### 2.2 各工作流轨道技术评估

#### （1）轨道 A：Binutils 2.47 与 ISA 生成器（完成度：核心目标 100%）
- **表驱动生成体系**：[`tools/gen_linx_binutils.py`](tools/gen_linx_binutils.py) 与 [`tools/gen_linx_isa.py`](tools/gen_linx_isa.py) 直接解析纯文本 [`config/isa/linxisa-v0.58.json`](config/isa/linxisa-v0.58.json)，实现全量 **773 条指令表单**的最长掩码优先反汇编覆盖（解决 48/64 位指令被 32 位前缀误匹配问题）及 **212 条核心表单**的汇编支持。
- **关键编码细节闭环**：解决了分段立即数（split field）低位优先写入、访存偏移按数据宽度自动缩放、比较立即数尾随零移位因子、`lw.pcr` 跨段自动提升为 48 位 `hl.lw.pcr`、`HL.BSTART.CALL` 融合返回标签重定位（`CSETRET5_PCREL`）及“行首 `#` + 行内 `//`”无歧义注释规则兼容。
- **动态链接器契约突破**：`bfd/elf64-linx.c` 完整实现 `linx_elf_check_relocs`、`allocate_dynrelocs`、`finish_dynamic_symbol` 与 `relocate_section`，支持 24 字节 GPR（`x0`）PLT、`GOT`、`JUMP_SLOT`、`GLOB_DAT`、`RELATIVE`、`COPY` 以及 `%tpcrel_hi/%tpcrel_lo` 配对基址求解，并通过 [`tests/myrelf.c`](tests/myrelf.c) 完成 PIE / no-PIE / static 三态 ELF64 自解析验证。

#### （2）轨道 B：GCC 16.2.0 后端与 C++ 异常展开（完成度：约 88%）
- **块结构 `linx-blockify` 稳定运行**：在机器重组阶段自动完成函数入口头注入（规避 shrink-wrapping 无头入口）、调用点切块、条件跳转 `[BSTART COND][setc.*][C.BSTART.STD]` 展开、每 16 条指令插入顺序回退块头（防止跨 TB 切分丢失块状态）以及跳转/返回末尾 `c.bstop` 补齐，支撑了整个 glibc 2.44、binutils 2.47、GCC 16.2.0 自身及 `systemd 261.2` 的编译。
- **ABI 严格对齐**：实证并实现了所有聚合类型统一隐式按引用传参（`byval`）与 `sret` 隐藏指针返回（含 1 字节结构体）、变参函数全参数表走自然对齐栈槽（含固定参数）、32 位值寄存器内符号扩展，通过了与 Clang 的双向混链测试。
- **C++ 与 DWARF EH 提前闭环**：结合 glibc 头文件重新构建去除了 `-Dinhibit_libc` 的 `libgcc` unwinder（接入 `_dl_find_object`），完成了 `cc1plus`/`g++` 与 `libstdc++` 的静态及 PIE 动态跨帧异常捕获、RAII 析构与 `rethrow` 验证。
- **待补齐能力**：块结构跳转表生成（当前通过 `CC1_SPEC` 默认 `-fno-jump-tables` 规避）、多线程 TP（SSR `0x0000`）相对寻址 TLS 模型、128 位 `long double`（`TFmode`）及 `-static-pie` 支持。

#### （3）轨道 C：glibc 2.44 与第 8 章系统运行库（完成度：glibc/核心系统运行库 95%，扩展语言包待补齐）
- **glibc 2.44 升级落地**：未采用降级至 2.43 的妥协路线，直接在官方 `glibc-2.44` 上完成 `sysdeps/linx` overlay 移植（`0001`）、固定 5 参数 `prctl` 头（`0002`）与 `SA_RESTORER` 信号恢复桩（`0003`），对齐 `.note.pto.isa` `0.58.6`，产出了可工作的静态 `libc.a`、共享 `libc.so.6`、动态加载器 `/lib/ld-linux-linx64.so.1` 与 PIE 启动对象 `Scrt1.o`。
- **第 8 章系统组件闭环（已通过全系统引导实测）**：在 [`scripts/lfs/stages/chapter08-system.sh`](scripts/lfs/stages/chapter08-system.sh) 中按“先构建 `systemd 261.2`、后构建 `dbus 1.16.2`（`-Dsystemd=enabled`）”顺序接通 `systemd-logind`，并完整交叉构建 `zlib`、`expat`、`pcre2`、`libxcrypt`、`attr`、`acl`、`libcap`、`kmod`、`util-linux`、`procps-ng`、`psmisc`、`openssl 4.0.1`（`no-asm no-shared` out-of-tree 并净化 `mkbuildinf.pl` 构建标志）、`shadow 4.20.2`（真实 `/bin/login`）、`iproute2 7.1.0` 与 `inetutils 2.8`；安装后统一清理 `.la`/`.pc` 构建路径并以 [`scripts/normalize-pto-note.py`](scripts/normalize-pto-note.py) 将全树 ELF `.note.pto.isa` 规范化为 184B。
- **待补齐能力**：与 GCC 联动的动态多线程 TLS（`DTPMOD64`/`DTPREL64`/`TPREL64`/`__tls_get_addr`），以及 LFS 第 8 章可选扩展语言依赖包（`libffi 3.8.0`、`elfutils 0.195`、`Python 3.14.7`、`Perl 5.44.0`）。

#### （4）轨道 D：Linux 6.18.8-linx 内核毕业与 QEMU 系统态闭环（完成度：98%）
- **成功关闭 `CONFIG_LINX_INTC` 旁路并定制 `linx_lfs_defconfig`（补丁 `0000..0005`）**：
  1. 对齐内核 `fs/binfmt_elf.c` 的 `.note.pto.isa` 至 `0.58.6`（`0000`）；
  2. 解耦 `linx_vuart.h` 声明与 `CONFIG_LINX_INTC`，并为虚拟串口显式 `select SERIAL_EARLYCON`（`0001..0002`）；
  3. 拆出独立的 `CONFIG_LINX_INTC_DRIVER=y` 保留中断控制器驱动，同时令 `CONFIG_LINX_INTC=n` 走通标准 `do_basic_setup()` 全量初始化路径（`0003`）；
  4. 根因定位并修复 `sysctl_core_init` 启动崩溃（禁用 Clang `MachineSink` 防止跨块拆散 `ADDTPC + ADDI` 地址对，`0004`）；
  5. 固化启用 CGROUPS、BPF、EPOLL、SIGNALFD、TIMERFD、EVENTFD、INOTIFY、NAMESPACES、SECCOMP、EXT4、VIRTIO 的 `linx_lfs_defconfig`（`0005`）。
- **彻底解决 `systemd` PID 1 内核 VFS/dcache Oops（补丁 `0006..0014`）**：
  - 在加固 sbitmap、SLUB、`cmpxchg`、`L.BSTART64` extable、pageattr 与 `unix_accept`（`0006..0011`）的基础上，进一步定位到 32 位负返回值与负目录描述符（如 `AT_FDCWD = -100`）在 64 位寄存器中未符号扩展导致的指针越界，通过 [`patches/kernel/0012-linx-lockref-put-return-i64.patch`](patches/kernel/0012-linx-lockref-put-return-i64.patch)、[`patches/kernel/0013-linx-i32-return-signext-workaround.patch`](patches/kernel/0013-linx-i32-return-signext-workaround.patch)（`LINX_SEXT_RETURN`）与 [`patches/kernel/0014-linx-execveat-fd-sext.patch`](patches/kernel/0014-linx-execveat-fd-sext.patch) 彻底消除了此前阻塞 `systemd` 稳态的 `proc_invalidate_siblings_dcache`（`proc_flush_pid`）内核 Oops。
- **QEMU 用户态与系统态完整修复（补丁 `0000..0005`）**：
  - `0000` 实现 `linx64-linux-user` 支持与零异构预编译固件离线构建；`0001` 修复用户态 `rt_sigreturn` 跳板系统调用号寄存器（`x1` → `a7`）；`0002..0004` 修复翻译期跨页非故障预取、IRQ 保留 `ICALL` 目标与每任务用户 ACR 块元数据快照；`0005`（[`patches/qemu/0005-target-linx-avoid-zero-size-tb-on-lookahead.patch`](patches/qemu/0005-target-linx-avoid-zero-size-tb-on-lookahead.patch)）消除首指令回退导致的零大小 TB 断言，使客户机内原生运行 `gcc -O2` 稳定通过。

#### （5）轨道 E：LFS 13.1-systemd 流水线与双模式发布基础设施（完成度：30/30 阶段全部实证 `done`）

按 [`config/lfs-stages.tsv`](config/lfs-stages.tsv) 登记的 **30 个流水线阶段** 逐章统计（全部已通过独立端到端全量实测）：

| LFS 章节 | 阶段范围 | 已完成 / 总阶段数 | 状态判定 | 详细评估 |
|---|---|---:|---|---|
| **第 5 章** | `binutils-pass1`、`gcc-pass1`、`linux-headers`、`glibc`（静态）、`libstdcxx` | **5 / 5** | **100% 完成（已实证）** | 交叉编译引导链与 985 个内核 UAPI 头文件安装全部幂等通过；glibc 静态构建显式 `libc_cv_have_libgcc_s=no`。 |
| **第 6 章** | `glibc-shared`、15 个核心 GNU 用户态工具、`gmp`/`mpfr`/`mpc`、`binutils-pass2`、`gcc-pass2` | **21 / 21** | **100% 完成（已实证）** | 全部基础工具及目标架构原生 `as`/`ld`/`gcc`/`g++` 交叉构建完成，可在 `qemu-linx64 -L "$LFS"` 与全系统镜像内执行。 |
| **第 7 章** | `chapter07-chroot`（chroot 目录骨架与动态验证） | **1 / 1**（`done`） | **100% 完成（端到端实证）** | [`scripts/lfs/stages/chapter07-chroot.sh`](scripts/lfs/stages/chapter07-chroot.sh) 建立合并 `/usr` 目录骨架并断言静态 `specs` 清零；在私有 user namespace + `binfmt_misc` chroot 下验证 `bash`、动态 `hello` 与 `ldd`。 |
| **第 8 章** | `chapter08-system`（基础系统、`systemd-261.2`、登录与网络工具） | **1 / 1**（`done`） | **100% 完成（端到端实证）** | [`scripts/lfs/stages/chapter08-system.sh`](scripts/lfs/stages/chapter08-system.sh) 完成核心库、`systemd 261.2`、`dbus 1.16.2`（`-Dsystemd=enabled`）、`shadow 4.20.2`、`iproute2 7.1.0`、`inetutils 2.8`、`openssl 4.0.1` 等交叉构建与安装元数据路径净化。 |
| **第 10 章** | `chapter10-kernel`（内核构建与烟测）、`chapter10-image`（4G ext4 镜像与 `systemd` 引导） | **2 / 2**（`done`） | **100% 完成（端到端实证）** | `chapter10-kernel.sh` 完成 15 个内核补丁应用与 `vmlinux-6.18.8-linx` 构建；`chapter10-image.sh` + `rootfs-stage.sh`/`rootfs-fix.sh` 保留目标机原生 GCC 16.2.0 C/C++ 工具链、脱敏 `hwdb.bin`、完成全镜像 184B PTO note 规范化并生成 `images/lfs-linx.img`，通过 `make systemd-boot-test` **10/10** 实测。 |

---

## 3. 验收门禁（G0–G10）与回归测试实证矩阵

对照总体规划书 §9 的验收门禁体系，当前各门禁的自动化覆盖与实测状态如下：

| 门禁 | 检验内容 | 验证入口 | 用例规模与判定标准 | 当前状态 |
|---|---|---|---|---|
| **G0** | R1–R6 策略、组件锁、SPDX 头、33 补丁标准头、宿主路径零泄漏与资产校验 | `make static-check` / `make env-check` / `make assets` | 离线校验全部 68 个 Shell 脚本与 Python 脚本语法、纯文本 ISA JSON、33 个补丁头部、8 份许可证全文、全仓受管文件零宿主机路径命中 | **已通过**（CI 每次自动执行） |
| **G0.5** | `.note.pto.isa` `0.58.6` 跨组件身份校验、184B 规范化与纯源码引导等价性 | `make note-check` / `bash tests/test-note-tools.sh` / `make pto-note-test` / `make bootstrap-verify` | note 工具链 6 步离线测试（CI 自动执行）、**22 / 22 项** 184B 规范化断言及 **17 / 17 项** 源码引导等价性检查 | **已通过**（离线项 CI 自动执行） |
| **G1 / G2** | Binutils 编码差分、反汇编、交叉链接、24B PLT/GOT/PIE 动态结构与 ELF64 自解析 | `make binutils-test` / `make elf-test` | **25 / 25 项** binutils 差分与动态重定位检查 + **6 / 6 项** `myrelf.c`（PIE / no-PIE / static）自解析检查 | **已通过** |
| **G3** | GCC `cc1` 标量代码生成与 Clang 双向 ABI 互操作 | `make gcc-test`（[`tests/test-gcc-cc1.sh`](tests/test-gcc-cc1.sh)） | **29 / 29 项检查**：27 组 `-O0/-O1/-O2` 端到端运行用例（含 9 参数栈传参、1B 结构体 `sret`、变参槽、计算跳转）+ 2 项 GCC↔Clang 双向混链 | **已通过** |
| **G4** | C++ 跨帧异常展开（DWARF EH）与栈恢复 | `make cxx-eh-test`（[`tests/test-cxx-eh.sh`](tests/test-cxx-eh.sh)） | **3 / 3 套全量用例**（`-O0`、`-O2`、`-Os`）：覆盖 landing pad `sp` 校验、局部变量保持、RAII 析构、嵌套 `double`/`int` 捕获与 `rethrow` | **已通过** |
| **G5** | 共享 glibc 2.44 与 `/lib/ld-linux-linx64.so.1` 动态加载 | `make dynamic-test`（[`tests/test-dynamic-hello.sh`](tests/test-dynamic-hello.sh)） | **3 / 3 种链接模式**（默认、`-pie`、`-no-pie`）：校验 `PT_INTERP` 并在 `qemu-linx64 -L "$LFS"` 下运行返回预期退出码 | **已通过** |
| **G6** | `binfmt_misc` + chroot 动态执行、信号恢复与 `ldd` | `make chroot-test`（[`tests/test-chroot-dynamic.sh`](tests/test-chroot-dynamic.sh)） | **4 / 4 类系统场景**（支持无特权 `unshare -Ur -m`）：静态程序、PIE 动态信号+`fork`/`pipe` 程序、`bash` 命令替换与管道、`ldd` 解析 `libc.so.6` | **已通过** |
| **G7** | LFS 第 5/6 章 26 阶段交叉与目标编译器构建 | `bash scripts/lfs/run-lfs.sh` | 26 个阶段全部 `done`，产出目标架构 `as`/`ld`/`cc1`/`cc1plus` | **已通过** |
| **G8** | 内核 `CONFIG_LINX_INTC=n` 毕业与 QEMU system 全路径无 Oops 启动 | `scripts/lfs/stages/chapter10-kernel.sh` / `make systemd-boot-test` | `linx_lfs_defconfig` + 15 个内核补丁构建 `vmlinux-6.18.8-linx`，QEMU 全系统引导全程零 `Oops`/`LINX_DIE`/`Kernel panic` | **已通过** |
| **G9** | LFS 第 7/8/10 章完整系统与 ext4 根镜像引导 `systemd` 多用户登录态 | `make systemd-boot-test`（[`tests/test-systemd-boot.sh`](tests/test-systemd-boot.sh)） | **10 / 10 项全系统断言**：到达 `Login Prompts`、`Serial Getty` 启动、经 `/bin/login` 以 `root`/`linx` 登录进入 `bash-5.3#`、`D-Bus` active、`systemd-logind` active 并创建 `seat0`、`systemctl is-system-running` 返回 `running`、Shell 命令执行正常 | **已通过** |
| **G10** | 路径中性发布审计、客户机原生自举与 DejaGnu 批量回归 | `make release-deps` / `make release`（[`scripts/make-release.sh`](scripts/make-release.sh)） | **已完成** 4 分包 Release 路径中性流式审计、GitHub Release 真实下载核验及客户机内原生 `gcc`/`g++` 编译运行；**待完成** 客户机内三阶段工具链全量自举重建与上游 DejaGnu 套件批量接入 | **部分完成** |

---

## 4. 规划与实现的架构演进偏差记录

在工程推进过程中，基于实测验证与开源可复现治理要求，对早期初步设想做出了六项合理的架构优化与调整：

1. **PLT 表项由“20 字节队列路径”调整为“24 字节 GPR（`x0`）路径”**：
   - *原因*：`qemu-linx64` 实测表明，通过 `CALL` 进入 `BSTART.STD IND` 块时块头会清空块内 `T/U` 临时队列，导致读取 `u#1` 跳转到零地址；改用通用调用者保存寄存器 `x0` 构造 24 字节非惰性绑定 PLT 后，跨共享库调用稳定运行。
2. **LFS 目标系统直接完成官方 `glibc-2.44` 静态与动态闭环，将 `musl` 严格隔离于引导期冒烟**：
   - *原因*：为严格遵循 LFS 13.1-systemd 规范，LFS 目标系统不引入任何 `musl` 依赖，直接基于 `vendor/lfs13.1sd/glibc-2.44.tar.xz` 完成 overlay 变基与动态加载器闭环；上游 `LinxISA/musl` 仅在 `./bootstrap.sh --from-source` 阶段构建至 Git 忽略目录 `vendor/musl/` 用于基线 `hello` 探针验证。
3. **C++ DWARF 异常展开（EH）由末期阶段提前至第 5/6 章闭环**：
   - *原因*：LFS 第 6 章目标编译器 `gcc-pass2` 及现代 C++ 基础组件依赖完整的 C++ 运行库支持；工程提前打通了基于 glibc `_dl_find_object` 的 DWARF 栈展开，消除了 `-fno-exceptions` 过渡技术债。
4. **新增非特权用户命名空间（`unshare -Ur -m`）`binfmt_misc + chroot` 验证机制**：
   - *原因*：避免在共享科研服务器或 CI 容器中强制要求 `sudo` 修改宿主机全局 `/proc/sys/fs/binfmt_misc`，大幅提升了开源复现安全性与自动化测试可移植性。
5. **升级为 100% 纯文本版本库治理与双模式依赖引导架构（`policy.version = V0.7.0`）**：
   - *原因*：彻底解除版本库对任何二进制成品的追踪依赖，内置未压缩纯文本 ISA 目录 [`config/isa/linxisa-v0.58.json`](config/isa/linxisa-v0.58.json)，通过 [`bootstrap.sh`](bootstrap.sh) 提供 `--from-source`（从锁定官方 Commit 编译并在 `patches/qemu/0000` 中剔除全部异构预编译固件）与 `--from-release`（从 GitHub Release 下载校验 4 个模块化 `.tar.zst` 归档）双入口，配合 `REPRO_CFLAGS` 与 [`scripts/make-release.sh`](scripts/make-release.sh) 流式归档扫描器根除宿主机路径泄漏。
6. **内核 32 位负返回符号扩展修复、QEMU 零大小 TB 防护与客户机原生工具链入镜**：
   - *原因*：针对早期 `systemd` PID 1 的 `proc_invalidate_siblings_dcache` Oops 与客户机运行原生 `gcc -O2` 触发的 TCG 断言，深入定位并补齐内核 32 位负错误码/`AT_FDCWD` 符号扩展补丁（`patches/kernel/0012..0014`）与 QEMU 首指令回退防护补丁（`patches/qemu/0005`），按“先 systemd 后 `dbus -Dsystemd=enabled`”顺序集成 `shadow`/`iproute2`/`inetutils` 并保留目标机原生 GCC 16.2.0 工具链于 `images/lfs-linx.img`，实现真正可登录、可联网、可原生编译的 LFS 系统镜像。

---

## 5. 现存技术缺口与下一阶段推进路线

当前 `V0.7.0` 已打通 30/30 个 LFS 阶段与 `systemd` 多用户登录态（`G0–G9` 全部通过），距离全特性完备的商业发行版级工具链与完整 LFS 扩展软件栈尚存以下明确演进边界：

| 后续里程碑 | 待收敛缺口项 | 当前影响范围 | 实施要点与验收目标 |
|---|---|---|---|
| **M1：工具链多线程 TLS、跳转表与静态 PIE 完备化** | ① TLS 暂为单线程全局降级语义；<br>② GCC 跳转表默认关闭（`CC1_SPEC` `-fno-jump-tables`）；<br>③ `long double` 暂等同 64 位 `double`（`DFmode`）；<br>④ 镜像内暂未启用 `-static-pie`（`rcrt1.o`）。 | 限制多线程并发读写 `__thread` / `thread_local` 变量、密集 `switch` 分支表优化、128 位浮点二进制互操作及静态 PIE 构建。 | 在 GCC 与 BFD/glibc 中连通基于 `ssrget`（SSR `0x0000`）的 LE/IE/GD TLS 模型与 `__tls_get_addr`；实现只读偏移表 + `IND` 块跳转表；启用 `TFmode` 16B `long double` soft-fp 与 glibc `--enable-static-pie`。 |
| **M2：LFS 第 8 章可选扩展语言与工具包** | 核心系统与 `systemd` / 登录 / 网络 / 原生 GCC 已全部闭环；待补齐 `libffi 3.8.0`、`elfutils 0.195`、`Python 3.14.7`、`Perl 5.44.0` 等 LFS 第 8 章外围扩展包。 | 影响依赖 Python / Perl 脚本环境的发行版外围开发工具及 [`manifest/lfs-packages.tsv`](manifest/lfs-packages.tsv) 剩余可选包覆盖率。 | 按 [`docs/psabi/linx64-elf-abi.md`](docs/psabi/linx64-elf-abi.md) 实现 `libffi` 与 `elfutils` 最小 `linx64` 后端补丁，进而在 chroot / 客户机内构建 Python 与 Perl。 |
| **M3：过渡期编译器/模拟器规避项收敛** | 内核构建中针对 bring-up Clang 的代码生成规避补丁、QEMU 任务 ACR 快照补偿及 `systemd-journal-flush` / `systemd-resolved` 服务裁剪仍存在（详见 §5.1）。 | 不阻塞当前 `is-system-running=running` 与原生开发，但需随上游 LLVM/QEMU 演进逐步替换为根因方案。 | 向上游 LLVM 推进 `ADDTPC/LO12` 伪指令捆绑与 i32 返回值符号扩展修复；排查 `varlink`/`systemd-resolved` notify 超时并启用 OpenSSL 动态共享库构建。 |
| **M4：全系统三阶段原生自举与标准测试套件** | ① 客户机内已具备原生 `gcc`/`g++`，但尚未执行完整三阶段工具链原生重编译比对；<br>② 尚未批量接入上游 DejaGnu（`gcc.dg` / binutils / glibc `make check`）。 | 编译器高阶优化与边角语义覆盖率尚待上游万级标准用例批量检验。 | 在 QEMU guest 内用目标原生 GCC 完整重编译 binutils/GCC；配置 `qemu-linx64` DejaGnu target board 运行核心测试集（全面闭环门禁 **G10**）。 |

### 5.1 已披露的已知局限与过渡期规避手段

为严格遵循学术与工程诚实准则、避免把过渡期规避伪装成终态根因实现，以下设计取舍与规避项均显式记录：

- **架构枚举与构建系统映射规避**：因上游 Meson 与 systemd 架构表尚未分配独立 `linx64` 枚举，[`patches/systemd/0001-linx-architecture.patch`](patches/systemd/0001-linx-architecture.patch) 在保留 `LIB_ARCH_TUPLE "linx64-linux-gnu"` 与 `ld-linux-linx64.so.1` 的同时将 `native_architecture()` 复用至 `ARCHITECTURE_RISCV64`，dbus/systemd 的 Meson `cross.cross` 亦暂映射 `cpu_family = 'riscv64'`。
- **bring-up Clang ABI / 代码生成规避**：内核补丁中的 `0004`（`--disable-machine-sink` 防跨块拆散地址对）、`0006`（sbitmap 负移位兼容）、`0011`（`af_unix` `newsock` `volatile`）以及 `0012..0014`（`lockref_put_return`、`LINX_SEXT_RETURN` 与 `execveat` `AT_FDCWD` 显式 64 位符号扩展）用于规避当前锁定基线 Clang 的 i32 返回/参数扩展与下沉缺陷。
- **QEMU 仿真状态切换补偿**：[`patches/qemu/0004-target-linx-task-block-snapshot.patch`](patches/qemu/0004-target-linx-task-block-snapshot.patch) 在内核任务切换时按任务保存/恢复用户态 ACR 块元数据快照，用于补偿模拟器全局 ACR 状态与多任务抢占切换之间的语义差异。
- **系统服务与构建选项裁剪**：[`scripts/lfs/rootfs-fix.sh`](scripts/lfs/rootfs-fix.sh) 显式 mask `systemd-journal-flush.service`（规避 varlink flush 挂起）且不启用 `systemd-resolved.service`（规避 `Type=notify` 启动超时循环，改由 `systemd-networkd` `10-eth0.network` + 静态 `/etc/resolv.conf` 提供网络与 DNS）；第 8 章 `openssl 4.0.1` 采用 `no-asm no-shared` 构建。
- **工具链语义边界**：TLS 仍为单线程全局数据段降级语义（多线程 TP 相对 TLS 未开启）；`CC1_SPEC` 默认附加 `-fno-jump-tables`；软浮点下 `long double` 暂等同 `double`（`DFmode`）；目标镜像暂设 `ENABLE_STATIC_PIE=0`（常规 `-static`、默认动态、`-pie` 与 `-no-pie` 均正常可用）。

---

## 6. 学术、许可证与开源治理合规性评估

对照开源软件供应链规范与学术研究可复现准则，当前仓库（`V0.7.0`）在四个维度的合规自评如下：

1. **学术与溯源规范（通过）**：
   - 版本库 100% 仅追踪纯文本工程文件（零二进制对象、零他人历史提交残留），经 [`scripts/check-policy.sh`](scripts/check-policy.sh) `--static` 全量扫描，**零宿主机个人目录路径命中、零系统 `/tmp` 硬编码、零私有凭据或特定个人开发机环境绑定**；
   - 所有外部官方源码包（[`config/external-sources.tsv`](config/external-sources.tsv) 39 条登记项 SHA-256）与上游公开 Git 仓库（[`config/components.lock`](config/components.lock) 与 [`config/upstream-repos.tsv`](config/upstream-repos.tsv) 6 个锁定 40 位 Commit SHA）均具备可公开验证的密码学溯源，提供 [`CITATION.cff`](CITATION.cff) 标准学术引用元数据。
2. **许可证与净室规范（通过）**：
   - 根 [`LICENSE`](LICENSE)（`BSD-3-Clause`）、[`NOTICE`](NOTICE)（12 类第三方上游来源、锁定提交与非官方免责声明）与 [`LICENSES/`](LICENSES/)（8 份标准开源许可证及例外条款原文）齐全；
   - 全仓所有 Shell/Python 脚本、`Makefile`、`bootstrap.sh`、锁文件、测试语料与顶层规划/评估文档均携带标准 `SPDX-License-Identifier`；9 类组件共 33 个补丁（含补丁内全部新建源码文件）各自严格沿用对应上游项目许可证，无任何跨不兼容许可证混用。
3. **项目结构与工程可复现规范（通过）**：
   - 采用扁平化单根布局，顶层规划书（[`linx-gnu-lfs-plan.md`](linx-gnu-lfs-plan.md)）、顶层阶段评估书（[`linx-gnu-lfs-stage.md`](linx-gnu-lfs-stage.md)）、`docs/` 专题技术文档与 [`config/components.lock`](config/components.lock) 单一事实来源层次清晰、口径一致；
   - 支持从零克隆后完全离线执行 `make static-check`，并通过 `./bootstrap.sh --from-source` 或 `./bootstrap.sh --from-release` 可复现恢复全部构建依赖。
4. **开源社区治理规范（通过）**：
   - 完整配备中英双语入口 [`README.md`](README.md)、贡献指南 [`CONTRIBUTING.md`](CONTRIBUTING.md)、安全漏洞私密报告策略 [`SECURITY.md`](SECURITY.md)、更新日志 [`CHANGELOG.md`](CHANGELOG.md)、Issue/PR 模板、GitHub Release 模块化校验归档及 GitHub Actions 自动化门禁（[`.github/workflows/ci.yml`](.github/workflows/ci.yml)）。
