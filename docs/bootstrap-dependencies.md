# 上游源码引导构建与双模式依赖管理说明（V0.7.0）

> - **机器可读上游仓库锁**：[`../config/upstream-repos.tsv`](../config/upstream-repos.tsv)
> - **官方源码包 SHA-256 登记表**：[`../config/external-sources.tsv`](../config/external-sources.tsv)
> - **组件与策略版本锁**：[`../config/components.lock`](../config/components.lock)
> - **顶层双模式统一入口**：[`../bootstrap.sh`](../bootstrap.sh)
> - **自动化等价性验证套件**：[`../tests/test-bootstrap-equivalence.sh`](../tests/test-bootstrap-equivalence.sh)（`make bootstrap-verify`）

本文记录本工程所需的全部基础构建依赖（`P01` ~ `P10` 及 39 个 LFS 13.1 官方源码包）的上游官方仓库溯源、锁定 Git Commit / SHA-256、模块化源码构建脚本及双模式引导（`--from-source` / `--from-release`）使用方法。版本库自身**不追踪、不预置任何二进制成品**，100% 仅保留纯文本工程文件与补丁。

---

## 1. 顶层双模式引导入口

首次克隆纯文本仓库后，在仓库根目录执行下列两种指定模式之一准备本地构建依赖（产物落于 `.gitignore` 忽略的 `vendor/` 与 `src/`）：

```bash
# 模式 1：从官方公开上游仓库与官方发行源拉取锁定 Commit / SHA-256 并全量从源码编译（零预置二进制）
./bootstrap.sh --from-source

# 模式 2：从 config/versions.env 配置的 GitHub Release 地址下载 4 个模块化依赖归档包并逐包校验 SHA-256
./bootstrap.sh --from-release
```

### GitHub Release 4 包模块化设计（`make release-deps`）

兼顾 GitHub Release 单文件体积上限与浏览器网页人工上传/下载的稳定性，`make release-deps` 将总计约 `423 MiB` 的依赖经路径中性脱敏与审计后拆分为 **4 个独立语义化 `.tar.zst` 压缩包**（单包 `50 ~ 155 MiB`）与 1 个 `SHA256SUMS` 校验清单：

| 归档文件名 | 约计体积 | 包含内容 |
|---|---:|---|
| `linx-gnu-lfs-V0.7.0-deps-linx-tools.tar.zst` | ~101 MiB | `vendor/llvm/`、`vendor/qemu/` 与 `vendor/LICENSES/` |
| `linx-gnu-lfs-V0.7.0-deps-linx-sys.tar.zst` | ~30 MiB | `vendor/{kernel,musl,isa,hello}/`、`vendor/bootstrap-provenance.tsv` 与零异构 blob 的 `src/qemu-linx/` |
| `linx-gnu-lfs-V0.7.0-deps-lfs-toolchain.tar.zst` | ~154 MiB | `vendor/lfs13.1sd/` 核心工具链原版包（`gcc`、`binutils`、`glibc`、`gmp`、`mpfr`、`mpc`） |
| `linx-gnu-lfs-V0.7.0-deps-lfs-system.tar.zst` | ~142 MiB | `vendor/lfs13.1sd/` 其余 33 个 LFS 系统原版包及 `md5sums`、`wget-list` |
| `linx-gnu-lfs-V0.7.0-deps.SHA256SUMS` | < 1 KiB | 上述 4 个独立归档包的精确 SHA-256 清单（由 `RELEASE_DEPS_SUMS_SHA256` 锁定校验） |

---

## 2. 全部 10 项引导依赖（`P01` ~ `P10`）的上游源码溯源与构建脚本映射

