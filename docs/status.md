# 技术状态与关键机制说明（V0.7.0）

> - **工程版本**：[`V0.7.0`](../VERSION)（见 `config/versions.env` 与 `config/components.lock`）
> - **当前状态**：GNU 工具链三件套（Binutils 2.47 / GCC 16.2.0 C&C++ / glibc 2.44 静态&共享）、LFS 13.1-systemd 全部 30 个构建阶段、内核正常 `do_basic_setup()` 初始化路径、systemd 真实登录/网络与客户机原生 C/C++ 编译环境均已完成闭环验证；仓库采用扁平化目录布局与 100% 纯文本 Git 追踪治理。

---

## 1. V0.7.0 子系统完成状态

| 子系统 | 状态 | 自动化回归与验证标准 |
|---|---|---|
| 上游基础依赖全源码引导 | **完成** | `./bootstrap.sh --from-source` / `--from-release`；`tests/test-bootstrap-equivalence.sh` **17/17** |
| 工作区策略与资产护栏 | **完成** | `make env-check`、`make assets`、`make note-check` 全部通过 |
| GNU Binutils 2.47 移植 | **完成** | `patches/binutils/0001-linx-port.patch`；`tests/test-binutils.sh` **25/25** |
| GCC 16.2.0 C 前端与 libgcc | **完成** | `patches/gcc/0001-linx-skeleton.patch`；`tests/test-gcc-cc1.sh` **29/29** |
| GCC 16.2.0 C++ 与 libstdc++ | **完成** | `patches/gcc/0002-linx-lib-spec-shared-lc.patch`；`tests/test-cxx-eh.sh` **3/3** |
| glibc 2.44 静态与共享库 | **完成** | `patches/glibc/0001..0003-*.patch`；`tests/test-dynamic-hello.sh` **3/3** |
| PTO ISA Note 184B 规范化 | **完成** | `scripts/normalize-pto-note.py`；`tests/test-pto-note-normalize.sh` **22/22** |
| binfmt_misc + chroot 动态环境 | **完成** | `patches/qemu/0001-*.patch` + `scripts/install-binfmt.sh`；`tests/test-chroot-dynamic.sh` **4/4** |
| ELF64 结构与重定位自解析 | **完成** | `tests/myrelf.c` + `tests/test-myrelf.sh`（PIE / no-PIE / static 三态编译自解析 **6/6**） |
| LFS 第 5~8 章工具链与基础系统 | **完成（28/28）** | 交叉工具链（5 阶段）、pass2 自举与基础包（21 阶段）、chroot（1 阶段）、systemd 261.2 系统（1 阶段） |
| LFS 第 10 章内核与可启动根镜像 | **完成（2/2）** | `vmlinux-6.18.8-linx`（`CONFIG_LINX_INTC=n`）+ 4G ext4 `images/lfs-linx.img`；`tests/test-systemd-boot.sh` **10/10** |

---

## 2. 核心技术机制要点

### 2.1 Binutils 汇编器、反汇编器与链接器设计

- **规范表驱动生成**：由 `vendor/isa/linxisa-v0.58.json` 生成 773 条反汇编规则（采用最长掩码优先匹配，`bytes_per_line=8`）与 212 条 `gas` 汇编模板，完整覆盖用户态与内核态系统/原子/PCR 指令。
- **无歧义注释与融合调用**：采用“行首 `#` + 行内 `//`”注释约定，避免行内 `#` 与隐式队列语法 `t#1`/`u#1` 冲突（GCC `ASM_COMMENT_START` 同步设为 `" //"`）；支持 32/48 位融合调用 `BSTART.CALL` / `HL.BSTART.CALL` 及 `CSETRET5_PCREL` 就地返回偏移重定位。
- **PC 相对地址对与动态重定位**：GNU ld 处理 `R_LINX_LO12` 时严格以配对的 `R_LINX_PCREL_HI20`（或 `R_LINX_GOT_HI20`）指令地址作为基准；24 字节 PLT 表项采用 `x0` 通用寄存器寻址，正确处理 PIE `R_LINX_RELATIVE` 与非 PIC 可执行文件 `R_LINX_64`/COPY 重定位互斥关系。

