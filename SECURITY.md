# 安全策略（Security Policy）

## 支持版本

| 版本 | 支持状态 |
|---|---|
| `V0.7.0`（最新公开发布版） | 支持 |
| 未打标签或历史开发分支 | 不支持 |

## 报告安全问题

请通过以下任一私密方式报告安全问题，**切勿通过公开 Issue 披露未修复漏洞**：

- 邮件：`taosicheng2001@gmail.com`
- 仓库托管平台的 **GitHub Private Vulnerability Reporting** 私密报告渠道

报告建议包含：

- 受影响版本或 Commit SHA、最小复现步骤与潜在影响范围；
- 最小化日志或命令输出（**提交前请务必移除任何个人主机路径、用户名或私有凭据**）；
- 如适用，建议的修复方向。

我们会在确认后尽快评估并发布修复补丁，相关变更将同步记录至 [`CHANGELOG.md`](CHANGELOG.md)。

## 安全边界与关注范围

本项目是源码引导、交叉工具链构建与发布打包基础设施集合，安全关注范围包括：

- [`bootstrap.sh`](bootstrap.sh)、[`scripts/bootstrap/00-fetch-sources.sh`](scripts/bootstrap/00-fetch-sources.sh) 与 [`scripts/fetch-external.sh`](scripts/fetch-external.sh) 的 SHA-256 / 40 位 Git Commit 校验及 `ALLOW_NETWORK=1` 门禁是否可被绕过；
- [`config/external-sources.tsv`](config/external-sources.tsv) 与 [`config/upstream-repos.tsv`](config/upstream-repos.tsv) 的下载源完整性校验；
- [`scripts/check-policy.sh`](scripts/check-policy.sh) 静态合规门禁与 [`scripts/make-release.sh`](scripts/make-release.sh) 归档路径泄漏审计是否完备；
- 构建脚本对输入源码/补丁的路径边界与 `$WORKSPACE/tmp` 临时目录隔离。

以下情况通常不在本仓库安全范围内：上游 GNU（Binutils/GCC/glibc）、Linux 内核、LLVM、QEMU、musl、systemd 等项目自身的通用漏洞（请直接向对应上游社区报告），或用户自行引入未验证第三方源码/补丁构建产生的风险。

## 安全加固建议

- 首次克隆后优先执行离线静态门禁 `make static-check`；
- 始终通过 `./bootstrap.sh --from-source`（校验锁定 Commit 与官方包 SHA-256）或 `./bootstrap.sh --from-release`（校验 `SHA256SUMS` 固定指纹）准备基础构建环境；
- 制作与分发任何预构建归档包前，运行 `make release-deps` / `bash scripts/make-release.sh --verify` 完成路径中性与哈希核验。
