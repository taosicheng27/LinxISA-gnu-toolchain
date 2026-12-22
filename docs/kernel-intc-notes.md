# Linux 6.18.8-linx 正常初始化路径与系统态补丁技术说明（V0.7.0）

本文说明本工程将 Linux 6.18.8-linx 内核从早期 `CONFIG_LINX_INTC=y` 手工初始化旁路演进为标准 `do_basic_setup()` / `initcall` 初始化路径（`CONFIG_LINX_INTC=n`），并支撑 `systemd 261.2`、ext4 根文件系统与客户机原生 GCC 工具链稳定运行的补丁体系与 QEMU 协同修复机制。

---

## 1. 架构目标与内核配置基线（`linx_lfs_defconfig`）

早期最小验证内核依赖 `CONFIG_LINX_INTC=y` 在 `init/main.c` 中绕过标准驱动初始化，且未启用现代 Linux 发行版所需子系统。`patches/kernel/0005-linx-lfs-defconfig.patch` 建立 `arch/linx/configs/linx_lfs_defconfig`：

- **标准初始化路径**：设置 `# CONFIG_LINX_INTC is not set`，完整执行内核标准 `do_basic_setup()` 与各级 `initcall`；
- **中断与早期串口驱动**：独立启用 `CONFIG_LINX_INTC_DRIVER=y`、`CONFIG_SERIAL_LINX_VIRT_UART=y`、`CONFIG_SERIAL_EARLYCON=y`；
- **systemd 与容器/网络必需子系统**：启用 `CGROUPS`（含 `MEMCG`、`BLK_CGROUP`、`CGROUP_PIDS/SCHED/FREEZER/BPF`）、`EPOLL`、`SIGNALFD`、`TIMERFD`、`EVENTFD`、`INOTIFY_USER`、`FANOTIFY`、`PID_NS`/`USER_NS`/`IPC_NS`、`SECCOMP_FILTER`、`EXT4_FS`（含 POSIX ACL）、`UNIX98_PTYS`、`VIRTIO_BLK`、`VIRTIO_NET` 与 `DEVTMPFS_MOUNT`。

---

## 2. 内核补丁集设计原理（`patches/kernel/0001..0014`）

### 2.1 早期串口与中断控制器解耦（`0001` ~ `0003`）

- **`0001-linx-vuart-intc-independent.patch`**：解除 `include/linux/linx_vuart.h` 真实函数声明对 `CONFIG_LINX_INTC` 的耦合，仅以 `CONFIG_SERIAL_LINX_VIRT_UART` 作为开关，消除关闭旁路宏后的函数重定义冲突。
- **`0002-linx-vuart-select-earlycon.patch`**：在 `SERIAL_LINX_VIRT_UART_CONSOLE` Kconfig 中显式 `select SERIAL_EARLYCON`，确保设备树 `earlycon` 在早期引导阶段可用。
- **`0003-linx-intc-driver-symbol.patch`**：引入独立的 `CONFIG_LINX_INTC_DRIVER` Kconfig 符号专门控制 `drivers/irqchip/irq-linx-*.c` 编译，将“编译中断控制器驱动”与“启用早期 `init/main.c` 旁路”彻底分离。

### 2.2 编译器 `ADDTPC/LO12` 配对保护（`0004`）

- **根因**：使用 Clang 23 构建内核时，`MachineSink` 优化 pass 可能将成对的 `ADDTPC sym`（`R_LINX_PCREL_HI20`）与 `ADDI`（`R_LINX_LO12`）拆分下沉到不同基本块，导致 LLD 按就近原则错配 `HI20` 基准地址（例如 `sysctl_core_net_init` 中 `netns_core_table` 地址偏移错乱引发页故障）。
- **措施（`0004-linx-disable-machine-sink.patch`）**：在 `arch/linx/Makefile` 中针对 Clang 构建追加 `KBUILD_CFLAGS += -mllvm --disable-machine-sink`，保证 PC 相对地址对位于同一基本块内。

### 2.3 内存管理、原子操作与块指令修正（`0006` ~ `0011`）

