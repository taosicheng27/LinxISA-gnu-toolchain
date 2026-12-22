<!-- SPDX-License-Identifier: BSD-3-Clause -->
# LinxISA GNU 工具链与 LFS 13.1 构建规划书

- **基线版本**：`V0.7.0`（策略基线 `policy.version = V0.7.0`，单一事实来源见 [`config/components.lock`](config/components.lock)）
- **目标**：为 LinxISA（`linx64`）指令集构建 GNU 工具链（binutils + GCC + glibc），并以 LFS 13.1-systemd 为蓝本构建 `linx64` 版 Linux From Scratch
- **配套阶段评估书**：[`linx-gnu-lfs-stage.md`](linx-gnu-lfs-stage.md)（当前仓库各里程碑、LFS 阶段与回归套件的实际完成度评估）
- **原创文档许可**：`BSD-3-Clause`（详见根目录 [`LICENSE`](LICENSE)、[`NOTICE`](NOTICE) 与 [`LICENSES/`](LICENSES/)）
- **规范参考**：<https://www.linuxfromscratch.org/lfs/>、<https://linxisa.github.io/>

> **工程构建约束（R1–R6）与独立开源声明**
>
> | 编号 | 约束内容 |
> |---|---|
> | **R1** | 只从单根工作区 `$WORKSPACE`（默认为仓库根目录）及子目录取资源；不引用本机其它实验项目；外部源码获取严格按 [`config/external-sources.tsv`](config/external-sources.tsv)（39 项官方源码包 SHA-256）与 [`config/upstream-repos.tsv`](config/upstream-repos.tsv)（锁定 40 位公开 Git Commit）校验（联网下载须显式开启 `ALLOW_NETWORK=1`）。 |
> | **R2** | 基础目标：基于官方 GNU 源码构建 LinxISA（`linx64`）GNU 工具链。 |
> | **R3** | 最终目标：为 LinxISA 版 Linux From Scratch（LFS 13.1-systemd）准备必要工具链与脚本化构建流水线。 |
> | **R4** | GNU 工具链源码只来自 `$WORKSPACE/vendor/lfs13.1sd/` 官方只读源码包；Linx 支持一律通过 [`patches/`](patches/README.md) 下的标准补丁幂等叠加，不直接复刻或篡改上游源码树。 |
> | **R5** | 编译并发度 `JOBS` 默认自适应宿主机在线 CPU 核心数，支持 `JOBS` / `MAX_JOBS` 环境变量覆盖；引导期自动收敛 `BOOTSTRAP_JOBS<=8` 且 `LLVM_PARALLEL_LINK_JOBS=1`，`glibc` 编译与各组件 `make install` 锁定 `-j1`（物理内存小于 16 GB 的机器建议显式设置 `JOBS=2`）。 |
> | **R6** | 构建与测试临时产物不使用系统临时目录（规避 tmpfs 内存占用与跨用户污染），统一落入 `$WORKSPACE/tmp`；版本库 100% 仅追踪纯文本文件，代码、文档与发布归档保持路径中性，禁止包含宿主机个人绝对路径。 |
>
> - **上游基线双模式引导**：LinxISA 机器可读指令目录以纯文本内置于 [`config/isa/linxisa-v0.58.json`](config/isa/linxisa-v0.58.json)；LLVM / QEMU / Linux / musl 基线依赖与 LFS 官方包池按 [`config/components.lock`](config/components.lock) 锁定版本由 [`bootstrap.sh`](bootstrap.sh) 提供 `--from-source`（从锁定官方源码全量编译并剔除全部异构预编译固件）与 `--from-release`（从 GitHub Release 下载校验路径中性模块化归档）双模式准备；以上约束由 [`scripts/check-policy.sh`](scripts/check-policy.sh) 与 [`scripts/check-assets.sh`](scripts/check-assets.sh)（`make static-check` / `make env-check` / `make assets`）强制门禁校验。
> - **独立开源与净室声明**：本项目是独立的开源工具链移植与系统构建研究工程，**并非** Huawei、LinxISA 官方组织、Free Software Foundation（FSF）或 Linux From Scratch（LFS）项目的官方产品。工程严格遵循净室（Clean-Room）开发准则，仅使用公开架构规范与官方开源代码，不引入任何未公开内部代码。
> - **文档分工**：本文档为总体技术规划书；现行版本已完成阶段、架构演进差异与技术边界评估见 [`linx-gnu-lfs-stage.md`](linx-gnu-lfs-stage.md)，现行目录与子系统架构见 [`docs/architecture.md`](docs/architecture.md)。

- **结论先行**：**技术上可行，但这不是“改几个 configure 参数”的工程**。上游 binutils 2.47、GCC 16.2.0、glibc 2.44 对 `linx64` **零原生支持**，需要新增 binutils 后端、GCC 后端、glibc 移植/升级，并把默认仅能跑 busybox initramfs 的 Linx bring-up 内核提升到可运行 systemd 的发行版级内核。建议按“LLVM 做黑盒差分基准（Oracle）/引导、GNU 独立实现做交付”的双轨、分阶段推进。
- **V0.7.0 执行进展**：版本库已完成 100% 纯文本治理与 `./bootstrap.sh --from-source|--from-release` 双模式源码引导（`make bootstrap-verify` **17/17**）；全部 30/30 个 LFS 阶段（含 `chapter07-chroot`、`chapter08-system` systemd 261.2 + dbus + shadow + iproute2 + inetutils、`chapter10-kernel` 与 `chapter10-image` 集成目标机原生 GCC 16.2.0 的确定性 4G ext4 镜像 `images/lfs-linx.img`）已通过端到端全量实测并标记 `done`；补丁栈覆盖 9 类组件共 33 个标准补丁（含消除 systemd PID 1 内核 VFS/dcache Oops 的 32 位负返回/`execveat` `AT_FDCWD` 符号扩展补丁及 QEMU 零大小 TB 防护补丁），QEMU 全系统引导到达 `systemd` 多用户运行态（零内核 Oops、`is-system-running=running`、`root`/`linx` 串口登录，`make systemd-boot-test` **10/10**）；新增 PTO note 184B 规范化工具（`make pto-note-test` **22/22**）与 ELF64 自解析验证（`make elf-test` **6/6**）。剩余演进边界详见 [`linx-gnu-lfs-stage.md`](linx-gnu-lfs-stage.md) §5。

---

## 0. 一页结论

1. **现状**：公开上游基线已有可用的 LLVM 23 / LLD / QEMU 10.2 / Linux 6.18.8 / musl / glibc（2.43 fork），hello 与 busybox Linux 启动均通过。但公开工具链只有 LLVM，没有 binutils/GCC；上游 GNU 源码也没有 `linx64` 支持。
2. **最大技术风险不是“写汇编器”，而是 GCC 后端 + 内核发行版化**：
   - GCC 需要适配块结构 ISA（每个基本块有 header，调用/分支在 header 中编码目标），但已用 QEMU 实证“标量 + 手工序言 + `RET` 块”可行，风险可控。
   - 内核默认 `CONFIG_LINX_INTC=y` 会绕过 `do_basic_setup()`，只手工初始化极少数子系统；且默认配置缺少 ext4、cgroups、epoll、inotify、seccomp、virtio-net 等。**不解决这一点，LFS 的 systemd 无法启动**。
3. **必须先修一个版本裂缝**：锁定上游组件集中，LLVM/内核对 `.note.pto.isa` 要求 **0.58.6**，而公开 pinned glibc 的 `dl-prop.h`（及上游内核源码默认常量）仍停留在 **0.58.3**。动态 glibc 程序会被 `ld.so` 拒绝。这是数行修补 + CI 一致性检查，必须作为第 0 项任务。
4. **推荐路线**：
   - 第 0 阶段：冻结组件锁、修 note、写 psABI、建立纯源码双模式基线引导、做静态 `qemu-user`。
   - 第 1 阶段：**先 binutils**（用 ISA JSON 自动生成 opcode，LLVM MC 输出做黑盒差分 Oracle），再做 **GCC 最小标量后端**（整数 + 软浮点，无 vector/tile）。
   - 第 2 阶段：libc 验证 → glibc 2.43→2.44 overlay 变基 → GCC 构建 glibc → PIE/共享库/TLS。
   - 第 3 阶段：LFS 第 5/6 章交叉构建 → 第 7/8 章用静态 `qemu-user` chroot 与交叉分阶段构建 → QEMU `-kernel` 直接启动镜像；GRUB 先跳过。
   - 第 4 阶段：C++ 异常/RTTI、libstdc++、GCC 自举、内核 INTC 毕业、systemd 多用户登录与网络启动、自举重建。
5. **工程复杂度梯队**：
   - 第一梯队（最小可用 GNU 工具链）：C 标量后端、静态链接、能编译 libc 与核心用户态工具；
   - 第二梯队（可启动的 LFS 基础系统）：内核 `CONFIG_LINX_INTC` 毕业、systemd 启动、QEMU 根镜像与基本多用户登录/网络环境（主要不确定性在内核发行版化与架构敏感库适配）；
   - 第三梯队（完备 GNU 工具链）：C++ DWARF 异常展开、PIE/共享库动态链接、完整多线程 TLS、跳转表、三阶段原生自举与标准回归测试套件。

---

## 1. 事实基线

### 1.1 工作区资产与上游基线

| 路径（相对 `$WORKSPACE`） | 内容 | 状态与获取方式 |
|---|---|---|
| `vendor/lfs13.1sd/` | LFS 13.1-systemd 的 39 个核心官方源码包与补丁：binutils 2.47、gcc 16.2.0、glibc 2.44、systemd 261.2、shadow 4.20.2、iproute2 7.1.0、inetutils 2.8 等 | 官方只读源码池，SHA-256 逐条登记于 [`config/external-sources.tsv`](config/external-sources.tsv)（全量 94 项清单分类见 [`manifest/lfs-packages.tsv`](manifest/lfs-packages.tsv)） |
| `config/isa/linxisa-v0.58.json` | 纯文本 LinxISA v0.58.6 机器可读指令目录（773 条指令定义） | 仓内内置纯文本规范资产，引导时同步至 `vendor/isa/linxisa-v0.58.json`，由 `tools/gen_linx_*.py` 消费 |
| `bootstrap.sh`（及 `scripts/bootstrap/*.sh`） | 上游公开源码与 LFS 官方包池的双模式可复现引导脚本 | 支持 `--from-source`（100% 锁定源码编译）与 `--from-release`（GitHub Release 分包下载核验） |
| `patches/{binutils,gcc,glibc,kernel,qemu,llvm,musl,libcap,systemd}/` | 针对各上游组件的移植与修复补丁集（9 类共 33 个） | 标准 `git format-patch` 格式，含 DCO `Signed-off-by` 与上游匹配 SPDX 标识 |
| `vendor/` 与 `src/{linux-6.18.8-linx,qemu-linx}` | `.gitignore` 隔离的引导期构建依赖缓存与干净内核 / 零异构固件 QEMU 源码树 | 由 `./bootstrap.sh --from-source` 或 `./bootstrap.sh --from-release` 生成，不纳入 Git 追踪 |
| `build/qemu-static/qemu-linx64` | 静态链接版 QEMU user-mode（`10.2.50`） | 由 [`scripts/build-qemu-static.sh`](scripts/build-qemu-static.sh)（`make qemu-static`）构建，供 `binfmt_misc` 与 chroot 使用 |
| `build/qemu-system/qemu-system-linx64`（及 `vendor/qemu/bin/qemu-system-linx64`） | QEMU system-mode 模拟器 | 由 [`scripts/build-qemu-system.sh`](scripts/build-qemu-system.sh)（`make qemu-system`）或 `scripts/bootstrap/60-build-qemu.sh` 构建，用于 `-kernel` 全系统启动 |
| `vendor/llvm/bin/clang` | 锁定基线构建的 `clang 23.0.0git` + `ld.lld` + `llvm-mc` | 由 [`scripts/bootstrap/20-build-llvm.sh`](scripts/bootstrap/20-build-llvm.sh) 从源码构建，仅作二进制差分 Oracle 与内核引导编译 |

锁定上游基线提交（固化于 [`config/components.lock`](config/components.lock) 与 [`config/upstream-repos.tsv`](config/upstream-repos.tsv)）：

```text
superproject  c7cb8d93edc7d32de17fa99165ee22ba53976260
compiler/llvm 3d79447f635b00feb68f5a6acaa2dae31dc43b7a
emulator/qemu bfd46ef40864cd3c0536c54722359e667babd8a1
lib/musl      d99ce8f4a333ce2bbb009062ee16b858c824298d
kernel/linux  1055a743f16eaebfc371e0aabec8c861ab44858f
lib/glibc     gitlink 34132ac798fb0f1bff7ddee112081bb8d1d9d9bd（子模块默认未初始化）
```

> 注意：上游超项目内 `docs/bringup/libc_status.md` 记载的旧 glibc pin `6dd1cee...` 属于过期文档记录；实际锁定基线以超项目 `git ls-tree HEAD lib/glibc` 的 `34132ac...` 为准。

### 1.2 LinxISA 软件栈现状

