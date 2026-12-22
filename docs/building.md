# 构建、运行与复现指南：LinxISA GNU 工具链与 LFS（V0.7.0）

- **工程版本**：[`V0.7.0`](../VERSION)
- **开源许可证**：[`BSD-3-Clause`](../LICENSE)（第三方归属声明见 [`../NOTICE`](../NOTICE) 与 [`../LICENSES/`](../LICENSES/)）
- **上游源码引导说明**：[`bootstrap-dependencies.md`](bootstrap-dependencies.md)

本指南说明如何在任意本地工作区目录（`$WORKSPACE`）下通过顶层双模式入口准备基础依赖、从源码构建完整 GNU 工具链与 LFS 13.1-systemd 镜像，并运行全量验证。工程全部脚本均采用纯相对路径推导，无需配置任何机器绝对路径。

---

## 1. 模块组件与验证基线

| 组件 | 版本 / 锁定基线 | 补丁位置 | 回归测试目标 |
|---|---|---|---|
| 上游基础依赖引导 | LLVM 23 / Linux 6.18.8 / musl 1.2.5 / QEMU 10.2.50 | `patches/{llvm,musl,kernel,qemu}/` | `make bootstrap-verify`（17 项等价性核验） |
| GNU Binutils | 2.47 | `patches/binutils/0001-linx-port.patch` | `make binutils-test`（25 项） |
| GNU GCC（C / C++） | 16.2.0 | `patches/gcc/0001..0002-*.patch` | `make gcc-test`（29 项）、`make cxx-eh-test`（3 项） |
| GNU C Library（glibc） | 2.44 | `patches/glibc/0001..0003-*.patch` | `make dynamic-test`（3 项）、`make pto-note-test`（22+ 项） |
| QEMU 用户态与系统态 | 10.2.50（零异构 blob） | `patches/qemu/0000..0005-*.patch` | `make chroot-test`（4 项）、`make elf-test`（6 项） |
| Linux 内核（`linx64`） | 6.18.8-linx | `patches/kernel/0000..0014-*.patch` | `chapter10-kernel.sh` 用户态探针启动验证 |
| systemd 与基础系统 | 261.2 | `patches/systemd/0001..0002-*.patch`、`patches/libcap/0001-*.patch` | `make systemd-boot-test`（10 项，`root`/`linx` 登录） |

---

## 2. 第一步：准备基础构建依赖（双模式顶层入口）

版本库自身仅包含纯文本文件。首次构建前，在单仓根目录 `$WORKSPACE` 选择下列两种入口之一准备基础依赖（详见 [`bootstrap-dependencies.md`](bootstrap-dependencies.md)）：

```bash
cd "$WORKSPACE"

# 入口 1：从 config/upstream-repos.tsv 锁定的官方公开仓库拉取源码并全量编译 P01~P10
./bootstrap.sh --from-source

# 入口 2：从 config/versions.env 配置的固定 Release 地址下载预构建依赖包并校验 SHA-256
./bootstrap.sh --from-release
```

引导完成后可随时运行独立校验：

```bash
cd "$WORKSPACE"
make env-check         # 校验 R1-R3 工作区边界、上游锁定清单与并发约束
make assets            # 校验引导依赖、39 个源码包 MD5 与 PTO ISA Note 一致性
./vendor/qemu/bin/qemu-linx64 ./vendor/hello/hello-linx64.elf   # 输出 Hello, Linx!
```

---

## 3. 第二步：从源码构建工具链与 LFS 30 阶段系统

### 3.1 构建宿主机用户态静态模拟器与系统态模拟器

```bash
cd "$WORKSPACE"
make qemu-static       # 纯源码（--disable-install-blobs）产出 build/qemu-static/qemu-linx64
make qemu-system       # 纯源码产出 build/qemu-system-gtk/qemu-system-linx64
```

### 3.2 执行 LFS 30 阶段自动化构建流水线

所有阶段脚本位于 `scripts/lfs/stages/*.sh`，通过 `build/lfs-stamps/<stage>.done` 保证幂等可续跑；编译期自适应宿主 CPU 核心数（可通过 `JOBS` / `MAX_JOBS` 控制），`glibc` 编译与全部组件的 `make install` 自动锁定为 `-j1`，临时文件输出至 `$WORKSPACE/tmp`，构建日志输出至 `$WORKSPACE/logs/lfs/`：

```bash
cd "$WORKSPACE"

# 查看全部 30 个构建阶段计划
bash scripts/lfs/run-lfs.sh --plan

# 按序完整构建第 5/6/7/8/10 章（交叉工具链 -> pass2 自举 -> systemd 系统 -> 4G ext4 镜像）
bash scripts/lfs/run-lfs.sh

# 如需单独重跑某一阶段（例如重新封装根文件系统镜像）：
rm -f build/lfs-stamps/chapter10-image.done
bash scripts/lfs/run-lfs.sh --only chapter10-image
```

### 3.3 使用构建完成的交叉工具链编译应用程序

```bash
cd "$WORKSPACE"
source scripts/lfs/00-env.sh
QEMU="$GNU_LFS/build/qemu-static/qemu-linx64"

# 静态链接 C 程序
"$LFS_TGT-gcc" -static app.c -o "$TMP_ROOT/app-static"
"$QEMU" "$TMP_ROOT/app-static"

# 动态链接 PIE C/C++ 程序
"$LFS_TGT-g++" -fPIE -pie app.cpp -o "$TMP_ROOT/app-pie"
"$QEMU" -L "$LFS" "$TMP_ROOT/app-pie"
```

> 若将已构建完成的工作区整体移动到新目录，首次运行任意脚本或执行 `make relocate` 时，`scripts/relocate-workspace.sh` 会自动更新交叉编译器 `specs` 与链接脚本中的路径前缀。

---

## 4. 启动 LinxISA LFS 系统镜像

构建完成后，可通过系统态 QEMU 启动生成的 `images/lfs-linx.img`（串口无头模式，按 `Ctrl-A X` 退出）：

```bash
cd "$WORKSPACE"
source config/versions.env
"$QEMU_SYSTEM" -machine virt -m 512M -smp 1 \
  -kernel build/lfs/boot/vmlinux-6.18.8-linx \
  -drive if=none,id=vd0,file=images/lfs-linx.img,format=raw,snapshot=on \
  -device virtio-blk-device,drive=vd0 \
  -netdev user,id=n0 -device virtio-net-device,netdev=n0 \
  -nographic -bios none \
  -append 'lpj=1000000 loglevel=4 console=ttyS0 earlycon panic=-1 root=/dev/vda rw init=/sbin/init'
```

- **登录凭据**：串口出现 `linx login:` 后输入账号 **`root`**、密码 **`linx`** 进入 `bash-5.3#`。
- **图形窗口串口终端**：宿主机具备 GTK 环境时，可将 `-nographic` 替换为 `-display gtk -serial vc:100Cx40C`。
- **持久化修改**：默认 `snapshot=on` 为只读快照模式；如需将镜像内操作写回磁盘，去掉 `,snapshot=on` 即可。

---

## 5. 发布包制作与校验

```bash
cd "$WORKSPACE"
make release-deps                        # 生成供 ./bootstrap.sh --from-release 使用的依赖归档包与 .sha256
make release                             # 在 $WORKSPACE/release/ 下生成 64 MiB 分卷包与 SHA256SUMS
bash scripts/make-release.sh --verify    # 校验发布包完整性
```
