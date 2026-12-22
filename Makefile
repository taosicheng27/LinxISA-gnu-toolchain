# SPDX-License-Identifier: BSD-3-Clause
SHELL := /bin/bash
ROOT := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

.PHONY: help version static-check bootstrap-source bootstrap-release bootstrap-verify \
        check env-check relocate release release-deps ext-fetch assets isa demos manifest \
        note-check note-fix pto-note-test qemu-static qemu-system kernel-intc-off \
        psabi clean-logs binutils binutils-test gcc gcc-test cxx-eh-test \
        dynamic-test chroot-test systemd-boot-test elf-test

help:
	@printf '%s\n' \
	  'make version          显示当前工程版本号（VERSION）' \
	  'make static-check     离线静态合规门禁（策略/语法/补丁头部/SPDX/零路径泄漏，无需外部缓存）' \
	  'make bootstrap-source 从官方上游锁定 Commit 与 39 个官方源码包全量拉取并编译基础依赖' \
	  'make bootstrap-release 从 GitHub Release 下载校验 4 个模块化基础依赖归档包' \
	  'make bootstrap-verify 对比新构建依赖与对照基线的一致性（test-bootstrap-equivalence.sh）' \
	  'make release-deps     打包并执行路径中性审计供 --from-release 使用的 4 个依赖归档包' \
	  'make check            策略 + 资产 + note + ISA + binutils + cc1 + C++ EH + 动态链接回归' \
	  'make env-check        R1-R3：工作区边界/39 包哈希校验/LinxISA GNU 工具链来源/分步并发' \
	  'make relocate         异地目录移动后同步已构建工具链 specs 与元数据路径' \
	  'make release          生成当前版本（V0.7.0）无 Git 依赖分卷发布包' \
	  'make ext-fetch        R1 联网获取上游包：URL=... SHA256=... DEST=... PURPOSE=...（需 ALLOW_NETWORK=1）' \
	  'make assets           只读基线资产与源码包池完整性检查' \
	  'make isa              从 ISA JSON 生成指令集摘要与 opcode 表' \
	  'make demos            使用交叉编译器编译 examples/hello.c 到 out/demos/hello' \
	  'make manifest         校验/更新 LFS 软件包适配分类清单' \
	  'make note-check       clang / 内核 / glibc .note.pto.isa 一致性检查' \
	  'make pto-note-test    PTO ISA note 规范化（184B）回归验证' \
	  'make qemu-static      从 src/qemu-linx 构建静态用户态 qemu-linx64' \
	  'make qemu-system      从 src/qemu-linx 构建系统态 qemu-system-linx64' \
	  'make binutils         构建独立宿主机 Linx GNU binutils' \
	  'make binutils-test    binutils 编码差分 + 端到端链接回归（25 项）' \
	  'make gcc              构建独立宿主机 Linx GNU GCC（cc1）' \
	  'make gcc-test         cc1 端到端与 ABI 混链回归（29 项）' \
	  'make cxx-eh-test      C++ 异常展开与 landing pad 回归（3 项）' \
	  'make dynamic-test     共享 glibc 动态链接与 PIE 回归（3 项）' \
	  'make chroot-test      binfmt_misc + chroot 动态执行回归（4 项）' \
	  'make systemd-boot-test QEMU systemd 完整启动与真实登录验证（10 项）' \
	  'make elf-test         ELF 结构与重定位解析综合回归（tests/myrelf.c）'

check: env-check assets note-check isa manifest binutils-test gcc-test cxx-eh-test dynamic-test

version:
	@cat "$(ROOT)/VERSION"

static-check:
	bash "$(ROOT)/scripts/check-policy.sh" --static
	bash "$(ROOT)/scripts/check-assets.sh" --static

env-check:
	bash "$(ROOT)/scripts/check-policy.sh"

relocate:
	bash "$(ROOT)/scripts/relocate-workspace.sh" --force

release:
	bash "$(ROOT)/scripts/make-release.sh"