| 组件 | 事实 | 对 GNU 移植的含义 |
|---|---|---|
| ISA | v0.58.6，773 条 canonical forms；机器可读目录 `config/isa/linxisa-v0.58.json` | **opcode/编码/asm 模板可自动生成**，这是 binutils 移植的最大有利条件 |
| LLVM | 23.0.0git 公开仓库，含 `lib/Target/LinxISA`、`lld/ELF/Arch/LinxISA.cpp`、MC/AsmParser | 其编译输出作为语法、编码、重定位与 ABI 互操作的黑盒差分 Oracle |
| ELF | `EM_LINXISA = 233`，ELF64 LE；`elf64-linx`；reloc `R_LINX_*`（见附录） | BFD/readelf/objdump 需新增 |
| `.note.pto.isa` | LLVM MC **自动注入**每个目标文件；汇编输入不允许自定义；lld 校验并合并；内核 exec 与 glibc `ld.so` 都强制校验 | gas/ld 必须自动注入、校验、合并；版本必须全局一致（规范单记录 184B） |
| 寄存器 | 24 个 GPR：`zero, sp, a0-a7, ra, s0-s8, x0-x3`；另有 `t#1..t#4`/`u#1..u#4` 队列伪寄存器、32 个 tile 寄存器 | GCC 用 24 GPR；队列可完全不用 |
| 调用约定 | a0-a7 传参，a0/a1 返回，sp 16B 对齐，varargs 全部走栈，FP 参数也走整数寄存器，32 位值在寄存器中必须符号扩展（含 unsigned） | GCC 必须与公开 ABI 二进制行为严格一致，不能按“常规 RISC”想当然 |
| 浮点 | 平台 `CONFIG_FPU=n`；LLVM 把 f32/f64 放 GPR，并调用 `__muldf3`/`__adddf3`/`__divsf3` 等软浮点函数；规范 `long double` 16B | GCC 用 `-msoft-float` + libgcc `soft-fp` 即可，**不需要 FP 寄存器/FSU 指令** |
| 块结构 | 每个基本块 = header + body；分支/调用目标编码在 header；调用必须位于块尾；返回可用 `C.BSTART.STD RET` + `setc.tgt ra` + `C.BSTOP` | GCC 需要“块化”pass；已实证手工序言/`RET` 可行 |
| 系统调用 | `a7`=nr，`a0-a5`=args，`a0`=返回值（负 errno）；指令 `acrc 1` 后必须紧跟 `c.bstop`；再开新块 | libc 汇编负责；GCC 不直接发 syscall |
| musl | 上游 `arch/linx64` 可构建，静态/共享 smoke 通过（`MIT` 许可） | 仅在源码引导期（`--from-source`）构建至本地忽略目录 `vendor/musl/` 用于基线 `hello` 冒烟验证，不进入 LFS 目标系统或版本库 |
| glibc | 公开 fork 基于 **2.43**，pinned `34132ac`；`dl-prop.h` 仍期望 **0.58.3** | 与当前 LLVM/内核 0.58.6 **不一致**；LFS 需要迁移至 2.44 |
| 内核 | 6.18.8，`arch/linx` 源自类 RISC 架构移植；generic syscall 表；4K 页；默认 `CONFIG_LINX_INTC=y` 绕过 `do_basic_setup()` | 默认处于“bring-up lane”，不是发行版内核；LFS/systemd 需要内核毕业 |
| QEMU | system/user 均可用；`virt` 机器，virtio-mmio，UART，1GHz timebase | 可用于 LFS 镜像启动与 `qemu-user` 构建 |

### 1.3 LFS 13.1-systemd 要求

- 官方版本：LFS `13.1-systemd`（发布日期：`2026-09-01`）；官方源：<https://www.linuxfromscratch.org/lfs/>（本工程仅遵循其公开软件包选型与构建流程，不复制受 `CC-BY-NC-SA` 约束的书籍正文，详见 [`NOTICE`](NOTICE)）。
- 关键版本：binutils **2.47**、GCC **16.2.0**、glibc **2.44**、Linux **7.1.8**、systemd **261.2**。
- 章节结构：
  - 第 5 章：binutils pass1 → GCC pass1 → Linux API headers → glibc → libstdc++
  - 第 6 章：m4/ncurses/bash/coreutils/.../binutils pass2/GCC pass2
  - 第 7 章：chroot、挂载虚拟文件系统、创建目录/用户/配置与临时工具
  - 第 8 章：完整基本系统（含最终 GCC、systemd、dbus、shadow、iproute2、inetutils、OpenSSL 等）
  - 第 10 章：内核与引导镜像配置
- 第 5 章的“cross”在原书中是 `$LFS_TGT=$(uname -m)-lfs-linux-gnu` 的同架构伪交叉；对 `linx64` 我们改为真正的跨架构交叉：`build=x86_64-pc-linux-gnu`，`host/target=linx64-unknown-linux-gnu`。
- 第 5/6 章构建过程**不需要在宿主机直接运行目标程序**；第 7/8 章验证与目标程序执行借助静态 `qemu-user` + `binfmt_misc` 完成。这为“宿主机交叉构建 + 静态 `qemu-user` chroot”提供了清晰边界。
- LFS 13.1 使用 glibc 2.44；公开 Linx glibc fork 基于 2.43，需要提取 `sysdeps/linx*` overlay 变基到 2.44。
- LFS 13.1 使用 Linux 7.1.8；公开 Linx 内核基于 6.18.8。**不能用上游 7.1.8 替代**（无 `arch/linx`），应使用锁定提交的 Linx 6.18.8 内核，并将“内核版本偏差”记录为已知架构差异。
- LFS 的 GRUB 2.14 没有 `linx64` 平台支持；第一版跳过 GRUB，用 QEMU `-kernel vmlinux` + `root=/dev/vda` 直接启动。

### 1.4 宿主机环境通用基线

宿主机工具最低版本与必需命令清单统一由 [`config/components.lock`](config/components.lock) 的 `host` 段定义，不绑定特定个人机器或特定 Linux 发行版：

| 项 | 规范要求 | 备注 |
|---|---|---|
| 架构与系统 | Linux `x86_64` | 任意满足最低工具链版本的现代发行版均可复现 |
| 内存与磁盘 | 建议 `>= 16 GB` RAM，预留 `100–200 GB` 可用磁盘空间 | 内存 `< 16 GB` 的机器构建 GCC/LLVM 时建议显式设置 `JOBS=2` 防止链接 OOM |
| 核心构建工具 | `bash >= 4.4`、`gcc/g++ >= 12.0`、`binutils >= 2.40`、`make >= 4.3`、`python3 >= 3.10`、`cmake`、`ninja`、`meson`、`pkg-config` | 构建宿主交叉工具链、systemd/dbus 及 LLVM/QEMU 验证工具 |
| 基础与镜像工具 | `tar`、`gzip`、`bzip2`、`xz`、`zstd`、`patch`、`md5sum`、`sha256sum`、`mke2fs`、`debugfs`、`e2fsck`、`truncate`、`systemd-hwdb` | `bison`/`flex`/`bc`/`cpio` 按上游包需求配备；构建 QEMU 需宿主 `glib-2.0`、`pixman-1`、`zlib` 开发头 |
| 权限与命名空间 | 普通非特权用户即可完成全部依赖引导、工具链构建与 ext4 镜像打包 | `binfmt_misc + chroot` 优先走 `unshare -Ur -m` 无特权用户命名空间，或可选 `sudo` |
| 网络策略 | `make static-check` 及本地缓存构建默认完全离线（`ALLOW_NETWORK=0`） | 首次运行 `./bootstrap.sh` 需联网拉取时严格按 `config/external-sources.tsv` 与 `config/upstream-repos.tsv` 核验 SHA-256 / Commit |

### 1.5 三个必须提前处理的发现

**发现 A：`.note.pto.isa` 版本裂缝（P0）**

- 基线 clang 生成的对象：`encoding_abi=pto-isa-0.58.6-mode-function-v1`，hash `a757f2e5...`，release `0.58.6`。
- 内核 `fs/binfmt_elf.c` 中 `linx_pto_isa_identity` 也必须通过补丁（[`patches/kernel/0000-linx-pto-isa-0.58.6.patch`](patches/kernel/0000-linx-pto-isa-0.58.6.patch)）确保对齐到同一 `0.58.6` 字符串。
- 公开 pinned glibc `34132ac` 的 `sysdeps/linx/dl-prop.h` 仍要求 `0.58.3`（hash `8a48b80e...`）。
- 结果：用 0.58.6 工具链构建的动态 glibc 程序，其自身/依赖的 note 是 `0.58.6`，而旧 `dl-prop.h` 构建的 `ld.so` 只接受 `0.58.3`，会在进入构造函数前直接拒绝加载。
- 处理：将 glibc `dl-prop.h` 的 identity 字符串统一对齐至 `0.58.6`，并提供自动化 CI 检查（[`scripts/check-note-identity.py`](scripts/check-note-identity.py)）与 184B 规范化工具（[`scripts/normalize-pto-note.py`](scripts/normalize-pto-note.py)）；所有组件统一从 [`config/isa/linxisa-v0.58.json`](config/isa/linxisa-v0.58.json) 派生 note，禁止手写漂移。
- 额外事实：上游 glibc 浮动主干已演进到 **0.59.1**，说明该 note 会随 ISA 版本硬切换；**必须锁版本**，绝不能跟踪浮动 `master`/`main`。

**发现 B：内核 `CONFIG_LINX_INTC` 旁路（P0/P1）**

在公开上游 `LinxISA/linux`（锁定提交 `1055a743f16e`，许可证：`GPL-2.0-only`）的 `init/main.c` 中存在如下启动分支：

```c
/* Quoted from upstream LinxISA/linux (commit 1055a743f16e), kernel/init/main.c (GPL-2.0-only) */
#ifdef CONFIG_LINX_INTC
    /* Linx bring-up: bootstrap only the minimum userspace prerequisites
       here instead of waiting for the broad late initcall surface. */
    linx_bringup_init_userspace_io();
    linx_bringup_init_proc_sysfs();
    linx_bringup_init_storage();
    linx_populate_rootfs_now();
    linx_bringup_log_init_result("pipe_fs_init", linx_pipe_fs_init());
    linx_bringup_log_init_result("filelock_init", linx_filelock_init());
    linx_init_elf_binfmt();
    linx_init_script_binfmt();
#else
    do_basic_setup();
#endif
```

也就是说，基线内核启动**故意跳过**了绝大多数 `initcall`（驱动 probe、cgroups、epoll、inotify、net、udev 所需子系统等）。这对 busybox initramfs 验证够用，对 LFS/systemd **远远不够**。LFS 必须让内核关闭 `CONFIG_LINX_INTC` 走 `do_basic_setup()` 正常路径（不推荐手工扩写旁路初始化列表）。这是 LFS 全系统启动的首要阻塞项。

**发现 C：基线默认内核配置是 bring-up 配置**

基线默认 `.config` 中确认：

```text
CONFIG_EXT4_FS       NOT SET
CONFIG_CGROUPS       NOT SET
CONFIG_EPOLL         NOT SET
CONFIG_EVENTFD       NOT SET
CONFIG_TIMERFD       NOT SET
CONFIG_SIGNALFD      NOT SET
CONFIG_INOTIFY_USER  NOT SET
CONFIG_FANOTIFY      NOT SET
CONFIG_SECCOMP       NOT SET
CONFIG_VIRTIO_NET    NOT SET
CONFIG_HW_RANDOM     NOT SET
CONFIG_MODULES       NOT SET
CONFIG_SMP           NOT SET
CONFIG_FPU           NOT SET
CONFIG_LINX_INTC     = y
```

systemd 需要的 cgroup v2、epoll、eventfd、timerfd、signalfd、inotify、fanotify、netlink、devtmpfs、ext4 等大多缺失。内核虽然基于 6.18（generic 代码齐全），但需要专门定制 `linx_lfs_defconfig` 并逐项验证。

---

## 2. 目标、范围与验收

### 2.1 目标

1. 产出可在 `x86_64` Linux 上运行、以 `linx64-unknown-linux-gnu` 为目标的 GNU 交叉工具链：
   - binutils 2.47：`as`、`ld`、`ar`、`ranlib`、`nm`、`objdump`、`readelf`、`strip`、`objcopy`
   - GCC 16.2.0：C/C++ 前端 + `linx` 后端 + `libgcc`/`libstdc++`（及按需扩展 `libatomic`/`libgomp`）
   - glibc 2.44（Linx overlay port）：静态/动态、PIE、TLS、NPTL、`ld.so`
2. 工具链能自举：交叉 GCC 能编译目标架构的 binutils/GCC/glibc 自身，并将目标架构原生 GCC 工具链打包进可启动根镜像。
3. 以 LFS 13.1-systemd 为蓝本，构建可启动的 `linx64` LFS 系统：
   - 第 5/6 章交叉构建通过
   - 第 7/8 章在 `qemu-user` chroot 与交叉流水线中完成
   - QEMU `-kernel` 启动到 `systemd`，`root`/`linx` 交互式登录、基础网络工具与客户机原生编译器可用
4. 所有阶段可复现且开源合规：纯文本版本库、双模式源码/Release 引导、组件锁、标准头部补丁、日志、校验和、差分测试与路径中性打包。

### 2.2 非目标（第一版不做）

- vector/tile/SIMT/PTO 代码生成（GCC 只做标量；专用加速扩展不在本工程范围内）
- `linx32`/ILP32
- GRUB/U-Boot 移植（用 QEMU `-kernel` 直接启动）
- BLFS 图形/桌面、KVM 加速、微架构级性能优化
- GCC 全量上游测试套件 100% 通过、全部实验性优化与 sanitizer
- 直接向上游 FSF 提交合并；但补丁结构与许可证声明保持清晰、可审计、可上游化

### 2.3 验收定义（Definition of Done）

- `linx64-unknown-linux-gnu-gcc hello.c` → `qemu-linx64 ./a.out` 输出正确
- `linx64-unknown-linux-gnu-gcc` 能构建 glibc 2.44（静态与共享），并能交叉构建 binutils/GCC 自身
- LFS 第 5/6 章全部包构建成功；第 7/8 章核心系统包构建成功
- QEMU 镜像启动到 `systemd`，无内核 Oops，`systemctl is-system-running` 为 `running`
- 目标环境可用 `gcc`/`g++` 编译并运行 C/C++ 程序，`ldd`/C++ 异常/信号恢复正常（多线程原生 TLS 作为下一阶段演进项）
- 关键测试：引导等价性、ABI 双向互操作、差分汇编/链接、动态加载、PTO Note 规范化、chroot 回归、systemd 镜像启动与 `make static-check` 全绿