| 编号 | 目标产物路径 | 官方公开上游源码仓库（HTTPS） | 锁定 Commit SHA / 纯文本来源 | 模块化构建脚本与前置补丁 | 一致性验收结果（`make bootstrap-verify`） |
|---|---|---|---|---|---|
| **P01** | `vendor/kernel/uapi-headers-6.18.8-linx/` | `https://github.com/LinxISA/linux.git` | `1055a743f16eaebfc371e0aabec8c861ab44858f` | `scripts/bootstrap/30-build-kernel-uapi.sh`（`make ARCH=linx headers`） | **985 个 `.h` 文件 100% 字节级一致（`diff -ruN = 0`）** |
| **P02** | `vendor/kernel/lfs-6.18.8-linx/{vmlinux,System.map,config}-6.18.8-linx` | `https://github.com/LinxISA/linux.git` | `1055a743f16eaebfc371e0aabec8c861ab44858f` | `scripts/bootstrap/32-build-kernel-lfs.sh` + `patches/kernel/0000..0014-*.patch`（`linx_lfs_defconfig`, `CONFIG_LINX_INTC=n`） | **500 项有效配置、184B `.note.pto.isa`、12,558 个内核全局符号及 QEMU 引导 100% 一致** |
| **P03** | `vendor/llvm/` | `https://github.com/LinxISA/llvm-project.git` | `3d79447f635b00feb68f5a6acaa2dae31dc43b7a` | `scripts/bootstrap/20-build-llvm.sh` + `patches/llvm/0001-lld-linx-reloc-fixes.patch`（`X86+LinxISA`, `LLVM_PARALLEL_LINK_JOBS=1`） | **版本指纹完全相同，交叉生成的 `linx64` `.text`/`.data`/`.rela.text`/`.note.pto.isa` 100% 字节级一致** |
| **P04** | `vendor/kernel/vmlinux` | `https://github.com/LinxISA/linux.git` | `1055a743f16eaebfc371e0aabec8c861ab44858f` | `scripts/bootstrap/31-build-kernel-baseline.sh` + `patches/kernel/0000-linx-pto-isa-0.58.6.patch` + 纯文本 `config/kernel/config-linx-fixed` | **184B `.note.pto.isa`、10,623 个内核全局符号及 QEMU 用户态探针引导 100% 一致** |
| **P05** | `vendor/kernel/initramfs-{userspace-proof,interactive}.cpio` | `https://github.com/LinxISA/linux.git` (`tools/linxisa/initramfs/`) | `1055a743f16eaebfc371e0aabec8c861ab44858f` | `scripts/bootstrap/51-build-initramfs.sh`（调用内核树 `tools/linxisa/initramfs/build.sh` 编译 `trap_init.c` 与 `busybox.c`） | **两份归档全部 25 个条目、权限、设备节点、软链及 `/init` `.text` 机器码 100% 字节级一致** |
| **P06** | `vendor/musl/`（含 `lib/libc.a`、`rcrt1.o` 等） | `https://github.com/LinxISA/musl.git` | `d99ce8f4a333ce2bbb009062ee16b858c824298d` | `scripts/bootstrap/40-build-musl.sh` + `patches/musl/0001-linx-musl-pto-0.58.6.patch`（`MODE=phase-b`） | **1,350 个 `.lo` 归档成员与 1,980 个导出全局符号 100% 一致** |
| **P07** | `vendor/hello/hello-linx64.elf` | 标准 C 源码（`puts("Hello, Linx!")`） | 链接 `P03` + `P06`（`--image-base=0x40000000`） | `scripts/bootstrap/50-build-hello.sh` | **ELF 头、入口 `0x40001520`、`.note.pto.isa`、`.text` 与 `.rodata` 100% 字节级一致** |
| **P08** | `vendor/qemu/bin/{qemu-linx64,qemu-system-linx64}` | `https://github.com/LinxISA/qemu.git`（含锁定 `keycodemapdb` & `dtc`） | `bfd46ef40864cd3c0536c54722359e667babd8a1` | `scripts/bootstrap/60-build-qemu.sh` + `patches/qemu/0000-linx-usermode-support.patch`（`--disable-download --disable-install-blobs`） | **版本 `10.2.50`、用户态运行与系统态双内核引导 100% 一致（无需私有 model SDK）** |
| **P09** | *(已彻底根除)* 原 `src/qemu-linx/{pc-bios/*,linux-user/*/vdso*.so}` | `https://github.com/LinxISA/qemu.git` 上游自带异构二进制 | `bfd46ef40864cd3c0536c54722359e667babd8a1` | `00-fetch-sources.sh` 检出即执行 `purge_qemu_foreign_blobs` 删除全部 92 个异构预编译文件，配合 `0000` 补丁按启用架构条件进入 `linux-user/<arch>` | **`src/qemu-linx` 内异构 `vdso*.so` 与 `pc-bios` 预编译二进制数量为 0** |
| **P10** | `vendor/isa/linxisa-v0.58.json` | 仓内纯文本规范表 `config/isa/linxisa-v0.58.json` | 源自上游 `0.58.6` 规范（773 条指令，纯 UTF-8 JSON 文本） | `scripts/bootstrap/10-build-isa-json.sh`（校验 schema、773 条指令及 `ISA_PROJECTION`） | **SHA-256（`47d7d23e...`）100% 字节级一致** |

---

## 3. 分步并发控制矩阵

为避免高核心数宿主机在链接大型 C++ 目标（如 `clang-23`/`lld`）或执行手写 Makefile `install` 阶段出现内存溢出与文件写入竞争，工程统一实施分步并发策略：

- **常规编译期**：`JOBS=${JOBS:-$(nproc)}`（支持 `MAX_JOBS` 上限收敛；内存 `< 16 GB` 建议 `JOBS=2`）；
- **上游引导编译期（`scripts/bootstrap/*.sh`）**：`BOOTSTRAP_JOBS=$(( JOBS <= 8 ? JOBS : 8 ))`，且 LLVM 强制开启 `-DLLVM_PARALLEL_LINK_JOBS=1`；
- **LFS `glibc`（静态与共享）**：编译与安装全程强制 `make -j1 CXX=`；
- **LFS `libstdc++` 前置 `libgcc` 重建与全部组件安装期**：全部 `make ... install` 步骤统一显式指定 `make -j1`。
