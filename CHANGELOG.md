# 更新日志（Changelog）

本项目遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/) 规范，版本号遵循 [Semantic Versioning](https://semver.org/lang/zh-CN/)。

## [V0.7.0] - 2026-12-22

### Added

- **双模式零二进制纯源码引导基础设施**：
  - 顶层 [`bootstrap.sh`](bootstrap.sh) 支持 `--from-source`（按 [`config/upstream-repos.tsv`](config/upstream-repos.tsv) 锁定的官方公开 40 位 Commit 与 [`config/external-sources.tsv`](config/external-sources.tsv) 39 个官方包 SHA-256 全量从源码编译基础依赖，彻底剔除异构固件/vDSO 二进制）与 `--from-release`（从 GitHub Release 下载经路径中性审计与 SHA-256 校验的分包依赖）双入口；
  - 提供 [`tests/test-bootstrap-equivalence.sh`](tests/test-bootstrap-equivalence.sh)（`make bootstrap-verify`）17 项等价性验收套件。
- **GNU Binutils 2.47 `linx64` 架构移植**（`patches/binutils/0001-linx-port.patch`）：
  - 完整支持 `as`/`ld`/`readelf`/`objdump`/`nm`/`ar`/`strip`；
  - 基于纯文本机器可读指令规范 [`config/isa/linxisa-v0.58.json`](config/isa/linxisa-v0.58.json) 自动派生 773 条反汇编规则与 212 条汇编规则；
  - 支持静态/动态链接、24 字节 GPR PLT、GOT/PIE/RELRO/COPY 重定位及 184B `.note.pto.isa`（`0.58.6`）自动注入与去重（`make binutils-test` **25/25**）。
- **GNU GCC 16.2.0 `linx64` C/C++ 后端与块化重组 Pass**（`patches/gcc/0001..0002-*.patch`）：
  - 实现 `gcc/config/linx/` 后端与 `linx-blockify.cc` 机器重组 pass（入口块头注入、条件分支块化、每 16 条指令防 TB 分裂回退头插入及块尾 `c.bstop` 封口）；
  - 支持 IEEE 软浮点（`libgcc` soft-fp）、聚合类型隐式指针传参（byval/sret）、自然对齐栈槽变参、内联原子 CAS、PIC/GOT/PLT，以及基于 `_dl_find_object` 的静态/动态 C++ 异常展开与 `libstdc++`（`make gcc-test` **29/29**，`make cxx-eh-test` **3/3**）。
- **glibc 2.44 `linx64` 静态与共享库移植**（`patches/glibc/0001..0003-*.patch`）：
  - 基于官方 `glibc-2.44` 叠加 `sysdeps/linx` 架构层、固定 5 参数 `prctl` 头与 `SA_RESTORER` 信号恢复桩，产出 `libc.a`、`libc.so.6`、`/lib/ld-linux-linx64.so.1` 与 `Scrt1.o`（`make dynamic-test` **3/3**）；
  - 提供 [`scripts/normalize-pto-note.py`](scripts/normalize-pto-note.py) 与 `make pto-note-test`（**22/22**）无损折叠部分链接重复 `.note.pto.isa` 记录为 184B 规范布局。
- **LFS 13.1-systemd 全 30 阶段系统构建与 QEMU 启动闭环**：
  - 覆盖第 5 章交叉工具链、第 6 章自举与 15 个核心 GNU 工具、第 7 章无特权 user namespace `binfmt_misc + chroot` 动态环境（`make chroot-test` **4/4**）、第 8 章 `systemd 261.2` 系统（含 `shadow 4.20.2` 登录认证、`iproute2 7.1.0` 与 `inetutils 2.8` 网络工具及目标机原生 GCC 16.2.0 C/C++ 开发环境）；
  - 第 10 章内核通过 `patches/kernel/0000..0014-*.patch` 完成 `CONFIG_LINX_INTC=n` 标准 `do_basic_setup()` 初始化、禁用 Clang `MachineSink` 与 32 位负错误码/`AT_FDCWD` 符号扩展修复，配合 `patches/qemu/0000..0005-*.patch` 生成 4G ext4 可启动镜像 `images/lfs-linx.img`，通过 `make systemd-boot-test` **10/10**（`is-system-running=running`、`root/linx` 真实串口登录）及 `make elf-test` ELF64 自解析回归。
- **开源合规与静态门禁基础设施**：
  - 完整的 `BSD-3-Clause` 主许可证、`LICENSES/` 8 套标准许可证全文、`NOTICE` 第三方归属声明、`CITATION.cff`、`SECURITY.md`、`CONTRIBUTING.md`、`.editorconfig`、`.github/` 社区模板与 GitHub Actions 离线 `make static-check` CI，以及 [`examples/`](examples/README.md) 最小 C/C++ 示例与归档路径中性泄漏审计。

[V0.7.0]: https://github.com/taosicheng27/LinxISA-gnu-toolchain/releases/tag/V0.7.0