---

## 3. 架构约束与设计决策

### 3.1 块结构 ISA：GCC 必须“块化”

公开基线编译器生成的典型块结构汇编形态（`-O0/-O2`）：

```asm
f:
FENTRY  [ra ~ ra], sp!, 48
C.BSTART    DIRECT, .LBB0_1
    sdi a0, [sp, 32]
    ...
.LBB0_1:
C.BSTART    COND, .LBB0_4
    ...
    setc.ge u#1, t#1
HL.BSTART.STD   CALL, g@plt, ra=.LBB0_7
    ...
.LBB0_7:
C.BSTART    DIRECT, .LBB0_3
    ...
```

规律：

- 每个基本块以 header 开始：`C.BSTART.STD`（fallthrough）、`C.BSTART DIRECT/COND`（直接/条件分支）、`HL.BSTART.STD CALL`（调用）、`C.BSTART.STD RET/IND/ICALL`（返回/间接）。
- 分支/调用在**块尾**生效；header 中的目标在块开始时编码。
- 调用是块终止符：调用前必须切块，返回点是一个新的块（`ra=label`）。
- 条件分支的 `setc` 位于块体末尾；header 的 `COND` 消费该条件。
- 返回块需要 `C.BSTART.STD RET` + `setc.tgt ra` + **`C.BSTOP`**（QEMU 实测：缺 `C.BSTOP` 会触发 `SIGILL`）。
- 直接 GPR 目标合法：`add a0,a1,->a0`、`setc.eq a0,a1`、`ldi [sp,8],->a0` 都能汇编/执行；`t/u` 队列是可选的，GCC 可以完全不用。
- 手工序言/返回可行（实测）：

```asm
h:
C.BSTART.STD
    addi sp, -16, ->sp
    sdi  ra, [sp, 8]
    addi zero, 42, ->a0
    ldi  [sp, 8], ->ra
    addi sp, 16, ->sp
C.BSTART.STD RET
    setc.tgt ra
    c.bstop
```

因此 GCC 第一版**不需要** `FENTRY`/`FRET.STK`，可以用常规 prologue/epilogue + `RET` 块；后续再按需评估引入 `FENTRY`。

GCC 侧新增一个 **`linx-blockify`** pass（在 `final` 前）：

1. 在每个基本块起始插入 header 伪指令（volatile unspec，防止被调度移动），并对超长顺序基本块按固定指令阈值（16 条指令）做传输块（TB）回退头分裂。
2. 在调用处切块：调用成为块尾，返回标签成为下一块；header 写 `CALL callee, ra=retlabel`（或融合调用形式）。
3. 条件分支：把 `cbranch` 展开成 `setc.<cond>` + 普通 jump；块化时展开为 `[BSTART COND target][setc.*][C.BSTART.STD fallthrough]`。
4. 无条件跳转 → `DIRECT` header；返回 → `RET` header + `setc.tgt ra` + `C.BSTOP`；间接跳转/调用 → `IND`/`ICALL` + `setc.tgt` + `C.BSTOP`。
5. 保留 GCC 的 CFG/regalloc 数据流不变；header 只是发射编码层的结构重组。

### 3.2 ABI 细节（必须与公开二进制契约完全一致）

| 项 | 规则 |
|---|---|
| GPR | 24 个：r0=zero，r1=sp，r2-r9=a0-a7，r10=ra，r11-r19=s0-s8，r20-r23=x0-x3 |
| 参数 | 前 8 个整型/指针走 a0-a7；溢出走栈，8B 槽/8B 对齐 |
| 返回 | a0/a1；聚合类型统一走 `sret` 隐藏指针（`a0`） |
| 浮点 | **软浮点**；f32/f64 放 GPR；FP 参数也走整数寄存器；varargs 全部走栈 |
| 小整数 | i1/i8/i16/i32 在 linx64 提升为 i64；**32 位值（含 unsigned）在寄存器中符号扩展** |
| 栈 | 向下增长，sp 始终 16B 对齐；无 red zone |
| callee-saved | `ra` + `s0-s8`；`x0-x3` 为 caller-saved scratch |
| 结构体 | 与基线 `CC_Linx64` 二进制调用约定严格对齐（全部聚合按隐式引用 `byval` 传参、`sret` 返回，通过双向混链测试验证，不直接复制跨许可证代码）；禁止“按 RISC-V 猜” |
| TLS | 无 TP GPR；TP 是 SSR index `0x0000`，通过 `ssrget/ssrset` 访问；GCC 的 TLS pattern 需要专门定制 |
| 变参 | `va_list` = `void *`；变参函数的**整个参数表（含具名固定参数）均在栈上按自然对齐槽位分配**（32 位 4B、64 位 8B），`va_start` 指向最后一个具名参数槽之后 |
| long double | 规范目标为 16B（TFmode，libgcc soft-fp）；引导期暂等同 64 位 `double`（DFmode）过渡 |

**GCC 移植的第一原则：ABI 以实际验证的二进制契约与 Linux UAPI 为准，不以早期散文草稿为准。** 例：早期散文曾将 `r11` 记作 `fp/s0`，但基线编译器实际用 `r18 (s8)` 作 frame pointer；GCC 不需要 frame pointer 时不要固定占用 `r18`；需要稳定帧指针（如 `alloca`、EH return）时统一使用 `r18 (s8)`。详尽约定见 [`docs/psabi/linx64-elf-abi.md`](docs/psabi/linx64-elf-abi.md)。

### 3.3 软浮点

- 平台 `CONFIG_FPU=n`；基线对所有 f32/f64 运算生成 `__muldf3`/`__adddf3`/`__divsf3` 等软浮点调用。
- GCC 用 `-msoft-float`，`SFmode`/`DFmode`（及后续 `TFmode`）均驻留 GPR；libgcc 的 `soft-fp` 提供对应软浮点算术与类型转换符号。
- 这是**架构级简化**：不需要 FP 寄存器分配、不需要 FSU 指令、不需要独立 FP 调用约定。
- 代价：glibc 数学库吞吐性能较低；对 LFS 系统构建与验证完全可接受。

### 3.4 系统调用

- `a7`=syscall number，`a0-a5`=args，`a0`=返回值（负 errno）。
- 强制指令序列：`acrc 1` 后必须紧跟 `c.bstop`，然后新开 `C.BSTART` 块。
- 只有 libc 汇编桩需要直接书写该序列；GCC 生成的 C 代码通过 libc 的 `syscall()`/wrapper 进入。
- 内核使用 generic syscall 表；`clone3`、`futex`、`epoll` 等编号与 asm-generic（RISC-V 形状）一致。

### 3.5 ELF、note 与重定位

- `EM_LINXISA=233`（`0xE9`）；ELF64 LE；`elf64-linx`。
- `.note.pto.isa` 是**强制**的：
  - 基线汇编器在生成每个 `.o` 时自动插入；
  - 汇编输入不允许自定义（否则报错拒绝）；
  - 链接器校验每个输入对象，合并为一个 note，并检查 ABI/hash/release；
  - 内核 `exec` 检查主程序；glibc `ld.so` 检查主程序、每个 `DT_NEEDED`、每个 `dlopen`；
  - 缺失/冲突/错误版本 → 拒绝执行。
- GNU `as`/`ld` 必须：
  - `gas` 在输出对象时自动注入 note（内容从 [`config/isa/linxisa-v0.58.json`](config/isa/linxisa-v0.58.json) 派生生成）；
  - `gas` 拒绝用户源码手写 `.section .note.pto.isa`；
  - `ld` 校验每个输入对象，合并为单条规范化 184B note（允许输入重复但必须一致），放进前 4 KiB 窗口内的 `PT_NOTE`；
  - 在默认链接脚本布局中保留 `.note.pto.isa`。
- 重定位：`R_LINX_*` 列表见附录 §13.3；按编码规范独立实现 BFD 重定位求解，并用 LLD 输出做黑盒差分对照。
- 为降低风险，第一版 `gas`/`ld` **不做 relaxation**：GCC 直接发长形式（`B25`/`J22`/`HL_BSTART30`），避免 17-bit/12-bit 范围溢出问题；relaxation 作为性能优化后置。

### 3.6 TLS

- 内核没有 `ARCH_SET_FS`/`set_thread_area`；TP 是 SSR `0x0000`，通过 `ssrget`/`ssrset` 访问。
- glibc 的 `thread_pointer.h` 已经使用 `ssrget`。
- GCC 演进设计：
  - 引导期先采用与基线一致的单线程全局降级语义（去掉 TLS 模型并将 `.tdata`/`.tbss` 映射至 `.data`/`.bss`），打通单线程交叉工具、glibc 与 `systemd` 核心服务运行；
  - 完备期实现 `TARGET_HAVE_TLS`、`ssrget` 线程指针提取、`local-exec`/`initial-exec`/`general-dynamic`（`__tls_get_addr`）及 `__builtin_thread_pointer`，满足多线程并发读写 `__thread` / `thread_local` 变量需求。

### 3.7 组件锁与版本策略

仓库维护 [`config/components.lock`](config/components.lock) 作为版本、提交与策略的单一事实来源（SSOT）：

```yaml
policy:
  project_version: "V0.7.0"
  version: "V0.7.0"
  workspace_only: true
  upstream_lock: "config/upstream-repos.tsv"
  gnu_source: "vendor/lfs13.1sd/"
  linx_baseline: "vendor/"
  tmp_root: "tmp/"
  path_neutral_release: true
isa:
  release: "0.58.6"
  abi: "pto-isa-0.58.6-mode-function-v1"
  source_catalog: "config/isa/linxisa-v0.58.json"
baseline:
  superproject: "c7cb8d93edc7d32de17fa99165ee22ba53976260"
  llvm: "3d79447f635b00feb68f5a6acaa2dae31dc43b7a"
  qemu: "bfd46ef40864cd3c0536c54722359e667babd8a1"
  linux: "1055a743f16eaebfc371e0aabec8c861ab44858f"
  musl: "d99ce8f4a333ce2bbb009062ee16b858c824298d"
  glibc: "34132ac798fb0f1bff7ddee112081bb8d1d9d9bd"
gnu:
  binutils: "2.47"
  gcc: "16.2.0"
  glibc_lfs: "2.44"
lfs:
  version: "13.1-systemd"
```

规则：

- 不跟踪任何上游组件的浮动 `master`/`main`。
- note identity（ABI 字符串、projection hash、release）由仓内纯文本 ISA JSON 统一生成，禁止手写。
- CI 与本地门禁检查：ISA 目录定义 == 内核补丁后常量 == glibc `dl-prop.h` == `gas`/`ld` 生成值。
- 每次 ISA 版本升级（如 `0.58.6` → 后续版本）必须原子化同步所有组件锁与补丁，否则动态链接必然失败。

---

## 4. 总体路线

### 4.1 双轨策略

| 轨道 | 角色 | 产出与边界 |
|---|---|---|
| **Oracle / Bootstrap 轨** | 锁定提交从源码构建的 LLVM/LLD/QEMU | 汇编语法、机器码编码、ABI 互操作与运行时的黑盒对照基准；内核构建工具 |
| **GNU 交付轨** | 基于 `vendor/lfs13.1sd/` 新增补丁的 binutils 2.47 / GCC 16.2.0 / glibc 2.44 | 最终 GNU 工具链与 LFS 系统构建主力 |

关键：**不要把 LLVM 包装成伪 GNU 工具链交付**。LLVM 只用于黑盒差分对照和内核引导；最终 LFS 的 binutils/GCC/glibc 必须是纯正的 GNU 独立实现。

### 4.2 工作流轨道（可并行推进）

- **A. binutils 轨**：ELF/BFD/gas/ld/opcodes/note/reloc；与 LLVM MC 及 lld 输出做二进制差分。
- **B. GCC 轨**：最小标量后端 → `linx-blockify` 块化 → ABI → PIE/TLS → `libgcc`/`libstdc++`（含 DWARF EH）→ 优化/自举。
- **C. libc 与运行库轨**：glibc 2.43→2.44 `sysdeps/linx` rebase + GCC 构建 + 静态/共享动态链接 + 第 8 章系统基础库适配。
- **D. 内核/模拟器使能轨**：`CONFIG_LINX_INTC` 毕业、`linx_lfs_defconfig`、32 位负返回符号扩展修复、QEMU user sigtramp 与零大小 TB 修复、systemd 全系统启动。
- **E. LFS 自动化流水线与合规轨**：双模式纯源码/Release 依赖引导、第 5/6 章交叉构建、无特权 `qemu-user` chroot、第 7/8/10 章、路径中性发布与 CI 门禁。

模块化协作职责划分：

- 角色组 A：binutils + 汇编/动态链接/ELF 契约（轨道 A）
- 角色组 B：GCC 后端 + 块化遍 + ABI/`libgcc`/`libstdc++`（轨道 B）
- 角色组 C：内核毕业 + glibc/LFS 流水线集成 + 合规门禁（轨道 C/D/E）
- 交叉评审：ABI、重定位与 `.note.pto.isa` 由 A/B/C 共同通过自动化回归把关。

### 4.3 阶段与里程碑

