# 补丁序列规范（V0.7.0）

本目录集中管理全部 **9 个上游组件、共 33 个标准补丁**，所有补丁均在未修改的上游官方源码包或锁定 Commit 源码树上按序幂等应用：

- `patches/binutils/`（1 个，`GPL-3.0-or-later`）：针对 `binutils-2.47` 的 LinxISA 64 位后端移植（`config.sub`、BFD `elf64-linx`、gas、ld `elf64linx`、opcodes 全量 773 form 表与 184B `.note.pto.isa` 自动注入）。
- `patches/gcc/`（2 个，`GPL-3.0-or-later` / 运行时附加 `GCC-exception-3.1`）：针对 `gcc-16.2.0` 的 `gcc/config/linx/` 后端、`linx-blockify.cc` 块化重组 pass、ABI、libgcc soft-fp、`libstdc++` 配置（`0001`）及 `-shared` 自动链接 `-lc` 规则（`0002`）。
- `patches/glibc/`（3 个，`LGPL-2.1-or-later`）：针对 `glibc-2.44` 的 `sysdeps/linx` 与 `sysdeps/unix/sysv/linux/linx` 架构移植（`0001`，变基自 `LinxISA/glibc`）、`prctl` 固定 5 参数系统调用头（`0002`）及 `SA_RESTORER` 信号恢复桩（`0003`）。
- `patches/kernel/`（15 个，`GPL-2.0-only`）：针对 `linux-6.18.8-linx` 的 PTO ISA `0.58.6` 身份对齐（`0000`）、UART/earlycon/INTC 驱动解耦（`0001..0003`）、禁用 Clang `MachineSink` 保护 `ADDTPC/LO12` 配对（`0004`）、`linx_lfs_defconfig`（`0005`）、sbitmap/SLUB/cmpxchg/`L.BSTART64`/pageattr/`unix_accept` 加固（`0006..0011`）、32 位负返回符号扩展（`0012..0013`）及 `execveat` `AT_FDCWD` 符号扩展（`0014`）。
- `patches/qemu/`（6 个，`GPL-2.0-or-later`）：针对 `QEMU 10.2.50` 的 `linx64-linux-user` 支持与离线零异构 blob 构建（`0000`）、sigtramp `a7` 系统调用号寄存器修正（`0001`）、翻译期跨页 look-ahead 非故障探测（`0002`）、IRQ 保留 ICALL 目标（`0003`）、每任务用户 ACR 块元数据快照（`0004`）及首指令回退零大小 TB 断言规避（`0005`）。
- `patches/llvm/`（1 个，`Apache-2.0 WITH LLVM-exception`）：针对 `LinxISA/llvm-project` 23 的 LLD `ADDTPC` floor quotient 与 `R_LINX_GOT_HI20` 重定位修正（`0001`）。
- `patches/musl/`（1 个，`MIT`）：针对 `LinxISA/musl` 1.2.5 的 PTO ISA `0.58.6` 身份对齐（`0001`）。
- `patches/libcap/`（1 个，`BSD-3-Clause OR GPL-2.0-only`）：针对 `libcap-2.78` `psx/psx_calls.c` 增加 `__LINX__`/`__linx__` 架构分支（`0001`）。
- `patches/systemd/`（3 个，`LGPL-2.1-or-later`）：针对 `systemd-261.2` 增加 `linx64` 架构识别与 GPT 分区宏定义（`0001`）、`DT_STRTAB` 地址偏置修正（`0002`）及 `-Dtests=false` 时跳过 `libshared-unused-symbols` 测试注册以兼容 Meson `< 1.4`（`0003`）。

## 补丁格式与合规准则

1. 全部补丁统一采用标准 `git format-patch` 头部（`From:` / `Date:` / `Subject:` / `Signed-off-by:` / `---`），不含任何构建机绝对路径或主机名。
2. 补丁及补丁内新建代码文件（`--- /dev/null`）严格继承对应上游开源项目许可证并标注匹配的 `SPDX-License-Identifier` 或上游版权声明（详见根目录 [`NOTICE`](../NOTICE) 与 [`LICENSES/`](../LICENSES/)）。
3. 严禁就地修改 `vendor/` 只读源码包；补丁仅在构建工作树副本中通过 `apply_patch_series` 幂等应用。
