# LFS 阶段脚本约定

每个阶段对应 `config/lfs-stages.tsv` 的一行，脚本路径为
`scripts/lfs/stages/<stage>.sh`。

## 契约

1. `#!/usr/bin/env bash` + `set -euo pipefail`。
2. 从 `scripts/lfs/00-env.sh` 获取环境（`LFS`、`LFS_TGT`、`LFS_SOURCES`、`LFS_SRC`、`LFS_BUILD`、`LFS_TOOLS`、`LFS_STAMPS`）。
3. **幂等**：已安装/已打补丁时打印 skip 并返回 0。
4. 日志写入 stdout/stderr；调度器重定向到工作区顶层 `$WORKSPACE/logs/lfs/<stage>.log`（`$LOGS_ROOT`）。
5. 失败返回非零；调度器记录 `fail` 并停止。
6. 产物写入 `$LFS`、`$LFS_BUILD`、`$LFS_STAMPS`；不要写只读资产。
7. 阶段脚本不得修改 `vendor/`（含 `vendor/lfs13.1sd/`，均为只读外部依赖根）。

## 阶段脚本清单

- `chapter05-binutils-pass1.sh`
- `chapter05-gcc-pass1.sh`
- `chapter05-linux-headers.sh`
- `chapter05-glibc.sh`
- `chapter05-libstdcxx.sh`
- `chapter06-*.sh`
- `chapter07-chroot.sh`
- `chapter08-system.sh`
- `chapter10-kernel.sh`
- `chapter10-image.sh`

## 当前状态

- ch5（5/5）、ch6（21/21）、`chapter07-chroot`、`chapter08-system`、
  `chapter10-kernel`、`chapter10-image` 全部 done（全表 30/30）。
- `chapter07-chroot.sh`：准备 chroot skeleton（`/bin -> usr/bin`、最小 `/etc`、
  清理遗留 `specs`），并在私有 user/mount/pid namespace 注册 binfmt_misc
  （静态 qemu-linx64），验证 chroot 内 bash、`gcc --sysroot=/` 动态 hello、ldd。
- `chapter08-system.sh`：systemd 依赖链（zlib/libcap/expat/pcre2/libxcrypt/
  util-linux/kmod/openssl/systemd/dbus）+ attr/acl/procps-ng/psmisc，以及
  shadow 4.20.2（无 PAM，`/usr/bin/login`+`/etc/shadow`，sha512-crypt）、
  iproute2 7.1.0（`ip`/`ss`/`tc`/`bridge`）、inetutils 2.8（`ping`/`ping6`/
  `ifconfig`/`telnet`/`traceroute`/`whois`/`logger`，`ping*`/`traceroute` setuid）；
  逐包 stamp 可续跑；先构建 systemd 再构建启用 `-Dsystemd=enabled` 的 dbus（安装
  `dbus.socket`/`dbus.service`），systemd `--version`/`systemctl --version` 在 qemu-user 下烟测。
  写入目标 gcc specs：`*libgcc` 补 `-lgcc_eh`、`*link` 补 `--eh-frame-hdr`、
  `*self_spec` 默认 `--sysroot=/`。
- `chapter10-image.sh`：调用 `scripts/lfs/rootfs-stage.sh`（裁剪交叉工具链/文档、保留目标
  gcc/g++ 开发环境并 strip-debug、rootfs-fix（含 `/usr/bin/cc`、serial-getty 真实登录
  root/linx、`/etc/shadow`/`securetty`/`nsswitch.conf`/`resolv.conf`/`protocols`/`services`、
  systemd-networkd 与 `10-eth0.network` 10.0.2.15/24）、hwdb、PTO note 184B 规范化）→
  `mke2fs -t ext4 -d root.tar` 4G 镜像 `images/lfs-linx.img`（uid/gid 0；staging 670M）→
  `e2fsck -fn` + `debugfs` 断言（含 gcc/g++/cc、cc1/cc1plus、头文件、静态库）+ 镜像内
  note `--check` → QEMU `-kernel` bash-init 冒烟（`CHAPTER10_IMAGE_BOOT_OK`、`reboot: Power down`，exit=0）。
- `tests/test-systemd-boot.sh`（`make systemd-boot-test`）：QEMU 启动 systemd 镜像，
  验证无 Oops、Login Prompts、Serial Getty、D-Bus active、`systemd-logind` active
  (running)+seat0、`is-system-running=running`、serial-getty 经 `/bin/login` 以 root/linx
  登录进入 bash 并执行命令（10/10 PASS）。