| 阶段 | 前置依赖 | 主要工作 | 出口条件（Exit Criteria） |
|---|---|---|---|
| **P0 基线冻结** | 无 | 组件锁、双模式纯源码/Release 依赖引导、note 修补与校验脚本、psABI 初稿、静态 `qemu-user`、离线静态合规门禁 | `make static-check` 全绿；note 一致；`./bootstrap.sh` 与静态 `qemu-user` 验证通过 |
| **P1 binutils 最小可用与动态链接** | P0 | ELF/BFD/gas/ld 骨架；ISA JSON 生成 opcode；汇编 C/内核语料；实现 24B GPR PLT/GOT/PIE | `gas` 编码与 `llvm-mc` 逐字节一致；`ld` 静态与动态产物可在 QEMU 运行 |
| **P2 GCC 最小标量后端** | P0, P1 | 后端骨架、ABI、`linx-blockify` 块化、整数/内存/分支/调用/变参、软浮点 `libgcc`、原子 CAS | GCC 编译 C 测试集通过；与 Clang 双向混链 ABI 互操作通过 |
| **P3 glibc 2.44 与运行库** | P1, P2 | `sysdeps/linx` rebase 到 glibc 2.44；用 GNU 工具链构建静态与共享 glibc；PIE/动态加载器/chroot | 静态、动态、PIE hello 在 `qemu-linx64 -L` 与 `binfmt_misc + chroot` 下均运行通过 |
| **P4 LFS 第 5/6 章** | P2, P3 | 脚本化交叉构建第 5 章（pass1/headers/glibc/libstdc++）与第 6 章（基础工具 + binutils/GCC pass2） | 第 5/6 章全部阶段幂等通过；交叉 GCC 成功编译出目标架构 binutils 与 GCC |
| **P5 LFS 第 7/8/10 章 + 内核毕业** | P4 | 内核 `CONFIG_LINX_INTC=n` 毕业与 `linx_lfs_defconfig`；构建第 7/8 章核心系统与 `systemd`；打包集成原生 GCC 的 ext4 镜像 | QEMU `-kernel` 挂载 ext4 根镜像无 Oops 启动到 `systemd` 多用户登录态（`is-system-running=running`） |
| **P6 完备化与原生自举** | P4, P5 | C++ 跨帧异常/RTTI、完整多线程 TLS、跳转表、128 位 `long double`、目标机三阶段原生自举、DejaGnu 套件与路径中性发布 | C++ EH、多线程 TLS、三阶段原生自举与 `scripts/make-release.sh` 路径审计全部通过 |

### 4.4 备选路线与取舍

| 方案 | 优点 | 缺点与合规风险 | 结论 |
|---|---|---|---|
| **A. 基于公开规范净室移植 binutils + GCC + glibc** | 完全自主可控、许可证清晰、可公开复现、具备上游化结构 | 块化后端与动态链接调试工作量大 | **推荐主路线** |
| **B. GCC + 用 LLVM 的 `as`/`ld` 包装** | 早期可快速验证 `cc1` 输出 | 不是 GNU 工具链；LFS 的 binutils pass1/pass2 仍需真实 GNU 实现；包装器对 GNU as 伪指令不完整 | 仅可作为极早期调试辅助，**绝不作为交付** |
| **C. 依赖非公开或受限第三方编译器代码** | 表面可减少前期探索 | **破坏开源净室（Clean-Room）状态**，依赖非公开权限，存在严重著作权/许可证污染风险且不可公开复现 | **严格禁止**（全程仅依据公开 ISA JSON、UAPI 与开源基线推进） |
| **D. 先做 LFS、后补工具链** | 快速看到演示系统 | 没有 GCC/binutils 无法开展真正的 LFS 构建，会退化为“LLVM 系统镜像” | **不推荐** |
| **E. 用 musl 替代 glibc 做 LFS** | 移植体积小 | 不符合 LFS 13.1-systemd（强依赖 glibc 特性），系统软件栈偏差过大 | **不作为交付路线** |

---

## 5. binutils 2.47 移植方案

### 5.1 目标与范围

- 交叉工具链：`--target=linx64-unknown-linux-gnu`，运行于 `x86_64` Linux。
- 组件：`gas`、`ld`、`bfd`、`opcodes`、`include/elf`、`binutils` 工具（`objdump`/`readelf`/`nm`/`ar`/`strip`/`objcopy`）。
- 第一版覆盖 GCC/内核/LFS 所需：标量整数、块 header、load/store、分支、调用、SSR、原子、note、PLT/GOT/PIE/COPY/TLS 重定位；vector/tile 指令可后置。
- `gprofng` 关闭（LFS 标准配置同样指定 `--enable-gprofng=no`）。

### 5.2 目标三元组与配置

- `config.sub` 增加 `linx64`（以及 `linx32` 预留）；OS `linux`；vendor 任意（兼容 `unknown` 与 `lfs`）。
- `bfd/config.bfd` 增加 `linx64-*-linux*` → `linx_elf64_vec`（`elf64-linx`）。
- `ld/configure.tgt` 增加 `linx64-*-linux*` → `elf64linx` emulation。
- `include/elf/common.h`：`EM_LINXISA 233`。
- `include/elf/linx.h`：`R_LINX_*`、`EF_LINX_*`（若有）、note 常量。
- `opcodes/`：新增 `linx-opc.c/h`、`linx-dis.c`。
- `gas/config/tc-linx.c/h`：新目标汇编器实现。
- `ld/emulparams/elf64linx.sh`（及必要的模板配置）。
- `bfd/elf64-linx.c`、`bfd/cpu-linx.c`（参考 BFD 标准 64 位 ELF 后端接口规范独立编写）。
- `binutils/readelf.c`、`objdump.c` 等增加 `EM_LINXISA` 机器名与 `R_LINX_*` 重定位显示。

### 5.3 从 ISA JSON 自动生成 opcode

仓内 [`config/isa/linxisa-v0.58.json`](config/isa/linxisa-v0.58.json) 每条指令包含：

- `mnemonic`、`asm` 模板（如 `add SrcL, SrcR<{...}><<<shamt>, ->{t, u, Rd}`）
- `encoding`：`mask`/`match`/`pattern`、字段名、bit 位置、位宽
- `parts`：分段编码字段（split fields）
- `accepted_assembly_mnemonics`
- `exact_relocations`、`operand_roles`、`note`
- `length_bits`（16/32/48/64）

生成器 [`tools/gen_linx_binutils.py`](tools/gen_linx_binutils.py)（配合 [`tools/gen_linx_isa.py`](tools/gen_linx_isa.py)）输出：

- `opcodes/linx-opc.c` 与 `include/opcode/linx.h`：全量 773 form 的 `{mnemonic, mask, match, fields, length}` 反汇编表与 212 form 汇编子集表
- `gas/config/linx-note.h`：note identity 字符串（从 JSON 的 release/hash 派生）

解析器需要支持的操作数类别（从 `asm` 模板归纳）：

- GPR（`a0`、`s0`、`sp`、`zero`、`x0`…）
- 队列（`t#1`、`u#2`、`->t`、`->u`；注意行内 `#` 属于队列语法，因此行首 `#` 为注释、行内注释统一支持 `//`）
- 立即数（有符号/无符号，12/15/20/25/32 位、分段立即数及访存宽度自动缩放）
- 内存 `[base, imm]`、`[base, index<<shift]`
- 标签/符号（branch/call target、`%tpcrel_hi`/`%tpcrel_lo`、`@got`）
- 特殊操作数：`ra=` 返回标签、`[ra ~ sN]` FENTRY/FRET 寄存器范围、原子 `.aq`/`.rl`/`.aqrl` 后缀等
- 伪指令：`li`、`la`、`mv`、`nop`、`ret`（及按需扩展 `call`、`beqz`/`bnez` 等）

**关键**：`gas` 的语法必须与内核/glibc `.S` 源码及 GCC 后端输出完全兼容，通过与 `llvm-mc`/`clang -c` 的编码差分测试验证逐字节一致性。

### 5.4 note 注入与校验

- `gas` 在 `tc-linx.c` 的对象输出钩子中：
  - 若用户汇编源码手工定义了 `.note.pto.isa` → 直接报错拒绝；
  - 否则自动创建 `.note.pto.isa`（`SHT_NOTE`、`SHF_ALLOC`、4 字节对齐），内容来自 `linx-note.h`（184 字节单记录）；
  - 在 `bfd` 中提供 note 的校验与合并逻辑。
- `ld`：
  - 输入对象缺 note 或多个输入对象 note 内容不一致 → 拒绝或报警；
  - 输出只保留唯一合并后的 184B `.note.pto.isa`，放入 `PT_NOTE`；
  - 默认链接脚本保留 `.note.pto.isa`，并可通过 [`scripts/normalize-pto-note.py`](scripts/normalize-pto-note.py) 对历史或混链产物执行幂等去重校验。
- 测试：用 clang 生成的对象、`gas` 生成的对象、两者混合链接检查 note，并用内核/glibc 的 note 检查路径做端到端验证。

### 5.5 BFD / ld 细节

- ELF64 LE，`e_machine=233`，`e_flags=0`。
- 重定位：覆盖 GCC、glibc 与内核用到的核心集合：
  - 分支/调用：`R_LINX_B12_PCREL`、`CBSTART12_PCREL`、`B17_PCREL`、`B25_PCREL`、`J22_PCREL`、`HL_BSTART30_PCREL`、`B17_PLT`
  - 地址：`R_LINX_PCREL_HI20`/`LO12`（注意 `LO12` 必须以配对的 `HI20` 指令地址为 PC 基准）、`GOT_HI20`/`GOT_LO12`、`PCR17_LOAD/STORE`、`HL_PCR29_LOAD/STORE`
  - 返回：`CSETRET5_PCREL`、`SETRET20_PCREL`、`HL_SETRET32_PCREL`
  - 动态：`RELATIVE`、`64`、`32`、`JUMP_SLOT`、`GLOB_DAT`、`COPY`、`IRELATIVE`
  - TLS：`TLS_DTPMOD64`、`TLS_DTPREL64`、`TLS_TPREL64`、`TLSDESC`
- **PLT 设计**：实测表明在 `qemu-linx64` 中通过 `CALL` 进入 `BSTART.STD IND` 块会清零块内 `T/U` 队列，因此 GNU `ld` 不使用队列寄存器，而是采用 **24 字节 GPR（`x0`）非惰性绑定（`-z now` 语义）PLT 表项**（`BSTART.STD IND` + `addtpc`/`addi` 取 `.got.plt` 槽 + `ldi [x0,0]->x0` + `setc.tgt x0` + `BSTOP`），详见 [`docs/binutils-port-notes.md`](docs/binutils-port-notes.md)。
- 默认链接脚本：支持 `-static`、`-pie`、`-shared`、RELRO、`--eh-frame-hdr`、`--hash-style=gnu`、动态解释器 `/lib/ld-linux-linx64.so.1`，且 `.rela.plt` 与 `.rela.dyn` 分离（`dtrel_excludes_plt=1`）。
- 第一版**不做 relaxation**：GCC 直接发射长偏移形式；relaxation 作为后续优化项。
- `ld -V` 显示 `elf64linx`；`as --version` 显示 `linx64-unknown-linux-gnu`。

### 5.6 测试

1. **编码差分**：C 编译语料与汇编语料（`tests/corpus/*.{c,S}`）逐条对比 `clang`/`llvm-mc` 与 `gas` 的 `.text` 字节及重定位。
2. **反汇编渲染差分**：比较 `objdump -d` 与 `llvm-objdump -d` 的指令与操作数打印。
3. **跨链接器互操作**：同一目标文件组验证 `GNU as + GNU ld`、`GNU as + lld`、`clang + GNU ld` 三种组合并在 `qemu-linx64` 下运行。
4. **动态链接与 ELF64 自解析验证**：验证 `-shared`、`-pie`、`@got`、同段 `.quad` 数据重定位、`COPY` 重定位，并以 [`tests/myrelf.c`](tests/myrelf.c) 验证 PIE / no-PIE / static 三态 ELF64 自解析（[`tests/test-myrelf.sh`](tests/test-myrelf.sh)）。
5. **自动化回归**：固化为 [`tests/test-binutils.sh`](tests/test-binutils.sh)（`make binutils-test`）与 `make elf-test`。

### 5.7 里程碑

- **B1**：`gas` 能汇编标量 C 函数与内核 `.S` 语料；`objdump` 反汇编一致。
- **B2**：`ld` 能链接静态程序并在 `qemu-linx64` 运行。
- **B3**：动态链接/24B PLT/GOT/PIE/`COPY` 通过；glibc `ld.so` 能加载 GNU `ld` 产物。
- **B4**：交叉 GCC 构建的目标架构 `binutils-pass2` 通过（LFS 第 6 章集成）。

---

## 6. GCC 16.2.0 移植方案

### 6.1 范围

- 目标：`linx64-unknown-linux-gnu`，LP64，24 GPR，软浮点，无 vector/tile。
- 语言：C 与 C++（`--enable-languages=c,c++`），支撑 LFS 13.1 全流程。
- 支持静态链接、`-fPIC`/`-shared` 与 `-fPIE -pie`。
- 支持基于 DWARF CFI 与 `_dl_find_object` 的 C++ 跨帧异常展开（EH）与 RTTI。

### 6.2 后端骨架

通过补丁（[`patches/gcc/0001-linx-skeleton.patch`](patches/gcc/0001-linx-skeleton.patch) 与 [`patches/gcc/0002-linx-lib-spec-shared-lc.patch`](patches/gcc/0002-linx-lib-spec-shared-lc.patch)）在 `gcc/config/linx/` 与 `libgcc/config/linx/` 新增目标支持：

```text
gcc/config.gcc                    # 目标注册
gcc/config/linx/linx.h            # 宏：寄存器、栈、ABI、对齐、DWARF
gcc/config/linx/linx.cc           # target hooks、地址合法化、打印、TLS/符号处理
gcc/config/linx/linx-blockify.cc  # 发射前块结构重组 pass
gcc/config/linx/linx.md           # 机器描述（ALU/访存/分支/调用/原子）
gcc/config/linx/linx.opt          # -march/-mabi/-mcmodel/-msoft-float 等
gcc/config/linx/linux.h           # Linux ELF 动态加载器与 spec 规则
gcc/config/linx/t-linx            # Makefile 片段
libgcc/config.host                # libgcc 目标注册
libgcc/config/linx/               # sfp-machine.h 软浮点与运行时配置
```

### 6.3 ABI 实现