release-deps:
	bash "$(ROOT)/scripts/make-release.sh" --deps-only

bootstrap-source:
	bash "$(ROOT)/bootstrap.sh" --from-source

bootstrap-release:
	bash "$(ROOT)/bootstrap.sh" --from-release

bootstrap-verify:
	bash "$(ROOT)/tests/test-bootstrap-equivalence.sh"

ext-fetch:
	@test -n "$(URL)" -a -n "$(SHA256)" -a -n "$(DEST)" -a -n "$(PURPOSE)" || \
	  (echo "usage: make ext-fetch URL=https://... SHA256=<64-hex> DEST=<workspace-relative path> PURPOSE='R1 ...' [ALLOW_NETWORK=1]" >&2; exit 2)
	ALLOW_NETWORK="$${ALLOW_NETWORK:-0}" bash "$(ROOT)/scripts/fetch-external.sh" \
	  --url "$(URL)" --sha256 "$(SHA256)" --dest "$(DEST)" --purpose "$(PURPOSE)"

assets:
	bash "$(ROOT)/scripts/check-assets.sh"

isa:
	python3 "$(ROOT)/tools/gen_linx_isa.py" --isa "$$(bash -c 'source $(ROOT)/config/versions.env; echo $$ISA_JSON')" --out "$(ROOT)/out"

demos:
	@set -e; \
	source "$(ROOT)/config/versions.env"; \
	gcc="$$LFS/tools/bin/$$LFS_TGT-gcc"; \
	if [[ ! -x "$$gcc" ]]; then \
	  echo "missing cross compiler: $$gcc (run scripts/lfs/run-lfs.sh first)" >&2; \
	  exit 1; \
	fi; \
	mkdir -p "$$GNU_LFS/out/demos"; \
	"$$gcc" -static "$(ROOT)/examples/hello.c" -o "$$GNU_LFS/out/demos/hello"; \
	echo "built out/demos/hello"

manifest:
	python3 "$(ROOT)/tools/make_lfs_manifest.py" --md5sums "$$(bash -c 'source $(ROOT)/config/versions.env; echo $$LFS_PACKAGES')/md5sums" --out "$(ROOT)/manifest/lfs-packages.tsv"

note-check:
	python3 "$(ROOT)/scripts/check-note-identity.py"

note-fix:
	@test -n "$(GLIBC_ROOT)" || (echo "usage: make note-fix GLIBC_ROOT=/path/to/glibc" >&2; exit 2)
	python3 "$(ROOT)/scripts/fix-glibc-note.py" --glibc-root "$(GLIBC_ROOT)"

pto-note-test:
	bash "$(ROOT)/tests/test-pto-note-normalize.sh"

qemu-static:
	bash "$(ROOT)/scripts/build-qemu-static.sh"

qemu-system:
	bash "$(ROOT)/scripts/build-qemu-system.sh"

kernel-intc-off:
	bash "$(ROOT)/scripts/kernel-intc-off.sh"

binutils:
	bash "$(ROOT)/scripts/build-binutils.sh"

binutils-test: binutils
	bash "$(ROOT)/tests/test-binutils.sh"

gcc:
	bash "$(ROOT)/scripts/build-gcc.sh"

gcc-test: gcc
	bash "$(ROOT)/tests/test-gcc-cc1.sh"

cxx-eh-test:
	bash "$(ROOT)/tests/test-cxx-eh.sh"

dynamic-test:
	bash "$(ROOT)/tests/test-dynamic-hello.sh"

chroot-test:
	bash "$(ROOT)/tests/test-chroot-dynamic.sh"

systemd-boot-test:
	bash "$(ROOT)/tests/test-systemd-boot.sh"

elf-test:
	bash "$(ROOT)/tests/test-myrelf.sh"

psabi:
	@echo "docs/psabi/linx64-elf-abi.md"

clean-logs:
	rm -f "$$(bash -c 'source $(ROOT)/config/versions.env; echo $$LOGS_ROOT')"/*.log
