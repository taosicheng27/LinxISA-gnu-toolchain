#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# 固化 systemd 启动所需的最小 rootfs 系统配置到 $LFS（幂等）：
#   - systemd 运行账号/组（network/resolve/timesync/oom/journal-access）
#   - /etc/fstab、/etc/machine-id、/etc/hostname
#   - /sbin/init、/usr/sbin/init、/usr/sbin/agetty 符号链接
#   - serial-getty@ttyS0 login drop-in（agetty -> /bin/login；root/linx）
#   - /etc/shadow（root 密码）、/etc/securetty、/etc/nsswitch.conf、/etc/resolv.conf
#   - /etc/systemd/network/10-eth0.network（QEMU user-net 静态 IPv4）
#   - mask systemd-journal-flush.service（规避 varlink flush 挂起）
#   - 刷新 /etc/.updated、/usr/.updated（避免 Update is Completed 超时）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=./00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

TARGET="${1:-$LFS}"
require_dir "$TARGET"

write_if_missing() {
  local path="$1"
  if [[ ! -e "$path" ]]; then
    mkdir -p "$(dirname "$path")"
    cat >"$path"
    log "created $path"
  fi
}

append_missing_user() {
  local file="$1" name="$2" entry="$3"
  if ! grep -q "^${name}:" "$file"; then
    printf '%s\n' "$entry" >>"$file"
    log "appended user $name to $file"
  fi
}

append_missing_group() {
  local file="$1" name="$2" entry="$3"
  if ! grep -q "^${name}:" "$file"; then
    printf '%s\n' "$entry" >>"$file"
    log "appended group $name to $file"
  fi
}

# --- 1. systemd 账号与组 ---------------------------------------------------
write_if_missing "$TARGET/etc/passwd" <<'EOF'
root:x:0:0:root:/root:/bin/bash
EOF
write_if_missing "$TARGET/etc/group" <<'EOF'
root:x:0:
EOF

append_missing_user "$TARGET/etc/passwd" systemd-network \
  'systemd-network:x:192:192:systemd Network Management:/:/bin/false'
append_missing_user "$TARGET/etc/passwd" systemd-resolve \
  'systemd-resolve:x:193:193:systemd Resolver:/:/bin/false'
append_missing_user "$TARGET/etc/passwd" systemd-timesync \
  'systemd-timesync:x:194:194:systemd Time Synchronization:/:/bin/false'
append_missing_user "$TARGET/etc/passwd" systemd-oom \
  'systemd-oom:x:195:195:systemd Userspace OOM Killer:/:/bin/false'
append_missing_user "$TARGET/etc/passwd" systemd-journal-access \
  'systemd-journal-access:x:196:190:systemd Journal Access:/:/bin/false'

append_missing_group "$TARGET/etc/group" systemd-journal 'systemd-journal:x:190:'
append_missing_group "$TARGET/etc/group" systemd-network 'systemd-network:x:192:'
append_missing_group "$TARGET/etc/group" systemd-resolve 'systemd-resolve:x:193:'
append_missing_group "$TARGET/etc/group" systemd-timesync 'systemd-timesync:x:194:'
append_missing_group "$TARGET/etc/group" systemd-oom 'systemd-oom:x:195:'

# D-Bus system bus user (dbus-daemon --system and dbus.service run as messagebus).
append_missing_user "$TARGET/etc/passwd" messagebus \
  'messagebus:x:100:101:System Message Bus:/run/dbus:/bin/false'
append_missing_group "$TARGET/etc/group" messagebus 'messagebus:x:101:'

# --- 2. 基础 /etc 文件 -----------------------------------------------------
write_if_missing "$TARGET/etc/fstab" <<'EOF'
proc /proc proc defaults 0 0
sysfs /sys sysfs defaults 0 0
devpts /dev/pts devpts gid=5,mode=620 0 0
tmpfs /tmp tmpfs defaults 0 0
tmpfs /run tmpfs mode=0755 0 0
EOF
write_if_missing "$TARGET/etc/machine-id" <<'EOF'
0123456789abcdef0123456789abcdef
EOF
write_if_missing "$TARGET/etc/hostname" <<'EOF'
linx
EOF
write_if_missing "$TARGET/etc/hosts" <<'EOF'
127.0.0.1 localhost linx
::1       localhost
EOF

# --- 3. 启动/登录符号链接 --------------------------------------------------
mkdir -p "$TARGET/sbin" "$TARGET/usr/sbin"
ln -sfn ../usr/lib/systemd/systemd "$TARGET/sbin/init"
ln -sfn ../lib/systemd/systemd "$TARGET/usr/sbin/init"
ln -sfn ../../sbin/agetty "$TARGET/usr/sbin/agetty"
# 开发环境：make 等构建系统默认调用 cc，提供标准 cc -> gcc 符号链接。
if [[ -e "$TARGET/usr/bin/gcc" ]]; then
  ln -sfn gcc "$TARGET/usr/bin/cc"
fi

# --- 3.1 D-Bus 系统总线运行目录/机器 ID -----------------------------------
mkdir -p "$TARGET/run/dbus" "$TARGET/var/lib/dbus"
chmod 0755 "$TARGET/run/dbus" "$TARGET/var/lib/dbus"
ln -sfn /etc/machine-id "$TARGET/var/lib/dbus/machine-id"