- 核心宏：`BITS_PER_WORD=64`、`UNITS_PER_WORD=8`、`POINTER_SIZE=64`、`PARM_BOUNDARY=32`（配合 `TARGET_FUNCTION_ARG_BOUNDARY` 对 8B 类型动态返回 64 以精确匹配变参栈槽）、`STACK_BOUNDARY=128`、`BIGGEST_ALIGNMENT=128`。
- 寄存器类：
  - `GENERAL_REGS`（可分配的 `r2-r9`、`r11-r19`、`r20-r23`；`r0`/`r1`/`r10` 固定）；
  - `SI/DI` 模式；`SF/DF`（及后续 `TF`）均驻留 GPR（软浮点）；
  - 不使用 `t/u` 队列（第一版）。
- 调用约定 hooks：
  - `TARGET_FUNCTION_ARG`、`TARGET_FUNCTION_ARG_ADVANCE`、`TARGET_FUNCTION_VALUE`、`TARGET_PASS_BY_REFERENCE`（对所有聚合类型返回真，`callee_copies = false`）、`TARGET_RETURN_IN_MEMORY`（对所有聚合类型返回真，走 `a0` `sret`）、`TARGET_SETUP_INCOMING_VARARGS`；
  - 32 位值符号扩展：`PROMOTE_MODE` / `TARGET_PROMOTE_FUNCTION_MODE` 全量提升至 `DImode` 并确保 32 位运算结果符号扩展；
  - `va_list` = `void *`；变参函数在 `CUMULATIVE_ARGS` 中标记 `variadic`，令 `FUNCTION_ARG` 全部返回空（整表走栈）。
- 帧：`STACK_GROWS_DOWNWARD`、`FRAME_GROWS_DOWNWARD`；无 red zone；16B 对齐；需帧指针时消除至 `s8`（`r18`）。
- 返回地址：`ra` (`r10`)；`RETURN_ADDR_RTX`；`DWARF_FRAME_RETURN_COLUMN = 10`。

### 6.4 块化 pass（`linx_blockify`）

放在 `final` 前（寄存器分配与 `bbro` 之后），步骤：

1. **切块与超长块分裂**：遍历 `CALL_INSN`，把调用之后的指令切到新 BB；调用成为原 BB 尾部，新 BB 首指令前插入返回块 header。同时对超过单块安全指令数（16 条指令）的顺序块插入回退块头（保证不拆散 `ADDTPC + ADDI` 地址对）。
2. **header 判定**：
   - 条件跳转：原 BB 尾部是 `jump_insn`，目标 `LABEL_REF`；header 写 `COND target`；确保 `setc` 位于块体最后并消除旧 jump。
   - 无条件跳转：header `DIRECT target`；消除旧 jump（或在函数/段尾复杂跳转末尾补 `c.bstop`）。
   - 调用：header `CALL target, ra=retlabel`（或融合调用指令）。
   - 返回：header `RET`；在块尾确保 `setc.tgt ra` + `C.BSTOP`。
   - 间接跳转/调用：header `IND`/`ICALL` + `setc.tgt reg` + `C.BSTOP`。
   - fallthrough：header `STD`。
3. **插入方式**：在 BB 首插入 volatile `unspec`（目标/返回标签为 `LABEL_REF`），`final` 打印为 `C.BSTART ...`；确保不会被重排或删除。
4. **首块与序言**：函数入口第一块统一由机器重组注入 `C.BSTART.STD`（规避 shrink-wrapping 产生无头入口）；手工序言（`addi sp, -N`、保存 `ra`/`s*`）放在 header 之后；返回块为 `RET` + `setc.tgt ra` + `C.BSTOP`。
5. **不变量**：
   - 每个有效指令段必处于合法块头保护之下；
   - 每条 `CALL` 后必开启新块（返回点）；
   - 每个 `RET`/`IND`/`ICALL` 块必以 `C.BSTOP` 结束；
   - `setc` 是条件块的最后一条非 header 指令；
   - `ASM_COMMENT_START` 设为 `" //"`，避免输出行内 `#` 与队列寄存器语法冲突。

已用 QEMU 验证的最小样例（纳入回归）：

```asm
_start:
C.BSTART.STD
    addi zero, 0, ->a0
C.BSTART COND, .Ltrue
    setc.eq a0, zero
C.BSTART.STD
    addi zero, 7, ->a0
C.BSTART DIRECT, .Lexit
.Ltrue:
C.BSTART.STD
    addi zero, 42, ->a0
.Lexit:
C.BSTART.STD
    addi zero, 93, ->a7
    acrc 1
    c.bstop
```

### 6.5 代码生成

第一版指令集（标量）：

- ALU：`add/sub/and/or/xor/sll/srl/sra/cmp/setc/mul/div/rem` 及立即数版本；
- 内存：`ldi/sdi/lwi/swi/lhi/shi/lbi/sbi` + 无符号扩展加载；
- 常量：`addi`/`subi`、`lui`（高 20 位，右移 12 位打印）+ `addi`、`hl.lui`（高 32 位）；
- 比较：`setc.{eq,ne,lt,le,gt,ge,ltu,leu,gtu,geu}`；
- 控制：块 header、`setc.tgt`、`C.BSTOP`（跳转表完备化前配合 `CC1_SPEC` 默认 `-fno-jump-tables` 将 `switch` 降级为比较树）；
- 系统：`ssrget/ssrset`（TP/CSR）、`fence`、`nop`；
- 原子：原生 `cas{b,h,w,d}.aqrl` 内联原子模式；
- 调用与返回：直接调用块、间接 `ICALL` 块、`RET` 块 + `setc.tgt ra` + `C.BSTOP`；
- 序言/尾声：常规 `addi sp` + `sdi/ldi`（第一版）；`FENTRY`/`FRET` 后置。

地址模式与 PIC/PIE：

- 栈与基址偏移：`[base, imm]`（超出范围时拆分为基址算术）；
- PC 相对符号：`addtpc %tpcrel_hi(sym)` + `addi %tpcrel_lo(1b)`；
- PIC/PIE 全局符号：通过 `@got`（`R_LINX_GOT_HI20`/`GOT_LO12`）加载 GOT 槽（动态可执行文件同时支持默认、`-fPIE -pie` 与 `-no-pie` 模式）。

### 6.6 libgcc / libstdc++ / C++ 异常

- `libgcc`：
  - `libgcc/config/linx/sfp-machine.h` + `t-softfp-sfdf`（后续扩展 `tf`）；
  - 整数辅助例程（`__multi3`/`__divti3` 等）；
  - DWARF2 unwinder：配置 `DWARF_FRAME_RETURN_COLUMN = 10`、`EH_RETURN_DATA_REGNO`（`a0`/`a1`）及栈调整寄存器（`a2`）；在 glibc 头文件就位后去除 `-Dinhibit_libc` 重建 unwinder，启用 `_dl_find_object` 动态/静态统一查表展开。
- CFI：
  - GCC 生成 `.eh_frame`；`gas` 处理 `.cfi_startproc`/`.cfi_def_cfa`/`.cfi_offset` 等标准伪指令；
  - DWARF 寄存器号：`r0-r23 = 0-23`；`ra=10`；`sp=1`；帧指针需要时为 `s8=18`。
- `libstdc++`：
  - 构建完整的启用异常与 RTTI 的静态及共享 `libstdc++`/`libsupc++`。
- 测试（[`tests/test-cxx-eh.sh`](tests/test-cxx-eh.sh)）：
  - `-O0`/`-O2`/`-Os` 下验证 `throw/catch`、landing pad `sp` 恢复、局部变量保持、RAII 析构清理、嵌套 `try`、跨帧异常传播与 `rethrow`，以及 STL 容器/虚函数/全局构造（[`examples/cxx_eh.cpp`](examples/cxx_eh.cpp)）。

### 6.7 驱动与构建

- `config.gcc`：`linx64-*-linux*` → `linx` CPU，Linux ELF OS。
- 驱动 spec：
  - 默认 `-march=linx64 -mabi=lp64 -msoft-float`（附 `-fno-jump-tables`）；
  - `LINK_SPEC`：`-melf64linx`，动态链接器路径 `/lib/ld-linux-linx64.so.1`；`-shared` 下自动链接 `-lc`（[`patches/gcc/0002-linx-lib-spec-shared-lc.patch`](patches/gcc/0002-linx-lib-spec-shared-lc.patch)）；
  - `STARTFILE_SPEC`/`ENDFILE_SPEC`：`crt1.o`/`Scrt1.o`、`crti.o`、`crtbegin*.o`、`crtend*.o`、`crtn.o`；
- 多库：`--disable-multilib`。
- 构建宿主：使用宿主机标准 GCC（`>= 12.0`）按 LFS 同构方式构建交叉编译器。

### 6.8 测试与差分

- **端到端单元套件**：[`tests/test-gcc-cc1.sh`](tests/test-gcc-cc1.sh) 覆盖 `-O0/-O1/-O2` 下常量折叠、算术、分支、循环、全局/只读数组、32 位大常数、9 参数栈溢出、`switch`、结构体、函数指针、递归、冒泡排序、计算跳转与标签地址；
- **ABI 双向互操作**：Clang 编译被调方 + GCC 编译调用方，以及 GCC 编译被调方 + Clang 编译调用方，重点覆盖结构体 `byval`/`sret` 与变参栈槽；
- **自举检验**：LFS 第 6 章用交叉 GCC 编译构建目标架构 `binutils-pass2` 与 `gcc-pass2` 并封装入根镜像；最终阶段在 QEMU 全系统内做三阶段原生自举与 DejaGnu `gcc.dg` 回归。

### 6.9 里程碑

- **G1**：`int add(int,int)` 编译 → `gas` 汇编 → `ld` 链接 → `qemu-linx64` 运行闭环。
- **G2**：整数/内存/分支/调用/循环/结构体/变参/计算跳转测试通过，且与 Clang 双向混链通过。
- **G3**：软浮点 + `libgcc` + 原生原子 CAS 通过。
- **G4**：用交叉 GCC 成功构建静态 glibc 2.44 并运行静态 C 程序。
- **G5**：PIC/PIE 代码生成 + 共享 glibc 2.44 + 动态链接器闭环。
- **G6**：C++ 前端、`libstdc++` 与 DWARF 跨帧异常展开闭环。
- **G7**：交叉编译产出目标架构 `binutils-pass2` 与 `gcc-pass2`（LFS 第 6 章）并集成入可启动镜像。
- **G8**：完整多线程 TLS、跳转表、128 位 `long double` 与目标环境原生三阶段自举。

---

## 7. glibc 2.44 与运行库

### 7.1 glibc 参考基线与 2.44 rebase 策略

- 公开 `LinxISA/glibc` 基于 glibc **2.43**（pinned `34132ac`），其 `sysdeps/linx` 与 `sysdeps/unix/sysv/linux/linx` 已包含 `bits/`、`linx64/`、`nptl/`、`dl-machine.h`、`dl-prop.h`、`dl-tls.h`、`clone.S`、`sysdep.h` 等架构层文件。
- LFS 13.1 要求 glibc **2.44**。方案选择：
  - **A（推荐并采纳，严格保真）**：将 `sysdeps/linx*` overlay 变基适配到 `$WORKSPACE/vendor/lfs13.1sd/glibc-2.44.tar.xz`，解决 2.44 内部接口差异，生成标准补丁 [`patches/glibc/0001-linx-overlay.patch`](patches/glibc/0001-linx-overlay.patch)（及固定 5 参数 `prctl` 头 `0002`、`SA_RESTORER` 信号恢复桩 `0003`，保留上游版权头与 `LGPL-2.1-or-later` 许可），并兼容 LFS 13.1 官方补丁。
  - **B（降级备选，不采纳）**：停留在 2.43，偏离 LFS 13.1 源码池规范。

### 7.2 note 同步

- 将 glibc `sysdeps/linx/dl-prop.h` 中的 `.note.pto.isa` identity 统一对齐为 `0.58.6`（提供 [`scripts/fix-glibc-note.py`](scripts/fix-glibc-note.py)、[`scripts/check-note-identity.py`](scripts/check-note-identity.py) 与 [`scripts/normalize-pto-note.py`](scripts/normalize-pto-note.py)）。
- 固化 CI 单元测试 [`tests/test-note-tools.sh`](tests/test-note-tools.sh) 与 [`tests/test-pto-note-normalize.sh`](tests/test-pto-note-normalize.sh)：校验 ISA 目录、binutils、内核与 glibc `dl-prop.h` 完全一致，且 ELF 产物符合 184B 单记录规范。
- 动态链接测试：`ld.so` 加载主程序、`DT_NEEDED`、`dlopen`；缺失或错误 note 必须拒绝。

### 7.3 用 GNU 工具链构建 glibc 2.44

- 全程使用交叉 GNU 工具链（不依赖任何 clang wrapper 或伪造 `libgcc.a`）：
  - `CC=linx64-unknown-linux-gnu-gcc`
  - `CXX=linx64-unknown-linux-gnu-g++`
  - `AR/RANLIB/NM/OBJCOPY/OBJDUMP/STRIP/READELF` 均使用 GNU binutils
- configure 参考（LFS 第 5.5 节 + Linx 适配）：

```sh
../configure \
  --prefix=/usr \
  --host=linx64-unknown-linux-gnu \
  --build=$(../scripts/config.guess) \
  --enable-kernel=6.18 \
  --with-headers="$LFS/usr/include" \
  --disable-nscd \
  libc_cv_slibdir=/usr/lib
```

