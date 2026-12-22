# 贡献指南（Contributing Guide）

感谢参与 **LinxISA GNU Toolchain** 项目。提交代码、补丁或文档改动前，请阅读并遵循以下工程与合规约定。

## 1. 开发流程

1. 从 `main` 创建主题分支并保持每次提交职责单一。
2. 修改后在本地运行与 GitHub Actions CI 一致的离线静态门禁：

   ```bash
   make static-check
   python3 -m py_compile scripts/*.py tools/*.py
   bash tests/test-note-tools.sh
   ```

3. 如新增或修改 `patches/<component>/*.patch`，须采用标准 `git format-patch` 头部（`From:` / `Date:` / `Subject:` / `Signed-off-by:` / `---`），并在提交信息中附上 `Signed-off-by: Name <email>`（DCO 1.1）。
4. 所有仓内新增原创脚本、生成器、配置与测试源码须在顶部携带 `SPDX-License-Identifier: BSD-3-Clause`；补丁及补丁内新增源码文件须携带与对应上游项目一致的 `SPDX-License-Identifier` 或版权头：
   - `patches/binutils/`、`patches/gcc/`：`GPL-3.0-or-later`（`libgcc`/`libstdc++` 运行时文件附加 `GCC-exception-3.1`）
   - `patches/glibc/`、`patches/systemd/`：`LGPL-2.1-or-later`
   - `patches/kernel/`：`GPL-2.0-only`
   - `patches/qemu/`：`GPL-2.0-or-later`
   - `patches/llvm/`：`Apache-2.0 WITH LLVM-exception`
   - `patches/musl/`：`MIT`
   - `patches/libcap/`：`BSD-3-Clause OR GPL-2.0-only`
   派生自上游的文件必须完整保留原版权与许可证声明。

## 2. 基于原版源码包生成标准补丁的流程

`vendor/lfs13.1sd/` 中的官方源码包与 `vendor/` 基线为只读资产，不得直接就地修改。制作或更新补丁的标准步骤如下：

```bash
# 1. 在仓库内 tmp/ 解压到隔离可写工作树
mkdir -p tmp/patch-work
tar -xf vendor/lfs13.1sd/binutils-2.47.tar.xz -C tmp/patch-work
cd tmp/patch-work/binutils-2.47
git init && git add -A && git commit -m "upstream binutils-2.47"

# 2. 完成修改并拆分为原子提交（附 DCO Signed-off-by）
git add <files>
git commit -s -m "linx: ..."

# 3. 导出标准补丁至 patches/<component>/
git format-patch --stdout -1 > ../../../patches/binutils/0001-linx-port.patch

# 4. 返回仓库根目录清理临时工作树并运行干跑校验
cd ../../..
rm -rf tmp/patch-work
make static-check
```

## 3. 合规与路径/并发红线（R1–R3）

- **100% 纯文本入库**：严禁向 Git 提交任何预编译二进制、源码压缩包（`vendor/`）、解包源码树（`src/`）、编译产物（`build/`、`out/`、`images/`）或日志与临时文件（`logs/`、`tmp/`、`release/`）。
- **零硬编码宿主路径**：所有脚本必须通过自身相对路径推导工作区根 `$WORKSPACE`，仓库任何文本文件（含补丁、配置、文档与提交说明）均严禁写入个人机器家目录绝对路径、主机名或私有凭据。
- **外部源码可溯源（R1）**：所有上游 Git 仓库在 [`config/upstream-repos.tsv`](config/upstream-repos.tsv) 中锁定公开 HTTPS URL 与 40 位 Commit SHA；所有官方源码压缩包在 [`config/external-sources.tsv`](config/external-sources.tsv) 中登记 HTTPS URL 与 64 位 SHA-256。
- **分步受控并发与临时目录隔离（R3）**：编译并发自适应宿主核心数（`JOBS=${JOBS:-$(nproc)}`，支持 `MAX_JOBS` 上限；引导阶段 `BOOTSTRAP_JOBS<=8` 且 `LLVM_PARALLEL_LINK_JOBS=1`；`glibc` 编译与全部组件的 `make install` 强制 `-j1`）。所有临时文件必须落入 `$WORKSPACE/tmp`，禁止写入系统 `/tmp`。

## 4. 按子系统的回归测试要求

- 修改引导脚本或上游锁定清单：运行 `./bootstrap.sh --from-source`、`make env-check`、`make assets`。
- 修改 `binutils` 补丁或生成器：运行 `make binutils-test`（25 项）与 `make pto-note-test`（22 项）。
- 修改 `gcc` 后端或 `libstdc++`：运行 `make gcc-test`（29 项）与 `make cxx-eh-test`（3 项）。
- 修改 `glibc` 或动态链接器：运行 `make dynamic-test`（3 项）与 `make elf-test`。
- 修改 `qemu`、内核或 LFS 系统/镜像阶段：运行 `make chroot-test`（4 项）与 `make systemd-boot-test`（10 项）。

## 5. 提交信息与贡献许可

提交信息请采用简洁祈使句标题并附上 `Signed-off-by`：

```text
binutils: fix HI20/LO12 relocation pairing for PIE

Explain the root cause, affected components, and verification tests run.
Signed-off-by: Name <email>
```

提交贡献即表示您同意以 [`BSD-3-Clause`](LICENSE) 许可本工程原创部分，并同意针对第三方上游组件的补丁改动沿用对应上游许可证（详见 [`NOTICE`](NOTICE) 与 [`LICENSES/`](LICENSES/)）。