# --- 4. 串口登录 drop-in（agetty -> /bin/login，root/linx）----------------
# root 口令为测试口令 "linx"（sha512-crypt，libxcrypt 验证通过）。
dropin_dir="$TARGET/etc/systemd/system/serial-getty@ttyS0.service.d"
mkdir -p "$dropin_dir"
rm -f "$dropin_dir/autologin.conf"
cat >"$dropin_dir/login.conf" <<'EOF'
[Service]
ExecStart=
ExecStart=-/usr/sbin/agetty --noreset --noclear --keep-baud 115200,57600,38400,9600 - ${TERM}
EOF

# --- 4.1 登录账号与认证文件 ------------------------------------------------
if [[ ! -e "$TARGET/etc/shadow" ]] || ! grep -q '^root:' "$TARGET/etc/shadow"; then
  mkdir -p "$TARGET/etc"
  printf '%s\n' 'root:$6$linxsalt$ETOlDIoDjWO95OMNiq.CCefQuOO3Z64yk4miILdYZpLEfTZ9KI6XohJ3DiYPdqgaekkTypHhNFm6hecK9owzl0:20809:0:99999:7:::' >"$TARGET/etc/shadow"
  chmod 0640 "$TARGET/etc/shadow"
  log "created $TARGET/etc/shadow (root password: linx)"
fi
write_if_missing "$TARGET/etc/securetty" <<'EOF'
console
tty0
ttyS0
EOF
write_if_missing "$TARGET/etc/nsswitch.conf" <<'EOF'
passwd: files
group: files
shadow: files
hosts: files dns
networks: files
protocols: files
services: files
ethers: files
rpc: files
EOF
write_if_missing "$TARGET/etc/resolv.conf" <<'EOF'
nameserver 10.0.2.3
EOF
# /etc/protocols 与 /etc/services：ping/ss 等依赖协议号解析（缺 /etc/protocols
# 时 ping 报 unknown protocol icmp）；LFS 精简镜像未带这两个文件，这里补齐。
write_if_missing "$TARGET/etc/protocols" <<'EOF'
ip	0	IP		# internet protocol
icmp	1	ICMP		# internet control message protocol
igmp	2	IGMP		# internet group management protocol
tcp	6	TCP		# transmission control protocol
udp	17	UDP		# user datagram protocol
ipv6	41	IPv6		# IPv6
ipv6-icmp 58	IPv6-ICMP	# ICMP for IPv6
EOF
write_if_missing "$TARGET/etc/services" <<'EOF'
echo		7/tcp
echo		7/udp
ssh		22/tcp
ssh		22/udp
telnet		23/tcp
telnet		23/udp
domain		53/tcp		nameserver dns
domain		53/udp		nameserver dns
bootps		67/udp
bootpc		68/udp
http		80/tcp		www		# WorldWideWeb HTTP
http		80/udp		www
https		443/tcp
https		443/udp
EOF

# --- 4.2 网络配置（QEMU user net：guest 10.0.2.15/24，gw 10.0.2.2，DNS 10.0.2.3）
mkdir -p "$TARGET/etc/systemd/network"
cat >"$TARGET/etc/systemd/network/10-eth0.network" <<'EOF'
[Match]
Name=eth0

[Network]
Address=10.0.2.15/24
Gateway=10.0.2.2
DNS=10.0.2.3
EOF

# --- 4.3 启用 systemd-networkd（仅 networkd，不启用 systemd-resolved）--------
# 离线建立与 `systemctl enable systemd-networkd.service` 等价的 want 符号链接。
# 注意：不启用 systemd-resolved —— 其 Type=notify 启动在本内核上会反复超时
# 并阻塞 sysinit.target（实测 “A start job is running for Network Name
# Resolution” 循环）；DNS 由静态 /etc/resolv.conf 提供。
if [[ -f "$TARGET/usr/lib/systemd/system/systemd-networkd.service" ]]; then
  mkdir -p "$TARGET/etc/systemd/system/multi-user.target.wants" \
           "$TARGET/etc/systemd/system/sockets.target.wants" \
           "$TARGET/etc/systemd/system/sysinit.target.wants"
  ln -sfn /usr/lib/systemd/system/systemd-networkd.service \
    "$TARGET/etc/systemd/system/multi-user.target.wants/systemd-networkd.service"
  for sock in systemd-networkd.socket systemd-networkd-varlink.socket \
              systemd-networkd-varlink-metrics.socket; do
    if [[ -f "$TARGET/usr/lib/systemd/system/$sock" ]]; then
      ln -sfn "/usr/lib/systemd/system/$sock" \
        "$TARGET/etc/systemd/system/sockets.target.wants/$sock"
    fi
  done
  if [[ -f "$TARGET/usr/lib/systemd/system/systemd-network-generator.service" ]]; then
    ln -sfn /usr/lib/systemd/system/systemd-network-generator.service \
      "$TARGET/etc/systemd/system/sysinit.target.wants/systemd-network-generator.service"
  fi
  # 清理可能遗留的 resolved 启用链接（若存在）。
  rm -f "$TARGET/etc/systemd/system/sysinit.target.wants/systemd-resolved.service" \
        "$TARGET/etc/systemd/system/dbus-org.freedesktop.resolve1.service"
fi

# --- 5. mask systemd-journal-flush（varlink flush 挂起）--------------------
mkdir -p "$TARGET/etc/systemd/system"
ln -sfn /dev/null "$TARGET/etc/systemd/system/systemd-journal-flush.service"

# --- 6. 刷新 .updated 时间戳（避免 systemd Update is Completed 等待）-------
touch -d '2030-01-01 00:00:00 UTC' "$TARGET/etc/.updated" "$TARGET/usr/.updated"

log "rootfs fixes applied to $TARGET"