- 关键核对点：
  - `scripts/config.sub` 与 `sysdeps/linx/preconfigure` 识别 `linx64`；
  - `elf/elf.h` 包含 `EM_LINXISA` 与 `R_LINX_*`；
  - `sysdeps/linx/dl-machine.h` 与 GNU `ld` 24 字节 GPR PLT、`JUMP_SLOT`、`GLOB_DAT`、`RELATIVE`、`COPY` 对齐；
  - 启动文件：`crt1.o`/`Scrt1.o`（`-static-pie` 的 `rcrt1.o` 作为后续增强项）；
  - 动态加载器安装路径与符号链接：`/lib/ld-linux-linx64.so.1`；
  - 软浮点配置：`sysdeps/linx/Makefile`（引导期 `long-double-fcts=no`）与 `bits/fenv.h`。
- 验证：静态 hello、动态/PIE hello（[`tests/test-dynamic-hello.sh`](tests/test-dynamic-hello.sh)）、chroot 内信号与 `fork`/`pipe` 及 `ldd`（[`tests/test-chroot-dynamic.sh`](tests/test-chroot-dynamic.sh)）。

### 7.4 关于上游 musl 基线引导的边界说明

- 上游 `linx-isa` 超项目包含 `musl`（`arch/linx64`，`MIT` 许可）。在执行 `./bootstrap.sh --from-source` 时，引导脚本基于锁定 Commit 与 [`patches/musl/0001-linx-musl-pto-0.58.6.patch`](patches/musl/0001-linx-musl-pto-0.58.6.patch) 将其编译至本地忽略目录 `vendor/musl/`，仅用于生成基线用户态探针 `hello-linx64.elf` 以校验模拟器与内核可用性；
- 为保持 LFS 13.1-systemd 软件栈纯粹性，**LFS 目标系统完全不引入、不链接亦不打包 musl**，全系统唯一目标 C 运行库为官方 `glibc-2.44`。

### 7.5 其他运行库与架构敏感包适配

| 包 | 问题 | 方案 |
|---|---|---|
| **libffi 3.8.0** | 无 `linx64` 后端；Python `ctypes` 需要 | 扩展阶段新增 `src/linx64/{ffi.c,sysv.S,ffitarget.h}`；按 psABI 传参（`a0-a7`/栈/`byval`/`sret`，软浮点） |
| **elfutils 0.195** | `ebl` 无 `linx` backend；`libdwfl`/backtrace | 扩展阶段增加 `backends/linx*` 最小后端；LFS 主要用 `libelf`，关闭 `libdebuginfod` |
| **openssl 4.0.1** | 无 `linx64` 汇编实现 | 采用 `no-asm` 通用 64 位 Linux C 路径构建（已于 `chapter08-system.sh` 闭环） |
| **systemd 261.2** | 架构枚举、`DT_STRTAB`、Meson `< 1.4` 兼容与内核特性依赖 | 叠加 `patches/systemd/0001..0003`；Meson 关闭 EFI/bootloader/ukify；按“先 systemd 后 `dbus -Dsystemd=enabled`”顺序构建（已闭环） |
| **shadow 4.20.2 / iproute2 7.1.0 / inetutils 2.8** | 串口登录与客户机基础网络需求 | 交叉构建并集成 `/bin/login`（`root`/`linx`）、`ip`/`ss`、`ping`/`hostname` 与 `systemd-networkd`（已闭环） |
| **Python 3.14.7 / Perl 5.44.0** | 依赖 `libffi` 或架构预设 | 作为第 8 章扩展语言包在完成 `libffi` 移植后于 chroot / 目标机原生构建 |
| **util-linux / kmod / libcap** | 信号架构宏与挂载语义 | `libcap` 叠加 `0001-linx-psx-signal-arch.patch`；涉及挂载与守护进程的验证放到 QEMU 全系统执行（已闭环） |
| **GRUB 2.14** | 无 `linx64` 平台支持 | 第一版跳过（`skip-first-version`）；采用 QEMU `-kernel` 直接引导 |

---

## 8. LFS 13.1 构建方案

### 8.1 目标三元组与环境

所有路径变量由 [`config/versions.env`](config/versions.env) 与 [`scripts/lfs/00-env.sh`](scripts/lfs/00-env.sh) 相对仓库根推导，严禁硬编码个人机器路径：

- `LFS_TGT=linx64-unknown-linux-gnu`（兼容 `linx64-lfs-linux-gnu`）
- `LFS="$WORKSPACE/build/lfs"`
- `LFS_TOOLS="$LFS/tools"`
- `PATH="$LFS_TOOLS/bin:$PATH"`
- `LC_ALL=POSIX`
- `JOBS`：默认自适应宿主 CPU 核心数；`glibc` 编译与各阶段 `make install` 自动锁定 `-j1`（物理内存小于 16 GB 的机器建议设置 `JOBS=2`，防止 GCC/LLVM 链接阶段 OOM）
- `REPRO_CFLAGS`：自动开启 `-ffile-prefix-map` / `-fdebug-prefix-map` / `-fmacro-prefix-map`，确保构建产物路径中性
- 源码输入：`$WORKSPACE/vendor/lfs13.1sd/` 官方只读 tarball + `patches/` 仓内标准补丁；内核采用引导恢复至 `src/linux-6.18.8-linx` 的锁定 Linx `6.18.8` 干净树 + `patches/kernel/`。

### 8.2 第 5 章：交叉工具链

1. **binutils pass1**（`chapter05-binutils-pass1.sh`，2.47）：
   - `--prefix=$LFS/tools --with-sysroot=$LFS --target=$LFS_TGT --disable-nls --enable-gprofng=no --disable-werror --enable-new-dtags --enable-default-hash-style=gnu`
   - 这是 binutils 移植补丁的第一个 LFS 集成门禁。
2. **GCC pass1**（`chapter05-gcc-pass1.sh`，16.2.0）：
   - 解压 `vendor/lfs13.1sd/` 中的 `gmp`/`mpfr`/`mpc` 到 GCC 源码树；
   - `--target=$LFS_TGT --prefix=$LFS/tools --with-glibc-version=2.44 --with-sysroot=$LFS --with-newlib --without-headers --enable-default-pie --enable-default-ssp --disable-fixincludes --disable-nls --disable-shared --disable-multilib --disable-threads --disable-libatomic --disable-libgomp --disable-libquadmath --disable-libssp --disable-libvtv --disable-libstdcxx --enable-languages=c,c++`
   - 构建 `all-gcc` 与目标 `libgcc`（含 soft-fp）。
3. **Linux API headers**（`chapter05-linux-headers.sh`）：
   - 使用引导生成的 `vendor/kernel/uapi-6.18.8-linx/usr/include`（或 `src/linux-6.18.8-linx` 执行 `make ARCH=linx headers` 导出的 985 个公开 UAPI 头）安装至 `$LFS/usr/include`；
   - 不能使用上游 `linux-7.1.8.tar.xz`（无 `arch/linx`）。
4. **glibc 2.44**（`chapter05-glibc.sh` & `chapter06-glibc-shared.sh`）：
   - 应用 LFS 官方补丁（`glibc-fhs-1.patch`、`glibc-2.44-upstream_fixes-1.patch`）与仓内 `patches/glibc/0001..0003-*.patch`；
   - 先完成静态闭环，再构建完整共享库 `libc.so.6`、`/lib/ld-linux-linx64.so.1` 与 `Scrt1.o`，安装至 `DESTDIR="$LFS"`。
5. **libstdc++**（`chapter05-libstdcxx.sh`）：
   - `--host=$LFS_TGT --build=$(config.guess) --prefix=/usr --disable-multilib --disable-nls --disable-libstdcxx-pch --with-gxx-include-dir=/tools/$LFS_TGT/include/c++/16.2.0`
   - 配合基于 glibc 头文件重建的 `libgcc` unwinder（启用 `_dl_find_object`），闭合 C++ 异常与 STL 支持。

### 8.3 第 6 章：交叉构建临时工具与目标编译器

- 基础包：`m4`、`ncurses`（先建 host `tic` 再建 target）、`bash`、`coreutils`、`diffutils`、`file`、`findutils`、`gawk`、`grep`、`gzip`、`make`、`patch`、`sed`、`tar`、`xz`。
- 目标编译器数学库与自举门禁：`gmp`、`mpfr`、`mpc`、`binutils-pass2`、`gcc-pass2`。
- 统一采用 `--host=$LFS_TGT --build=$(config.guess) --prefix=/usr` + `make DESTDIR="$LFS" install`。
- **`binutils-pass2` / `gcc-pass2` 是交叉 GCC 的第一次大规模实战自测**：交叉 GCC 必须能完整编译 binutils 2.47 与 GCC 16.2.0 源码，产出的目标架构 `as`/`ld`/`cc1`/`cc1plus` 可在 `qemu-linx64 -L "$LFS"` 及全系统客户机内直接运行。

### 8.4 第 7 章：chroot（静态 `qemu-user` + `binfmt_misc`）

- 构建**静态** `qemu-linx64`（[`scripts/build-qemu-static.sh`](scripts/build-qemu-static.sh)，自动应用 `patches/qemu/*.patch`）：
  ```sh
  ../configure --target-list=linx64-linux-user --static --disable-docs --disable-werror
  ninja qemu-linx64
  ```
- 注册 `binfmt_misc`（[`scripts/install-binfmt.sh`](scripts/install-binfmt.sh)）：
  - 完整 20 字节 ELF64 LE magic（偏移 18 处 `e_machine=0x00e9`），带 `F`（fix-binary）标志指向静态 `qemu-linx64`；
  - **双模式支持**：在支持非特权用户命名空间的内核上优先通过 `unshare -Ur -m` 挂载私有 `binfmt_misc` 实例完成 chroot 验证（无需 `root`/`sudo`，不污染宿主机全局状态）；在交互式系统级构建时亦支持 `sudo` 全局注册。
- 注意 `qemu-user` 的 `mount`/`mknod`/`chroot`/`setuid` 模拟语义与真实内核存在差异：编译与用户态冒烟完全可用，**涉及挂载、命名空间与 `systemd` 守护进程的集成测试统一放到 QEMU 全系统执行**。

### 8.5 第 8 章：基本系统

- 核心系统包在 [`scripts/lfs/stages/chapter08-system.sh`](scripts/lfs/stages/chapter08-system.sh) 中按依赖拓扑构建；架构敏感包按下表适配：

| 包 | 适配方案 |
|---|---|
| binutils / GCC / glibc | 应用仓内 `patches/{binutils,gcc,glibc}/`；镜像保留目标机原生 GCC 16.2.0 C/C++ 工具链并建立 `/usr/bin/cc -> gcc` |
| systemd 261.2 & dbus 1.16.2 | 应用 `patches/systemd/0001..0003`；按“先构建 systemd、后构建 `dbus -Dsystemd=enabled`”顺序消除循环依赖并接通 `systemd-logind` |
| shadow 4.20.2 / iproute2 7.1.0 / inetutils 2.8 | 提供真实 `/bin/login`（配置 `root`/`linx` 串口认证）、`ip`/`ss`、`ping`/`hostname`，配合 `systemd-networkd` 管理 `eth0` |
| openssl 4.0.1 | `no-asm no-shared` out-of-tree 通用 64 位 Linux C 路径，净化 `mkbuildinf.pl` 构建机标志 |
| libcap 2.78 | 应用 `patches/libcap/0001-linx-psx-signal-arch.patch` |
| libffi / elfutils / Python / Perl | 作为后续扩展语言包阶段按 §7.5 推进 |
| GRUB 2.14 | **首版跳过**；使用 QEMU `-kernel` 直接引导 |
| 其余基础包 | `zlib`、`expat`、`pcre2`、`libxcrypt`、`attr`、`acl`、`util-linux`、`kmod`、`procps-ng`、`psmisc` 均在 `chapter08-system.sh` 中闭环 |

- 注意最终版 GCC 与系统目录：LFS 原书针对 `x86_64` 的 `lib64` 特殊处理不适用于统一使用 `/lib` 与 `/usr/lib` 的 `linx64`，动态解释器路径统一核对为 `/lib/ld-linux-linx64.so.1`。

### 8.6 内核：从 bring-up 到发行版

**这是 LFS 能否真正启动的关键路径**，作为独立内核工作流与工具链并行推进（详见 [`docs/kernel-intc-notes.md`](docs/kernel-intc-notes.md) 与 [`patches/kernel/`](patches/kernel/)）：

1. **K0：解耦并关闭 `CONFIG_LINX_INTC`（补丁 `0000..0004`）**
   - 对齐 `fs/binfmt_elf.c` `.note.pto.isa` 至 `0.58.6`（`0000`）；
   - 解耦 `linx_vuart` 串口声明与 `SERIAL_EARLYCON` 对 `CONFIG_LINX_INTC` 的隐藏依赖（`0001..0002`）；
   - 拆分独立的 `CONFIG_LINX_INTC_DRIVER=y` 保留中断控制器驱动，同时令 `CONFIG_LINX_INTC=n`，使内核正式走通 `do_basic_setup()` 标准初始化路径（`0003`）；
   - 禁用 Clang `MachineSink` 消除跨块下沉拆散 `ADDTPC + ADDI` 地址对引发的 `initcall` 崩溃（`0004`）。
2. **K1：固化 `linx_lfs_defconfig`（补丁 `0005`）**
   - 基于 `6.18.8-linx` 生成 `arch/linx/configs/linx_lfs_defconfig`；
   - 必开子系统：`EXT4_FS`、`CGROUPS`（含 cgroup v2）、`BPF`、`EPOLL`、`EVENTFD`、`TIMERFD`、`SIGNALFD`、`AIO`、`INOTIFY_USER`、`FANOTIFY`、`NAMESPACES`、`SECCOMP`/`SECCOMP_FILTER`、`NET`/`INET`/`IPV6`、`UNIX`、`PACKET`、`NETLINK`、`VIRTIO_MMIO`、`VIRTIO_BLK`、`VIRTIO_NET`、`HW_RANDOM_VIRTIO`、`DEVTMPFS`/`DEVTMPFS_MOUNT`、`TMPFS`、`PROC_FS`、`SYSFS`、`FUTEX`、`SYSVIPC`、`POSIX_MQUEUE`；
   - `FPU` 保持关闭（软浮点 ABI）；`CONFIG_LINX_INTC=n`、`CONFIG_LINX_INTC_DRIVER=y`。
