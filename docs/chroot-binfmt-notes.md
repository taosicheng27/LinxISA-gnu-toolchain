# binfmt_misc + chroot 动态执行环境技术说明（V0.7.0）

本文说明在宿主机 chroot 环境中通过 Linux `binfmt_misc` 与静态用户态模拟器 `qemu-linx64` 直接透明执行 `linx64` 静态/动态 ELF 二进制、验证 `ldd` 及信号/多进程控制流的实现机制与关键补丁设计。

## 1. 验证机制与执行模式

- **自动化回归入口**：`bash tests/test-chroot-dynamic.sh`（或 `make chroot-test`），覆盖 4 项核心断言：
  1. chroot 内静态 `linx64` ELF 直接执行（`rc=0`）；
  2. chroot 内动态 PIE 程序执行（`rc=42`，覆盖 `SIGUSR1` 信号处理器返回、`fork`、`pipe` 与 `waitpid`）；
  3. chroot 内目标架构 `/usr/bin/bash` 执行命令替换与管道（验证子进程信号帧恢复）；
  4. chroot 内运行 `ldd` 解析动态依赖（输出 `libc.so.6 => /lib/libc.so.1` / `/lib/libc.so.6`）。
- **双模式权限适配**（`scripts/install-binfmt.sh`）：
  - **非特权隔离模式**：在非 root 或无交互提权环境下（或显式设置 `INSTALL_BINFMT_USE_USERNS=1`），脚本通过 `unshare -Ur -m` 创建私有 user + mount namespace 并挂载独立的 `binfmt_misc` 实例完成注册与测试，不修改宿主机全局内核状态；
  - **系统级全局模式**：在 root 或交互管理员终端下支持系统级 `/proc/sys/fs/binfmt_misc/register` 注册。

## 2. 关键技术设计要点

### 2.1 `binfmt_misc` 20 字节 ELF Magic 原样写入

Linux 内核 `/proc/sys/fs/binfmt_misc/register` 接口由内核侧 `string_unescape_inplace()` 负责解析 `\xNN` 十六进制转义序列。注册脚本必须使用 `printf '%s\n' "$ENTRY"` 将转义文本原样写入（不能使用在 `\x00` 字节处提前截断的 `printf '%b'`），从而确保完整的 20 字节 `linx64` ELF64 小端标识（含 `e_machine = 0x00e9`）：

```text
7f454c460201010000000000000000000200e900
```

被内核精确匹配，避免误匹配宿主机 `x86_64` ELF64 可执行文件。

### 2.2 QEMU `linux-user` 信号恢复蹦床（sigtramp）寄存器契约

LinxISA Linux 系统调用 ABI 规定由 **`a7`** 寄存器传递系统调用号（与内核 `arch/linx/kernel/entry.S` 及 vDSO `__vdso_rt_sigreturn` 一致）。QEMU `linux-user/linx/signal.c:setup_sigtramp()` 构造用户态信号返回蹦床时，必须将 `__NR_rt_sigreturn`（139）写入 `a7`：

```asm
BSTART.SYS
addi  a7, zero, 139   # 编码 0x08b00495：设置 a7 = __NR_rt_sigreturn
acrc  SCT_SYS
C.BSTOP
```

该修正固化于 `patches/qemu/0001-linux-user-sigtramp-a7.patch`，由 `scripts/build-qemu-static.sh` 自动应用并构建 `build/qemu-static/qemu-linx64`。

### 2.3 PIE 编译与链接标志约定

由于当前 GCC `linx64` 后端默认代码模型为非 PIC，构建动态位置无关可执行文件时应成对显式指定 `-fPIE -pie`，确保外部数据符号（如 `stdout`）通过 GOT 重定位访问。

## 3. 复现命令

```bash
cd "$WORKSPACE"
make qemu-static
make chroot-test
bash scripts/install-binfmt.sh --install --test
```