- **`0006-linx-sbitmap-negative-shift.patch`**：兼容 32 位负哨兵值在零扩展传递下的 `sbitmap_init_node` 位移判定。
- **`0007-linx-slub-disable-lockless-fastpath.patch`**：在 SLUB 快速路径架构条件中同时识别编译器宏 `__LINX__`。
- **`0008-linx-cmpxchg-masked-shadow.patch`、`0009-linx-l-bstart64-fall-fixup.patch`、`0010-linx-pageattr-split-linear-mapping.patch`、`0011-linx-unix-accept-sock-graft-workaround.patch`**：分别加固子字 `cmpxchg` 掩码、64 位长块头 `L.BSTART64` 落入语义、线性映射页属性拆分及 AF_UNIX 套接字接收路径。

### 2.4 32 位负返回值与 `AT_FDCWD` 符号扩展保护（`0012` ~ `0014`）

- **根因**：基线 Clang 23 在常量折叠 `ANY_EXTEND` 返回负 `int` 错误码（如 `-EOPNOTSUPP`、`-EINVAL`、`-ENOIOCTLCMD`）或传递 `AT_FDCWD (-100)` 时可能生成高 32 位清零的 `0x00000000ffffXXXX`，违反 `linx64` 寄存器内 32 位值符号扩展 ABI，导致调用方 64 位有符号比较误判。
- **措施**：
  - **`0012-linx-lockref-put-return-i64.patch`**：将 `lockref_put_return()` 与 `fast_dput()` 返回路径提升为 64 位 `long`；
  - **`0013-linx-i32-return-signext-workaround.patch`**：在 `include/linux/compiler_types.h` 引入 `LINX_SEXT_RETURN(v)` 宏（通过 `addw %0, zero, -> %0` 强制符号扩展），覆盖 VFS、socket、alarmtimer 与 weak 桩函数负错误码返回点；
  - **`0014-linx-execveat-fd-sext.patch`**：在 `fs/exec.c:alloc_bprm()` 入口对 `int fd` 执行显式符号扩展，确保用户态相对路径 `execve()` 传入的 `AT_FDCWD (-100)` 被正确识别。

---

## 3. QEMU 系统态协同修复（`patches/qemu/0002..0005`）

| 补丁文件 | 解决的系统态问题与机制 |
|---|---|
| `0002-target-linx-nonfaulting-lookahead-peek.patch` | `linx_try_fetch_code_u16()` 跨页预取相邻未映射页时改用 `probe_access_flags(..., nonfault=true)` 非故障探测，防止翻译期虚假取指异常清零正在执行的 `BSTART.ICALL` 目标地址 |
| `0003-target-linx-preserve-icall-target-on-irq.patch` | 外部中断恰好落在块头边界时保留已提交的 `ICALL` 目标与块状态元数据 |
| `0004-target-linx-task-block-snapshot.patch` | 上下文切换时按任务保存/恢复用户态 ACR 块元数据，消除多进程并发执行时的块状态串扰 |
| `0005-target-linx-avoid-zero-size-tb-on-lookahead.patch` | 当融合调用预读在 TB 首条指令（`pc == pc_first`）处不可用时禁止提前回退切分，避免产生 `tb->size == 0` 触发 TCG 断言（支撑客户机原生 `gcc -O2` 编译） |

---

## 4. 构建与验证入口

- **阶段脚本**：`scripts/lfs/stages/chapter10-kernel.sh`
  - 当 `src/linux-6.18.8-linx` 完整内核源码树存在时，自动幂等应用 `patches/kernel/0001..0014`、配置 `linx_lfs_defconfig`、调用 Clang/LLD 编译 `vmlinux` 并运行 QEMU `initramfs-userspace-proof.cpio` 用户态探针冒烟测试；
  - 当未放置内核源码树时，自动回退安装 `vendor/kernel/lfs-6.18.8-linx/` 下保留的内核二进制与配置文件。
- **全系统启动测试**：`make systemd-boot-test`（`tests/test-systemd-boot.sh`，验证内核无 Oops、D-Bus 与 `systemd-logind` 启动、`is-system-running=running` 及串口 `root`/`linx` 登录执行命令）。
