## 变更说明

<!-- 说明本次改动的目标、原因与影响范围 -->

## 关联 Issue

Closes #

## 测试与验证

- [ ] `make static-check`
- [ ] `bash tests/test-note-tools.sh`
- [ ] 相关子系统回归（`binutils-test` / `gcc-test` / `cxx-eh-test` / `dynamic-test` / `chroot-test` / `systemd-boot-test`）

```text
<!-- 粘贴关键测试输出（请先确认无个人主机路径） -->
```

## 合规检查清单

- [ ] 补丁包含标准 `git format-patch` 头部与 `Signed-off-by`，补丁内新增文件已标注上游一致的 SPDX 许可头
- [ ] 新增原创脚本/工具/测试文件已标注 `SPDX-License-Identifier: BSD-3-Clause`
- [ ] 未提交任何预编译二进制、源码压缩包、本地缓存或临时日志
- [ ] 仓库全部文本不含宿主机个人绝对路径、主机名或私有凭据
- [ ] 未引入未在 `config/external-sources.tsv` 或 `config/upstream-repos.tsv` 锁定的外部下载
