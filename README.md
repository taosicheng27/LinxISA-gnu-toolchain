# LinxISA GNU Toolchain

[English Overview](#english-overview) | [中文说明](#项目简介)

## English Overview

**LinxISA GNU Toolchain** (`V0.7.0`) is an independent, reproducible open-source porting and system-building research project that brings **GNU Binutils 2.47**, **GCC 16.2.0** (C/C++), **glibc 2.44**, and **Linux From Scratch (LFS) 13.1-systemd** to the 64-bit block-structured **LinxISA (`linx64-unknown-linux-gnu`)** architecture.

- **100% Pure-Text Repository & Zero Prebuilt Binaries**: Git tracks strictly pure-text build scripts, unified-diff patches, machine-readable ISA/stage manifests, code generators, regression suites, and documentation. All GNU/LFS source tarballs come exclusively from official upstream releases verified by SHA-256 ([`config/external-sources.tsv`](config/external-sources.tsv)), and baseline bootstrap repositories (`LinxISA/{llvm-project,linux,musl,qemu}`) are pinned to exact 40-character public Git commits ([`config/upstream-repos.tsv`](config/upstream-repos.tsv)).
- **Dual-Mode Dependency Bootstrap**: Users can prepare all baseline dependencies either by compiling 100% from pinned upstream source code (`./bootstrap.sh --from-source`, with all foreign prebuilt firmware/vDSO blobs stripped) or by fetching path-neutral, SHA-256-verified modular archives from GitHub Releases (`./bootstrap.sh --from-release`).
- **End-to-End Verification Closure (`V0.7.0`)**:
  - Binutils 2.47 (`as`/`ld`/`objdump`/`readelf`/`nm`/`ar`/`strip`, 773-form table-driven disassembly, 24-byte GPR PLT dynamic linking, 184-byte `.note.pto.isa` injection & deduplication; `make binutils-test` **25/25**);
  - GCC 16.2.0 C/C++ backend + `linx-blockify` machine-reorg pass, soft-float `libgcc`, `_dl_find_object` DWARF C++ exception unwinding, and `libstdc++` (`make gcc-test` **29/29**, `make cxx-eh-test` **3/3**);
  - glibc 2.44 static & shared libraries (`libc.so.6`, `/lib/ld-linux-linx64.so.1`) and 184-byte PTO ISA note normalization (`make dynamic-test` **3/3**, `make pto-note-test` **22/22**);
  - Unprivileged user-namespace `binfmt_misc + chroot` dynamic execution (`make chroot-test` **4/4**) and all **30/30 LFS 13.1-systemd stages**, producing a bootable 4 GiB ext4 root image (`images/lfs-linx.img`) with Linux 6.18.8 (`CONFIG_LINX_INTC=n`), `systemd 261.2` (`is-system-running=running`), `shadow` (`root`/`linx` login), `iproute2`/`inetutils` networking, and guest-native GCC 16.2.0 C/C++ compilation (`make systemd-boot-test` **10/10**).

Quick Start: run `make static-check` for an instant offline audit; run `./bootstrap.sh --from-source` (or `./bootstrap.sh --from-release`) to prepare dependencies; then build QEMU and the full LFS system via `make qemu-static qemu-system && bash scripts/lfs/run-lfs.sh`, and verify with `make check`.

---

## 项目简介

本仓库面向 **LinxISA 64 位（`linx64-unknown-linux-gnu`）** 块结构指令集，基于官方原版 GNU 与 Linux From Scratch（LFS 13.1-systemd）源码包叠加 [`patches/`](patches/README.md) 下的标准补丁集，构建完整 GNU 工具链（**Binutils 2.47 / GCC 16.2.0 / glibc 2.44**）及全套 30 阶段可启动 Linux 系统镜像。当前发布版本：[`V0.7.0`](VERSION)（单一事实来源见 [`config/components.lock`](config/components.lock)）。

### 免责声明

本项目是独立的开源工具链移植与系统构建研究工程，**并非** Huawei、LinxISA 官方组织、Free Software Foundation（FSF）或 Linux From Scratch 项目的官方产品，亦未获得上述机构的背书。LinxISA 架构规范与上游组件源码均以其各自官方发布为准；本仓库中的移植补丁、构建脚本与技术文档仅代表本工程自身的研究实现。

## 核心特性与验证矩阵

- **基础依赖双模式纯源码引导**：[`bootstrap.sh`](bootstrap.sh) 提供 `--from-source`（从锁定官方公开 Commit 与 39 个官方源码包全量编译 LLVM 23、Linux 6.18.8 UAPI 与基线内核、musl、initramfs 及零异构 blob 的 QEMU 10.2.50）与 `--from-release`（从 GitHub Release 下载校验分包归档）两种标准入口；`make bootstrap-verify` **17/17** 等价性核验通过。
- **GNU Binutils 2.47（`linx64`）**：完整实现 `as`/`ld`/`objdump`/`readelf`/`nm`/`ar`/`strip`；由纯文本 [`config/isa/linxisa-v0.58.json`](config/isa/linxisa-v0.58.json) 自动生成 773 条反汇编规则与 212 条汇编规则；支持 24 字节 GPR PLT、GOT/PIE/RELRO/COPY 动态重定位及 184B `.note.pto.isa` 自动注入（`make binutils-test` **25/25**）。
- **GNU GCC 16.2.0（C / C++ / `libgcc` / `libstdc++`）**：实现 `gcc/config/linx/` 后端与 `linx-blockify.cc` 块化重组 pass（入口块头注入、条件块展开、每 16 条指令防 TB 分裂回退头与块尾 `c.bstop`），支持软浮点、聚合类型隐式指针传参（byval/sret）、自然栈槽变参、内联原子 CAS 及基于 `_dl_find_object` 的静态/动态 C++ 异常展开（`make gcc-test` **29/29**，`make cxx-eh-test` **3/3**）。
- **glibc 2.44（静态与共享库）**：基于 `sysdeps/linx` 架构移植补丁、固定 5 参数 `prctl` 头与 `SA_RESTORER` 信号恢复桩，构建 `libc.a`、`libc.so.6`、`/lib/ld-linux-linx64.so.1` 与 `Scrt1.o`；配套 [`scripts/normalize-pto-note.py`](scripts/normalize-pto-note.py) 完成 184B `.note.pto.isa` 规范化（`make dynamic-test` **3/3**，`make pto-note-test` **22/22**）。
- **binfmt_misc + chroot 与 LFS 13.1-systemd 全系统（30/30 阶段）**：支持非特权私有 user/mount namespace 注册静态 `qemu-linx64`（`make chroot-test` **4/4**）；完整闭环第 5/6/7/8/10 章共 30 个构建阶段，产出正常 `do_basic_setup()` 初始化路径内核（`CONFIG_LINX_INTC=n`）与集成 `systemd 261.2`、`shadow` 登录（`root`/`linx`）、`iproute2`/`inetutils` 网络工具及目标机原生 `gcc`/`g++` 的 4G ext4 镜像 `images/lfs-linx.img`（`make systemd-boot-test` **10/10**，`make elf-test` 通过）。

## 宿主环境要求

- **操作系统与基础工具**：Linux `x86_64`；需具备 `bash`、`make`（>= 4.3）、`gcc`/`g++`（>= 12.0）、`binutils`（>= 2.40）、`python3`、`git`、`curl`、`patch`、`tar`、`xz`、`gzip`、`bzip2`、`zstd`、`cpio`、`bc`、`bison`、`flex`、`cmake`、`ninja`、`meson`、`pkg-config`、`md5sum`、`sha256sum`、`mke2fs`/`debugfs`/`e2fsck`/`truncate`（`e2fsprogs`）与 `systemd-hwdb`。
- **宿主开发头文件包**：构建 QEMU 需安装 `glib-2.0`、`gmodule-no-export-2.0`、`pixman-1` 与 `zlib` 开发包（如 Ubuntu/Debian 下的 `libglib2.0-dev libpixman-1-dev zlib1g-dev`，系统态 GTK 窗口可选 `libgtk-3-dev`）。
- **并发与内存建议**：编译并发度 `JOBS` 默认自适应宿主 CPU 核心数并支持 `MAX_JOBS` 上限；引导阶段自动收敛 `BOOTSTRAP_JOBS<=8` 且 `LLVM_PARALLEL_LINK_JOBS=1`，`glibc` 编译与全部组件 `make install` 自动锁定 `-j1`。**物理内存小于 16 GB 的机器建议显式设置 `JOBS=2`**（如 `JOBS=2 ./bootstrap.sh --from-source`）。

## 三步快速开始

### 1. 离线静态审计与基础依赖引导

```bash
# 克隆后无需任何外部缓存即可运行的离线静态合规审计
make static-check

# 准备基础构建依赖（二选一）：
./bootstrap.sh --from-source     # 入口 1：从锁定官方公开源码与 39 个官方包全量编译
# ./bootstrap.sh --from-release  # 入口 2：从 GitHub Release 下载校验 4 个模块化依赖归档包

# 校验工作区边界、39 个源码包哈希与三方 PTO ISA Note 一致性
make env-check
make assets
make note-check
```

### 2. 构建模拟器、GNU 工具链与 LFS 30 阶段系统

```bash
# 构建宿主机静态用户态与系统态 QEMU（零异构固件 blob）
make qemu-static
make qemu-system

# 可选：单独构建并回归宿主机独立 Linx GNU binutils / GCC cc1
make binutils && make binutils-test
make gcc      && make gcc-test

# 执行完整 LFS 13.1-systemd 30 阶段流水线（幂等 stamp，可断点续跑）
bash scripts/lfs/run-lfs.sh --plan
bash scripts/lfs/run-lfs.sh
```

### 3. 编译运行最小示例与全套回归

```bash
# 编译并运行 examples/ 下的 C / C++ 异常示例
make demos
./build/qemu-static/qemu-linx64 ./out/demos/hello

# 运行全套自动化回归验证
make check
make pto-note-test
make chroot-test
make systemd-boot-test
make elf-test
```

更多交叉编译与 QEMU 系统镜像交互启动方法见 [`examples/README.md`](examples/README.md) 与 [`docs/building.md`](docs/building.md)。

## 仓库目录导览

| 路径 | 说明 |
|---|---|
| [`bootstrap.sh`](bootstrap.sh)、[`Makefile`](Makefile) | 双模式基础依赖引导入口与统一构建/回归/打包调度入口 |
| [`linx-gnu-lfs-plan.md`](linx-gnu-lfs-plan.md)、[`linx-gnu-lfs-stage.md`](linx-gnu-lfs-stage.md) | 顶层总体技术规划书与 `V0.7.0` 工程阶段完成度量化评估书 |
| [`config/`](config/components.lock) | 组件与策略锁、相对路径环境配置、上游 Git Commit 锁、39 包 SHA-256 登记表、LFS 阶段表及纯文本 ISA JSON / 内核基线配置 |
| [`patches/`](patches/README.md) | `binutils` / `gcc` / `glibc` / `kernel` / `qemu` / `llvm` / `musl` / `libcap` / `systemd` 标准补丁集（共 33 个） |
| [`scripts/`](scripts/00-env.sh) | 模块化引导脚本（`bootstrap/*.sh`）、策略/资产门禁、组件构建、LFS 30 阶段流水线与路径中性发布打包脚本 |
| [`tools/`](tools/gen_linx_isa.py) | ISA 机器可读目录摘要、binutils opcode/汇编表、GCC 机器描述桩与 LFS 软件包清单生成器 |
| [`examples/`](examples/README.md) | 最小可运行 C 与 C++17 STL/异常冒烟示例 |
| [`tests/`](tests/test-binutils.sh) | 引导等价性、binutils 差分、GCC 混链、C++ EH、动态链接、PTO Note、chroot、systemd 启动与 `myrelf.c` 回归套件 |
| [`docs/`](docs/architecture.md) | 技术架构、构建运行指南、模块状态、psABI 规范、源码引导、目录治理与专题移植说明 |
| [`manifest/`](manifest/lfs-packages.tsv) | LFS 13.1-systemd 94 项软件包适配分类清单 |
| [`LICENSE`](LICENSE)、[`NOTICE`](NOTICE)、[`LICENSES/`](LICENSES/) | 本工程 `BSD-3-Clause` 主许可证、第三方组件归属声明与 8 套上游许可证全文 |
| `vendor/`、`src/`、`build/`、`out/`、`images/`、`logs/`、`tmp/`、`release/` | `.gitignore` 忽略的本地只读依赖缓存与运行时构建产物目录（不纳入版本库） |

## 文档索引

- [`linx-gnu-lfs-plan.md`](linx-gnu-lfs-plan.md)：LinxISA GNU 工具链与 LFS 13.1-systemd 总体技术规划书（架构约束、移植路线与验收体系）。
- [`linx-gnu-lfs-stage.md`](linx-gnu-lfs-stage.md)：`V0.7.0` 工程阶段完成度评估书（里程碑 `P0–P6`、门禁 `G0–G10` 实证矩阵与现存技术边界）。
- [`docs/architecture.md`](docs/architecture.md)：技术架构、块结构后端、24B GPR PLT 动态链接契约与补丁集概览。
- [`docs/building.md`](docs/building.md)：从源码引导、LFS 30 阶段构建、交叉编译到 QEMU 系统启动与打包的完整操作手册。
- [`docs/status.md`](docs/status.md)：`V0.7.0` 子系统验证完成度、核心技术机制与后续演进路线。
- [`docs/bootstrap-dependencies.md`](docs/bootstrap-dependencies.md)：`P01`~`P10` 上游公开源码溯源、锁定 Commit 与双模式引导说明。
- [`docs/workspace-layout.md`](docs/workspace-layout.md)：扁平化单根工作区布局、Git 纯文本追踪边界与清理规范。
- [`docs/psabi/linx64-elf-abi.md`](docs/psabi/linx64-elf-abi.md)：`linx64` 64 位 ELF psABI 技术规范。
- [`docs/binutils-port-notes.md`](docs/binutils-port-notes.md)、[`docs/kernel-intc-notes.md`](docs/kernel-intc-notes.md)、[`docs/chroot-binfmt-notes.md`](docs/chroot-binfmt-notes.md)：Binutils 移植、内核正常初始化毕业与 `binfmt_misc + chroot` 专题说明。
- [`CONTRIBUTING.md`](CONTRIBUTING.md)、[`SECURITY.md`](SECURITY.md)、[`CHANGELOG.md`](CHANGELOG.md)、[`CITATION.cff`](CITATION.cff)：贡献规范、安全策略、版本日志与学术引用元数据。

## 构建约束与清理

- **唯一官方源码来源**：GNU/LFS 源码包仅取自 `vendor/lfs13.1sd/`（经 SHA-256 与 MD5 双重核验），LinxISA 架构移植全部以 `patches/` 叠加，不篡改上游原版压缩包。
- **工作区与临时目录隔离**：仓库根即默认 `$WORKSPACE`，所有临时文件严格限制在 `$WORKSPACE/tmp/`，不使用系统 `/tmp`；外部网络下载受 `ALLOW_NETWORK=1` 与锁定哈希表约束。
- **一键清理**：`make clean-logs` 清理日志；执行 `rm -rf logs tmp release build out images experiments src/binutils-* src/gcc-* src/glibc-*` 即可在保留 `vendor/` 与 `src/{linux-6.18.8-linx,qemu-linx}` 引导依赖的前提下回到纯净源码态。

## 目标平台规格与已知边界

| 项目 | 规范定义 |
|---|---|
| 目标三元组 | `linx64-unknown-linux-gnu` |
| ELF `e_machine` | `EM_LINXISA = 233 (0xE9)`，ELF64 Little-Endian |
| 数据模型与寄存器 | LP64；24 个 64 位 GPR（`zero, sp, a0–a7, ra, s0–s8, x0–x3`）；`sp` 16 字节对齐 |
| 浮点与聚合类型 ABI | 纯软浮点（`CONFIG_FPU=n`）；聚合类型采用隐式指针传参（byval）与 `sret` 返回；变参走自然对齐栈槽 |
| 系统调用与动态加载器 | `a7` 传系统调用号，`BSTART.SYS` 内 `acrc 1` 后紧跟 `c.bstop`；动态链接器 `/lib/ld-linux-linx64.so.1` |
| ISA 身份标识 | `.note.pto.isa`（PTO `0.58.6`，773 条指令，规范化单记录 184 字节） |

**已知技术边界**：跳转表暂由 `CC1_SPEC` 默认以 `-fno-jump-tables` 关闭；TLS 当前采用单线程全局数据段降低策略；软浮点下 `long double` 暂等同 `double`；目标镜像内暂未开启 `-static-pie`（静态 `-static`、默认动态、`-fPIE -pie` 与 `-no-pie` 均已闭环）；客户机网络默认由 `systemd-networkd`（`10-eth0.network`）管理。

## 许可证对照表

| 范围 | 许可证 | 说明与许可证全文位置 |
|---|---|---|
| 本工程原创脚本、生成器、测试、示例、配置与文档 | `BSD-3-Clause` | 根 [`LICENSE`](LICENSE)、[`LICENSES/BSD-3-Clause.txt`](LICENSES/BSD-3-Clause.txt) |
| Binutils 移植补丁（`patches/binutils/`） | `GPL-3.0-or-later` | [`LICENSES/GPL-3.0-or-later.txt`](LICENSES/GPL-3.0-or-later.txt) |
| GCC 移植补丁（`patches/gcc/`） | `GPL-3.0-or-later`（运行时库附加 `GCC-exception-3.1`） | [`LICENSES/GPL-3.0-or-later.txt`](LICENSES/GPL-3.0-or-later.txt)、[`LICENSES/GCC-exception-3.1.txt`](LICENSES/GCC-exception-3.1.txt) |
| glibc overlay 补丁与测试夹具（`patches/glibc/`、`tests/fixtures/`） | `LGPL-2.1-or-later` | [`LICENSES/LGPL-2.1-or-later.txt`](LICENSES/LGPL-2.1-or-later.txt) |
| Linux 内核补丁与基线配置（`patches/kernel/`、`config/kernel/`） | `GPL-2.0-only` | [`LICENSES/GPL-2.0-only.txt`](LICENSES/GPL-2.0-only.txt) |
| QEMU 用户态与系统态补丁（`patches/qemu/`） | `GPL-2.0-or-later` | [`LICENSES/GPL-2.0-or-later.txt`](LICENSES/GPL-2.0-or-later.txt) |
| LLVM / LLD 补丁（`patches/llvm/`） | `Apache-2.0 WITH LLVM-exception` | [`LICENSES/Apache-2.0-WITH-LLVM-exception.txt`](LICENSES/Apache-2.0-WITH-LLVM-exception.txt) |
| musl 引导期补丁（`patches/musl/`） | `MIT` | [`LICENSES/MIT.txt`](LICENSES/MIT.txt) |
| libcap 移植补丁（`patches/libcap/`） | `BSD-3-Clause OR GPL-2.0-only` | [`LICENSES/BSD-3-Clause.txt`](LICENSES/BSD-3-Clause.txt)、[`LICENSES/GPL-2.0-only.txt`](LICENSES/GPL-2.0-only.txt) |
| systemd 移植补丁（`patches/systemd/`） | `LGPL-2.1-or-later` | [`LICENSES/LGPL-2.1-or-later.txt`](LICENSES/LGPL-2.1-or-later.txt) |

完整的第三方组件来源、锁定提交与归属声明见 [`NOTICE`](NOTICE)。
