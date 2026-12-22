# 最小用户态示例（Examples）

本目录提供最小可运行的 LinxISA（`linx64-unknown-linux-gnu`）用户态 C / C++ 示例，均采用 `BSD-3-Clause` 许可，不含任何宿主机绝对路径，供快速验证交叉编译、动静态链接、C++ 异常展开与 QEMU 用户态执行链路。

## 1. `hello.c`（C 静态与 PIE 动态链接验证）

```bash
source scripts/lfs/00-env.sh
QEMU="$GNU_LFS/build/qemu-static/qemu-linx64"

# 静态链接（亦可直接运行 make demos 生成 out/demos/hello）
"$LFS_TGT-gcc" -static examples/hello.c -o "$TMP_ROOT/hello-static"
"$QEMU" "$TMP_ROOT/hello-static"

# PIE 动态链接（依赖已构建的共享 glibc 与 /lib/ld-linux-linx64.so.1）
"$LFS_TGT-gcc" -fPIE -pie examples/hello.c -o "$TMP_ROOT/hello-pie"
"$QEMU" -L "$LFS" "$TMP_ROOT/hello-pie"
```

预期输出：`hello linx`。

## 2. `cxx_eh.cpp`（C++17 STL + RAII + 跨帧异常展开验证）

```bash
source scripts/lfs/00-env.sh
QEMU="$GNU_LFS/build/qemu-static/qemu-linx64"

# 宿主机交叉编译器静态链接（$LFS/tools/bin/$LFS_TGT-g++ 为第 5 章 --disable-shared 引导编译器）
"$LFS_TGT-g++" -static -O2 examples/cxx_eh.cpp -o "$TMP_ROOT/cxx_eh-static"
"$QEMU" "$TMP_ROOT/cxx_eh-static"

# 目标机原生阶段二编译器（/usr/bin/g++，启用 --enable-shared）支持静态与 PIE 动态链接（可在 chroot 或 QEMU 客户机内执行）
# g++ -O2 -fPIE -pie examples/cxx_eh.cpp -o /tmp/cxx_eh-pie && /tmp/cxx_eh-pie
```

预期输出依次包含 `tag:linx`、`guard:inner`、`caught:linx-eh`、`guard:outer` 与 `OK`。