3. **K2：`systemd` PID 1 稳态加固（补丁 `0006..0014`）**
   - 加固 sbitmap 负移位、SLUB 无锁快径、`cmpxchg` 掩码、`L.BSTART64` 异常表修正、线性映射属性拆分与 `AF_UNIX` `accept`（`0006..0011`）；
   - 修复 `lockref_put_return`、32 位负错误码返回（`LINX_SEXT_RETURN`）与 `execveat` `AT_FDCWD`（`-100`）在 64 位寄存器中的符号扩展（`0012..0014`），彻底根除 VFS/dcache Oops；
   - QEMU 全系统启动验证 cgroup v2、`D-Bus`、`systemd-logind`、串口 `serial-getty@ttyS0` 与 `systemctl is-system-running` = `running`。
4. **K3：LFS 完整用户态与客户机原生编译器联调**
   - 挂载第 10 章产出的 4G ext4 根镜像 `images/lfs-linx.img`，结合 QEMU 零大小 TB 防护补丁（`patches/qemu/0005`），验证 `root`/`linx` 登录、网络配置及客户机内原生 `gcc -O2` / `g++` 编译执行。
5. **K4：使用 GNU GCC 构建内核（可选增强项）**
   - 补齐内核 `arch/linx` 内联汇编约束与代码模型细节，对比 Clang 构建内核行为；作为工具链完备度加分项，不阻塞 LFS 首启。

### 8.7 镜像与启动

- 根文件系统：ext4；由 [`scripts/lfs/stages/chapter10-image.sh`](scripts/lfs/stages/chapter10-image.sh) 调用 [`scripts/lfs/rootfs-stage.sh`](scripts/lfs/rootfs-stage.sh) 与 [`scripts/lfs/rootfs-fix.sh`](scripts/lfs/rootfs-fix.sh) 在 `unshare -Ur`/`fakeroot` 下通过 `mke2fs -t ext4 -E root_owner=0:0 -d` 直接从脱敏后的 staging 目录生成确定性 4G 镜像 `images/lfs-linx.img`，无需 `root` `mount -o loop`。
- QEMU 全系统启动命令示例（宿主机若安装了 GTK3 开发包，可执行文件路径为 `./build/qemu-system-gtk/qemu-system-linx64`）：

```sh
./build/qemu-system/qemu-system-linx64 \
  -nographic -machine virt -m 1G -smp 1 \
  -kernel build/lfs/boot/vmlinux-6.18.8-linx \
  -drive if=none,id=vd0,file=images/lfs-linx.img,format=raw \
  -device virtio-blk-device,drive=vd0 \
  -netdev user,id=net0 -device virtio-net-device,netdev=net0 \
  -append "lpj=1000000 console=ttyS0 earlycon root=/dev/vda rw init=/sbin/init" \
  -bios none
```

- 无 GRUB 方案：内核 `vmlinux` 由宿主机 QEMU `-kernel` 直接加载，同时在 `$LFS/boot/` 内安装 `vmlinux-6.18.8-linx`、`System.map-6.18.8-linx` 与 `config-6.18.8-linx` 保持发行版目录规范。

### 8.8 保真度与替代路径

- 第一版采用“CLFS 风格第 5/6 章真交叉 + 第 7/8 章静态 `qemu-user` chroot 验证与交叉系统构建”，并在目标镜像中直接集成原生 GCC 16.2.0 C/C++ 工具链，在构建效率与目标机原生开发能力之间取得最佳工程平衡。
- 严格三阶段原生自举验证：系统在 QEMU 全系统启动后，可在 guest 内部用目标原生 GCC 重新编译核心工具链包作为最终自举闭环（TCG 全系统模拟耗时较长，作为里程碑 P6/G10 最终验证门禁）。

---

## 9. 测试与验收体系

### 9.1 Gate 表

| Gate | 内容 | 通过标准 | 仓内自动化入口 / 证据 |
|---|---|---|---|
| **G0** | 策略、资产与基线校验 | R1–R6 合规、SPDX/补丁头齐全、宿主路径零泄漏、源码校验和与组件锁一致 | `make static-check`、`make env-check`、`make assets` |
| **G0.5** | note 身份一致与规范化 | ISA 目录/binutils/内核/glibc 的 `.note.pto.isa` `0.58.6` 完全一致且规范化为 184B | `make note-check`、`tests/test-note-tools.sh`、`make pto-note-test` |
| **G1** | binutils 汇编与反汇编 | C/汇编语料全部通过；机器码字节、重定位与 `objdump` 渲染同基准一致 | `make binutils-test`（`tests/test-binutils.sh`） |
| **G2** | binutils 静态/动态链接与 ELF | 静态程序在 QEMU 运行；24B PLT/GOT/PIE/`COPY`、跨链接器混链与 `myrelf` 三态自解析通过 | `make binutils-test`、`make elf-test` |
| **G3** | GCC 标量与 ABI 互操作 | `-O0/-O1/-O2` 标量/软浮点/结构体/变参/计算跳转通过；GCC↔Clang 双向混链通过 | `make gcc-test`（`tests/test-gcc-cc1.sh`） |
| **G4** | C++ 与跨帧异常展开 | `-O0/-O2/-Os` 下 `throw/catch`、栈指针恢复、RAII 析构、嵌套捕获与 `rethrow` 通过 | `make cxx-eh-test`（`tests/test-cxx-eh.sh`） |
| **G5** | glibc 2.44 动态加载 | GNU 工具链构建静态/共享 glibc；默认/PIE/no-PIE 动态程序经 `ld.so` 运行通过 | `make dynamic-test`（`tests/test-dynamic-hello.sh`） |
| **G6** | `binfmt_misc` + chroot | chroot 内静态程序、PIE 动态信号+`fork`/`pipe`、`bash` 管道、`ldd` 解析全部通过 | `make chroot-test`（`tests/test-chroot-dynamic.sh`） |
| **G7** | LFS 第 5/6 章与目标编译器 | 第 5/6 章全部阶段脚本幂等构建成功，产出目标架构 `binutils-pass2` 与 `gcc-pass2` | `bash scripts/lfs/run-lfs.sh`、`logs/lfs/results.tsv` |
| **G8** | 内核 `INTC` 毕业启动 | `CONFIG_LINX_INTC=n` + `linx_lfs_defconfig` 构建 `vmlinux` 成功，QEMU system 启动全程无 Oops | `scripts/lfs/stages/chapter10-kernel.sh`、`make systemd-boot-test` |
| **G9** | LFS 第 7/8 章与镜像登录态 | 第 7/8/10 章与 4G ext4 镜像构建完成，QEMU 引导到 `systemd` `running` 态并完成 `root`/`linx` 登录 | `make systemd-boot-test`（`tests/test-systemd-boot.sh`） |
| **G10** | 路径中性发布与原生自举 | 发布归档零宿主路径泄漏且许可证齐全；guest 三阶段原生自举与 DejaGnu 核心集通过 | `make release-deps`、`make release`（`scripts/make-release.sh`）、原生自举回归日志 |

### 9.2 测试类型

- **纯源码引导等价性核验**：验证从锁定官方公开源码全量编译产出的基础依赖具备确定性身份且零异构二进制残留（`make bootstrap-verify`）。
- **黑盒二进制差分**：LLVM MC vs `gas`；lld vs `ld`；clang vs `gcc`（C 层只比运行行为与 ABI 边界，不强求指令序列相同）。
- **ABI 双向互操作**：clang/GCC 混合编译链接，覆盖整型、结构体 `byval`/`sret`、变参、TLS 与异常。
- **运行库与用户态**：静态/动态 glibc、`ldd`、信号跳板恢复（`rt_sigreturn`）、`fork`/`pipe`/`waitpid`、184B `.note.pto.isa` 规范化与 ELF64 自解析。
- **全系统与自举**：LFS 30 阶段流水线、QEMU `-kernel` 启动、`systemd`/`dbus`/`systemd-logind` 服务状态、串口登录与客户机原生 `gcc`/`g++` 编译。
- **持续集成回归**：每次提交自动运行 GitHub Actions（[`.github/workflows/ci.yml`](.github/workflows/ci.yml)）离线门禁。

### 9.3 证据与可复现

- 每个阶段与门禁均由幂等脚本驱动，依赖版本锁于 [`config/components.lock`](config/components.lock) 与 [`config/upstream-repos.tsv`](config/upstream-repos.tsv)，外部官方源码包登记于 [`config/external-sources.tsv`](config/external-sources.tsv)。
- LFS 阶段执行耗时与结果自动记录至 `logs/lfs/results.tsv`；发布归档由 [`scripts/make-release.sh`](scripts/make-release.sh) 自动生成 `.SHA256SUMS` 清单并执行流式构建机路径泄漏审计。

---

## 10. 风险登记

| ID | 风险 | 概率/影响 | 缓解措施 |
|---|---|---|---|
| **R1** | 内核关闭 `CONFIG_LINX_INTC` 后标准 `initcall` 暴露驱动耦合、地址对错位或 32 位负返回零扩展导致 Oops | 高/极高 | 独立内核补丁链解耦串口与 `irqchip`、禁用破坏 HI20/LO12 配对的 `MachineSink`、补齐 32 位负返回与 `AT_FDCWD` 符号扩展，并固化 `make systemd-boot-test` |
| **R2** | 内核缺 ext4/cgroups/epoll/inotify/seccomp/virtio-net 等，无法支撑 `systemd` | 高/高 | 定制 `linx_lfs_defconfig` 逐项开启并在构建脚本中强制校验关键 `CONFIG_*` 符号 |
| **R3** | GCC 块化或 ABI 边角行为与公开二进制契约不一致 | 中/高 | 维护 [`docs/psabi/linx64-elf-abi.md`](docs/psabi/linx64-elf-abi.md)；建立 1B 结构体 `sret`、变参全走栈等双向混链回归 |
| **R4** | `.note.pto.isa` 版本漂移（`0.58.3` / `0.58.6` / `0.59.1`）导致加载拒绝 | 高/中 | 锁定 `config/components.lock`，禁止跟踪浮动分支；从单一纯文本 ISA JSON 生成 note 并由 CI 强制校验 |
| **R5** | glibc 2.43→2.44 `sysdeps/linx` rebase 接口冲突 | 中/高 | 以官方 `glibc-2.44` 为干净底座分层整理 overlay 补丁，保留可审计修复补丁（`0001..0003`） |
| **R6** | C++ 异常/RTTI/unwinder 在块结构栈帧下恢复 `sp` 偏差 | 中/高 | 采用标准栈帧序言配合 DWARF CFI 与 glibc `_dl_find_object`，专项测试 `-O0/-O2/-Os` 跨帧异常与 `sp` 一致性 |
| **R7** | 动态链接 PLT/GOT/PIE 重定位在块边界行为异常 | 中/高 | 首版不做 relaxation；采用实测稳健的 24 字节 GPR（`x0`）非惰性 PLT 替代队列寄存器路径 |
| **R8** | `qemu-user` 与系统态模拟器的信号跳板、跨页预取与零大小 TB 边界限制 | 中/中 | 通过 `patches/qemu/0001..0005` 系统性修复 `rt_sigreturn` `a7`、跨页探测、IRQ 目标保留、任务 ACR 快照与零大小 TB 断言 |
| **R9** | 工具链大规模编译或自举暴露后端 ICE（如超长基本块、跳转表） | 中/高 | `linx-blockify` 增加每 16 条指令回退头自动分裂；过渡期启用 `-fno-jump-tables` 并分步补齐完整 TLS 与跳转表 |
| **R10** | `libffi`/`elfutils`/Perl/Python 等第 8 章扩展架构敏感包构建受阻 | 中/中 | 在 `manifest/lfs-packages.tsv` 预先分级，先闭环 `systemd`/`dbus`/`shadow`/`openssl` 核心系统，再分阶段推进扩展语言包 |
| **R11** | 低内存宿主机并行编译 GCC/LLVM 或并发 `make install` 触发失败 | 中/中 | 支持 `JOBS=2` / `MAX_JOBS` 覆盖，引导收敛 `LLVM_PARALLEL_LINK_JOBS=1`，`glibc` 与 `make install` 锁定 `-j1`，临时目录隔离于 `$WORKSPACE/tmp` |
| **R12** | 跨项目许可证混用、二进制塞入版本库或构建机个人路径泄漏破坏开源/学术合规 | 中/高 | 版本库 100% 仅追踪纯文本；执行分层许可证隔离（`LICENSE`/`NOTICE`/`LICENSES/`）；启用 `check-policy.sh` 与 `make-release.sh` 自动审计 |

---

## 11. 资源建议与开源合规治理

### 11.1 模块化协作角色

- **Binutils 与链接器方向（轨道 A）**：维护 ISA 生成器、BFD/gas/ld 与编码差分回归；
- **GCC 后端与运行库方向（轨道 B）**：维护 `config/linx`、`linx-blockify`、ABI、`libgcc`/`libstdc++` 与异常展开；
- **内核、glibc 与 LFS 系统集成方向（轨道 C/D/E）**：维护双模式引导、glibc 2.44 overlay、内核 `INTC` 毕业与符号扩展补丁链、LFS 各章自动化脚本与合规门禁。

### 11.2 计算与存储环境建议

- 标准多核 `x86_64` Linux 主机即可支撑全流程构建；建议物理内存 `>= 16 GB`（内存小于 `16 GB` 时建议通过 `JOBS=2` 限制并发链接内存峰值）。
- 建议预留 `100–200 GB` 磁盘空间用于存放 `vendor/` 引导缓存、交叉工具链、`build/lfs` 根文件系统树、`images/` 磁盘镜像与日志；所有临时文件均写入磁盘 `$WORKSPACE/tmp`。