### 2.2 GCC 16.2.0 后端、块化 Pass 与 C++ 异常展开

- **栈帧布局与机器重组（`linx-blockify.cc`）**：
  - 栈帧结构固定为 `[outgoing args][locals][saved regs]`，`EPILOGUE_USES(ra)` 保证返回寄存器恢复不被死代码消除；
  - 函数首条指令统一由 `linx_machine_reorg` 注入入口块头，规避 shrink-wrapping 产生无头入口；
  - 条件跳转统一展开为 `[BSTART COND target][setc.*][C.BSTART.STD fallthrough]`；
  - 直线基本块每 16 条指令自动插入回退 `C.BSTART.STD` 头，防止超长块在模拟器跨 TB 切分时丢失块状态；函数与 `.text` 尾部无条件跳转显式补齐 `c.bstop`。
- **调用约定与常数/地址物化**：聚合类型全部按隐式引用传参与 `sret` 返回；变参函数全部参数走自然对齐栈槽（32 位 4B、64 位 8B）；符号地址物化合并为单条 `linx_movdi_sym`（`ADDTPC + ADDI`），32 位常数统一走 `LUI（高 20 位）+ ADDI` 并在 SImode 比较前显式 `addiw r, 0` 归一化；提供 `cas{b,h,w,d}.aqrl` 内联原子模式。
- **C++ 静态与动态异常**：`eh_return` 显式保留 `EH_RETURN_STACKADJ_RTX` 栈调整；在 glibc 头文件就绪后以无 `inhibit_libc` 模式构建 `unwind-dw2-fde-dip.o`，使动态异常展开通过 `_dl_find_object` 定位共享库 FDE。

### 2.3 glibc 2.44、内核正常初始化与客户机开发环境

- **glibc 2.44 架构层**：实现启动代码、`setjmp`/`longjmp`、`dl-machine.h` 动态重定位、前 4 KiB 窗口 PTO Note 校验、全栈参数汇编版 `clone.S`、`lui 1048575` 负错误码阈值判断、固定 5 参数 `prctl` 及 `SA_RESTORER` 信号恢复。
- **Linux 6.18.8-linx 与 QEMU 系统态闭环**：解耦 `linx_virt_uart`、`SERIAL_EARLYCON` 与 `CONFIG_LINX_INTC_DRIVER`，禁用 Clang `MachineSink` 消除跨块 `ADDTPC/LO12` 错配，通过 `linx_lfs_defconfig` 开启完整 systemd 内核子系统，并修复 32 位负错误码与 `execveat` `AT_FDCWD` 符号扩展；QEMU 侧修复用户态信号蹦床 `a7` 寄存器、跨页非故障取指探测、IRQ 块头目标保留、任务切换 ACR 快照及首指令回退零大小 TB 断言。
- **systemd 系统与原生工具链封装**：`chapter08-system.sh` 按“先 systemd 后 dbus（`-Dsystemd=enabled`）”顺序构建并集成 shadow（`root`/`linx` 登录）、iproute2 与 inetutils；`rootfs-stage.sh` 在 4G ext4 镜像中保留原生 GCC 16.2.0 C/C++ 工具链、裁剪 DWARF 调试段、脱敏 `hwdb.bin` 宿主机路径并完成全镜像 ELF 184B PTO Note 规范化。

---

## 3. 后续演进方向

| 演进专题 | 目标内容 | 验收准则 |
|---|---|---|
| 块结构跳转表 | 实现只读偏移表 + `IND` 块多路分支，移除 `-fno-jump-tables` 限制 | 密集 `switch` 用例在 `-O0/-O2/-fPIC` 下全部通过 |
| 多线程原生 TLS | 连通线程指针寄存器、`PT_TLS` 与 glibc NPTL 动态 TLS 重定位 | 多线程并发 `thread_local` 回归测试通过 |
| 静态 PIE 支持 | 开启 glibc `--enable-static-pie` 并安装 `rcrt1.o` | `gcc -static-pie` 编译与运行测试通过 |
