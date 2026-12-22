# 工作区目录层次与最小文件治理规范（V0.7.0）

> - **适用版本**：[`V0.7.0`](../VERSION)
> - **上游源码引导与双模式依赖说明**：[`bootstrap-dependencies.md`](bootstrap-dependencies.md) 与 [`../config/upstream-repos.tsv`](../config/upstream-repos.tsv)

本文定义仓库根目录（`$WORKSPACE`）的扁平化目录层次、Git 纯文本追踪边界与构建产物隔离规则。

---

## 1. 仓库静态目录布局

版本库自身**100% 仅追踪纯文本核心工程文件与补丁，不预置任何二进制成品**；外部构建依赖统一由根目录 `./bootstrap.sh --from-source`（从锁定官方仓库编译）或 `./bootstrap.sh --from-release`（从 GitHub Release 下载）生成至 `.gitignore` 忽略目录：

```text
<repo-root>/                        # 仓库根目录（$WORKSPACE，Git 仓库根）
├── .gitignore / .gitattributes / .editorconfig
├── .github/                        # GitHub Actions 离线 CI（ci.yml）与 Issue / PR 社区模板
├── LICENSE                         # 本工程原创部分主许可证（BSD-3-Clause）
├── NOTICE                          # 12 类第三方上游组件来源、锁定提交、许可证与免责声明
├── LICENSES/                       # 仓内引用全部 8 套开源许可证标准原文（*.txt）
├── CITATION.cff                    # 学术引用元数据（CFF 1.2.0）
├── SECURITY.md / CONTRIBUTING.md / CHANGELOG.md
├── VERSION                         # 工程版本号（V0.7.0）
├── bootstrap.sh                    # 双模式基础依赖引导入口（--from-source / --from-release）
├── Makefile                        # 统一离线静态审计、引导、构建、回归与发布入口
├── README.md                       # 中英双语工程总览与三步快速开始
├── linx-gnu-lfs-plan.md            # 顶层总体技术规划书（架构约束、移植设计、路线与风险）
├── linx-gnu-lfs-stage.md           # 顶层工程阶段完成度评估书（P0-P6 / G0-G10 实证与已知边界）
├── config/
│   ├── versions.env                # 相对路径动态推导、自适应 JOBS/BOOTSTRAP_JOBS 与 Release 配置
│   ├── components.lock             # 策略锁、上游 40 位 Commit 锁、宿主工具清单与组件版本锁
│   ├── upstream-repos.tsv          # 官方公开 Git 仓库 URL 与锁定 Commit SHA 清单
│   ├── external-sources.tsv        # 全部 39 个 LFS 13.1 官方源码包 HTTPS URL 与 SHA-256 核验表
│   ├── lfs-stages.tsv              # LFS 第 5~10 章 30 个构建阶段定义表
│   ├── other-projects.deny         # R1 外部路径隔离附加禁止词列表
│   ├── isa/linxisa-v0.58.json      # 纯文本 LinxISA v0.58.6 机器可读指令集规范表（773 forms）
│   └── kernel/config-linx-fixed    # 纯文本 Linux 6.18.8 基线内核配置文件
├── patches/                        # binutils / gcc / glibc / kernel / qemu / llvm / musl / systemd / libcap 33 个标准补丁
├── scripts/                        # 模块化引导脚本（bootstrap/*.sh）、门禁、组件构建、LFS 30 阶段流水线与路径中性打包脚本
├── examples/                       # 最小可运行 C（hello.c）与 C++17 异常（cxx_eh.cpp）示例
├── tests/                          # 等价性核验、工具链、PTO Note、chroot、systemd 与 myrelf.c 回归套件
├── tools/                          # ISA JSON 摘要/opcode、binutils/GCC 表与 LFS 包清单生成器
├── docs/                           # 技术架构（architecture.md）、构建指南（building.md）、状态（status.md）、psABI 与专题说明
├── manifest/                       # LFS 94 软件包适配分类清单
├── vendor/                         # [引导生成，Git 忽略] lfs13.1sd/ 官方源码包池与从源码编译/导入的基础依赖
└── src/                            # [引导生成，Git 忽略] 干净内核源码树与零异构二进制的 QEMU 源码树
```

---

## 2. Git 追踪边界与运行时产物清理规则

1. **100% 纯文本入库原则**：由 `.gitignore` 严格保证，Git 仅追踪纯文本工程代码、补丁、纯文本配置、最小示例/测试语料及文档；`/vendor/`、`/src/`、`/build/`、`/out/`、`/images/`、`/experiments/`、`/logs/`、`/tmp/`、`/release/` 均被自动忽略，不纳入 Git 提交树。
2. **运行时生成目录隔离**：执行构建或回归测试时，脚本按需创建 `$WORKSPACE/{logs,tmp,release,build,out,images,experiments}`（全部位于 `.gitignore` 忽略范围内）。
3. **一键清理编译中间产物**：任何构建或测试结束后，删除上述运行时目录：
   ```bash
   rm -rf logs tmp release build out images experiments src/binutils-* src/gcc-* src/glibc-*
   ```
   即可保留已就绪的 `vendor/` 与 `src/{linux-6.18.8-linx,qemu-linx}` 基础引导环境并回到零编译产物的纯净工作态。