### 11.3 许可证隔离与开源治理规范

本仓库所有原创内容与针对上游项目的补丁严格执行分层许可证管理（8 套许可证标准全文见 [`LICENSES/`](LICENSES/)，12 类第三方上游来源与锁定提交声明见 [`NOTICE`](NOTICE)）：

- **本工程原创脚本、生成器、测试用例、示例与文档（含本文档）**：采用 `BSD-3-Clause`（根 [`LICENSE`](LICENSE)），原创代码与顶层规划文档头部统一标注 `SPDX-License-Identifier: BSD-3-Clause`；
- **上游组件移植补丁（`patches/`）**：严格沿用各上游项目原有许可证——binutils 为 `GPL-3.0-or-later`，GCC 为 `GPL-3.0-or-later`（运行时库代码附加 `GCC-exception-3.1`），glibc 为 `LGPL-2.1-or-later`，Linux 内核为 `GPL-2.0-only`，QEMU 为 `GPL-2.0-or-later`，LLVM/LLD 为 `Apache-2.0 WITH LLVM-exception`，musl 为 `MIT`，libcap 为 `BSD-3-Clause OR GPL-2.0-only`，systemd 为 `LGPL-2.1-or-later`；严禁将不兼容许可证代码跨组件混入；
- **补丁与贡献流程**：所有补丁使用标准 `git format-patch` 头部并附 DCO 1.1 `Signed-off-by`，新建源码文件均携带对应上游 `SPDX-License-Identifier`，提交流程与静态门禁要求见 [`CONTRIBUTING.md`](CONTRIBUTING.md)；
- **安全披露与学术引用**：安全问题披露遵循 [`SECURITY.md`](SECURITY.md)，学术引用元数据见 [`CITATION.cff`](CITATION.cff)。

---

## 12. 启动执行清单（P0–P1 基础落地步骤）

1. **冻结基线、组件锁与双模式引导**
   - 建立并维护 [`config/components.lock`](config/components.lock)、[`config/versions.env`](config/versions.env) 与 [`config/upstream-repos.tsv`](config/upstream-repos.tsv)；
   - 通过 [`bootstrap.sh`](bootstrap.sh)（`scripts/bootstrap/{00..60}-*.sh`）与 [`config/external-sources.tsv`](config/external-sources.tsv) 固化上游源码编译引导（`--from-source`）与 Release 分包核验下载（`--from-release`）。
2. **修复 `.note.pto.isa` 裂缝**
   - 将 glibc `sysdeps/linx/dl-prop.h`、内核 `fs/binfmt_elf.c`（`patches/kernel/0000`）与引导期 musl（`patches/musl/0001`）的 note identity 统一对齐至 `0.58.6`（hash `a757f2e5...`）；
   - 建立 [`scripts/check-note-identity.py`](scripts/check-note-identity.py)、[`scripts/normalize-pto-note.py`](scripts/normalize-pto-note.py)、[`tests/test-note-tools.sh`](tests/test-note-tools.sh) 与 [`tests/test-pto-note-normalize.sh`](tests/test-pto-note-normalize.sh) 实现多方一致性与 184B 规范门禁。
3. **静态 `qemu-user` + `binfmt_misc` 验证**
   - 编写 [`scripts/build-qemu-static.sh`](scripts/build-qemu-static.sh) 构建零异构固件依赖的静态 `qemu-linx64`（含用户态与 `rt_sigreturn` `a7` 补丁）；
   - 编写 [`scripts/install-binfmt.sh`](scripts/install-binfmt.sh) 支持无特权 `unshare` 与系统级 `binfmt_misc` chroot 验证。
4. **单根工作区 LFS 调度骨架**
   - 建立 `scripts/lfs/`、`config/lfs-stages.tsv`、`manifest/lfs-packages.tsv`；
   - 编码第 5/6/7/8/10 章共 30 个阶段顺序与幂等构建模板，支持 `--list`/`--plan`/`--only`/`--start-at`/`--stop-after`，校验 `vendor/lfs13.1sd/md5sums`。
5. **binutils 2.47 骨架与生成器**
   - 完成 `config.sub`、`bfd`、ELF 头与 `elf64linx` 链接仿真注册；
   - 编写 [`tools/gen_linx_isa.py`](tools/gen_linx_isa.py) 与 [`tools/gen_linx_binutils.py`](tools/gen_linx_binutils.py) 从内置纯文本 [`config/isa/linxisa-v0.58.json`](config/isa/linxisa-v0.58.json) 生成指令表与 note 头；
   - 打通 `gas` 汇编、`ld` 静态/动态链接与 `llvm-mc`/clang 字节级差分测试。
6. **GCC 16.2.0 骨架与块化遍**
   - 新增 `gcc/config/linx` 后端骨架与 `linx-blockify.cc`；
   - 打通 `cc1` → `gas` → `ld` → `qemu-linx64` 标量、软浮点、ABI 双向混链及 `cc1plus` DWARF 异常闭环。
7. **内核 K0–K2 毕业与全系统镜像联调**
   - 在 `6.18.8-linx` 干净源码树上实施 `patches/kernel/0000..0014` 补丁链，走通 `do_basic_setup()` 并修复 32 位负返回符号扩展；
   - 验证 `chapter10-kernel.sh`、`chapter10-image.sh` 与 [`tests/test-systemd-boot.sh`](tests/test-systemd-boot.sh)（`make systemd-boot-test`）全系统 `systemd` 登录闭环。
8. **psABI 规范文档固化**
   - 汇总寄存器、调用约定、变参、结构体、TLS、syscall、重定位、24B PLT、note 与块结构契约至 [`docs/psabi/linx64-elf-abi.md`](docs/psabi/linx64-elf-abi.md)，作为 GCC / binutils / glibc 三方共同基准。

---

## 13. 附录

### 13.1 关键路径（相对 `$WORKSPACE`）

```text
# 仓内配置、门禁、双模式引导与发布打包
bootstrap.sh
Makefile
config/components.lock
config/versions.env
config/upstream-repos.tsv
config/external-sources.tsv
config/lfs-stages.tsv
config/isa/linxisa-v0.58.json
config/kernel/config-linx-fixed
scripts/bootstrap/{00..60}-*.sh
scripts/check-policy.sh
scripts/check-assets.sh
scripts/normalize-pto-note.py
scripts/make-release.sh

# 仓内补丁、生成器与 LFS 调度
patches/{binutils,gcc,glibc,kernel,qemu,llvm,musl,libcap,systemd}/
tools/gen_linx_{isa,binutils,gcc_md}.py
tools/make_lfs_manifest.py
scripts/lfs/run-lfs.sh
scripts/lfs/{rootfs-stage,rootfs-fix}.sh
scripts/lfs/stages/

# 引导生成的本地依赖与源码目录（由 bootstrap.sh 生成，.gitignore 忽略）
vendor/{llvm,qemu,kernel,musl,isa,hello}/
vendor/lfs13.1sd/
src/linux-6.18.8-linx/
src/qemu-linx/
https://www.linuxfromscratch.org/lfs/
```

### 13.2 版本表

| 组件 | 版本 / 锁定提交 |
|---|---|
| ISA | `v0.58.6`（773 forms，纯文本 [`config/isa/linxisa-v0.58.json`](config/isa/linxisa-v0.58.json)） |
| LLVM | `23.0.0git` @ `3d79447f635b00feb68f5a6acaa2dae31dc43b7a` |
| QEMU | `10.2.50` @ `bfd46ef40864cd3c0536c54722359e667babd8a1` |
| Linux | `6.18.8-linx` @ `1055a743f16eaebfc371e0aabec8c861ab44858f` |
| musl（仅源码引导期基线冒烟） | `1.2.5` @ `d99ce8f4a333ce2bbb009062ee16b858c824298d`（+ `0001-linx-musl-pto-0.58.6.patch`） |
| glibc（上游 Linx 参考 fork） | `2.43` @ `34132ac798fb0f1bff7ddee112081bb8d1d9d9bd`（原 note 为 0.58.3） |
| binutils | `2.47`（`vendor/lfs13.1sd/binutils-2.47.tar.xz`） |
| GCC | `16.2.0`（`vendor/lfs13.1sd/gcc-16.2.0.tar.xz`） |
| glibc（LFS 目标版本） | `2.44`（`vendor/lfs13.1sd/glibc-2.44.tar.xz` + `0001..0003-*.patch`） |
| systemd | `261.2`（`vendor/lfs13.1sd/systemd-261.2.tar.gz` + `0001..0003-*.patch`） |
| LFS | `13.1-systemd`（2026-09-01） |

### 13.3 `R_LINX_*` 重定位定义

```text
R_LINX_NONE 0
R_LINX_B12_PCREL 1
R_LINX_J22_PCREL 2
R_LINX_CBSTART12_PCREL 3
R_LINX_B17_PCREL 4
R_LINX_HL_BSTART30_PCREL 5
R_LINX_CSETRET5_PCREL 6
R_LINX_SETRET20_PCREL 7
R_LINX_HL_SETRET32_PCREL 8
R_LINX_RELATIVE 9
R_LINX_64 10
R_LINX_32 11
R_LINX_JUMP_SLOT 12
R_LINX_GLOB_DAT 13
R_LINX_COPY 14
R_LINX_PCREL_HI20 15
R_LINX_B17_PLT 16
R_LINX_LO12 17
R_LINX_PCR17_LOAD 18
R_LINX_PCR17_STORE 19
R_LINX_HL_PCR29_LOAD 20
R_LINX_HL_PCR29_STORE 21
R_LINX_B25_PCREL 22
R_LINX_GOT_HI20 23
R_LINX_GOT_LO12 24
R_LINX_32_PCREL 25
R_LINX_L_BSTART42_PCREL 26
R_LINX_TLS_DTPMOD64 28
R_LINX_TLS_DTPREL64 29
R_LINX_TLS_TPREL64 30
R_LINX_TLSDESC 31
R_LINX_IRELATIVE 32
```

### 13.4 `.note.pto.isa` 0.58.6 内容

```json
{"encoding_abi":"pto-isa-0.58.6-mode-function-v1","encoding_projection_sha256":"a757f2e50ec8050d2131b6b9ad38657511df80cf3f9424d5f009ea6e0cc35839","release":"0.58.6"}
```

- note name：`PTO\0`（`namesz=4`），`type=1`（`PTO_NT_ISA_IDENTITY`），规范单记录总长 `184` 字节
- 内核 `fs/binfmt_elf.c` 与 glibc `sysdeps/linx/dl-prop.h` 强制校验
- `gas` 自动注入；用户定义 `.note.pto.isa` 报错；`ld` 与 `normalize-pto-note.py` 合并/规范化校验

### 13.5 手写块结构回归样例

- 静态 `qemu-linx64` 运行通过：
  - `C.BSTART.STD` + `addi` + `acrc 1` + `c.bstop` → exit 42
  - `HL.BSTART.STD CALL` + `C.BSTART.STD RET` + `setc.tgt ra` + `c.bstop` → exit 42
  - `C.BSTART COND` + `setc.eq` + `C.BSTART DIRECT` → exit 42
  - 手工栈帧 `addi sp,-16` / `sdi` / `ldi` / `addi sp,16` → exit 42
- 失败负例：返回块或间接转移块缺 `c.bstop` → `SIGILL`（GCC `linx-blockify` 必须强制保证）。

### 13.6 参考链接

- Linux From Scratch (LFS) 13.1-systemd 官方站点：<https://www.linuxfromscratch.org/lfs/>
- GNU Binutils 官方站点：<https://www.gnu.org/software/binutils/>
- GNU Compiler Collection (GCC) 官方站点：<https://gcc.gnu.org/>
- GNU C Library (glibc) 官方站点：<https://www.gnu.org/software/libc/>
- LinxISA 公开规范文档：<https://linxisa.github.io/>
- LinxISA 公开代码组织：<https://github.com/LinxISA>
  - LLVM 公开仓库：<https://github.com/LinxISA/llvm-project>
  - QEMU 公开仓库：<https://github.com/LinxISA/qemu>
  - Linux 内核公开仓库：<https://github.com/LinxISA/linux>
  - glibc 公开仓库：<https://github.com/LinxISA/glibc>
  - musl 公开仓库：<https://github.com/LinxISA/musl>
  - 公开 LLVM+musl 构建脚本参考：<https://github.com/LinxISA/linx-toolchain-build>

---

## 14. 结论

- **工程可行且核心链路已验证**：公开的机器可读 ISA JSON、QEMU、Linux 内核与上游参考仓库提供了完备的公开验证环境；GCC 的块化（`linx-blockify`）、ABI 对齐、glibc 2.44 动态加载以及内核发行版化启动 `systemd` 的关键技术风险均已通过自动化回归收敛。
- **关键不在“单纯堆砌代码量”，而在“跨组件身份一致性 + 内核发行版化 + 纯源码可复现治理”**：
  1. 锁定组件提交与源码校验和、提供 100% 纯文本仓库与双模式引导、统一 `.note.pto.isa` `0.58.6`（184B）；
  2. 按 binutils → GCC 标量/块化/C++ EH → glibc 2.44 静态/动态的顺序逐层夯实工具链；
  3. 内核 `CONFIG_LINX_INTC=n` 毕业、`linx_lfs_defconfig` 与 32 位负返回符号扩展修复同工具链协同闭环；
  4. LFS 第一版跳过 GRUB、采用 QEMU `-kernel` 直接引导，并在根镜像内封装原生 GCC 工具链；
  5. 全程坚守净室开源实现、分层许可证合规与路径中性可复现构建。
- 对照本规划书各里程碑（`P0–P6`）与验收门禁（`G0–G10`）的当前实际完成度评估、已闭环的模拟器/内核实测修复及剩余待建任务，详见配套顶层评估书 [`linx-gnu-lfs-stage.md`](linx-gnu-lfs-stage.md)。
