#!/bin/sh
# vps-security-monitor 一键安装脚本（Debian/Ubuntu/Alpine 通用）
# 用法：以 root 身份在服务器上执行 sh install.sh
# 做三件事：1) 装 fail2ban（自动封禁 SSH 爆破） 2) 装每日安全巡检脚本 3) 建巡检基线
# 64MB 小鸡也能跑：fail2ban 很轻，巡检脚本只是读日志。
set -e

echo "==> 检测系统"
if [ -f /etc/debian_version ]; then
  OS=debian
elif [ -f /etc/alpine-release ]; then
  OS=alpine
else
  OS=unknown
fi
echo "系统: $OS"

echo "==> 安装 rsyslog（写 /var/log/auth.log，fail2ban 和巡检都要读它）"
if [ "$OS" = "debian" ]; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq rsyslog >/dev/null 2>&1 && echo "rsyslog 已装" || echo "rsyslog 安装失败（稍后手动跑 apt-get install -y rsyslog 看报错）"
  if command -v systemctl >/dev/null 2>&1; then
    systemctl restart rsyslog >/dev/null 2>&1 || systemctl start rsyslog >/dev/null 2>&1 || true
  elif command -v service >/dev/null 2>&1; then
    service rsyslog restart >/dev/null 2>&1 || true
  fi
  [ -f /var/log/auth.log ] || touch /var/log/auth.log
fi

echo "==> 安装 fail2ban"
if [ "$OS" = "debian" ]; then
  apt-get install -y fail2ban || echo "fail2ban 安装失败——上面就是报错，贴给我看"
elif [ "$OS" = "alpine" ]; then
  apk add --no-cache fail2ban || echo "fail2ban 安装失败——上面就是报错，贴给我看"
else
  echo "未知系统，跳过 fail2ban，只装巡检脚本"
fi

# fail2ban 只封 SSH：5 分钟内 5 次失败就封 1 小时
if command -v fail2ban-server >/dev/null 2>&1; then
  mkdir -p /etc/fail2ban/jail.d
  cat > /etc/fail2ban/jail.d/sshd.conf <<'EOF'
[sshd]
enabled = true
port = ssh
filter = sshd
logpath = /var/log/auth.log
maxretry = 5
findtime = 300
bantime = 3600
EOF
  # Alpine 的日志在 /var/log/messages，Debian 在 /var/log/auth.log
  if [ "$OS" = "alpine" ]; then
    sed -i 's|logpath = /var/log/auth.log|logpath = /var/log/messages|' /etc/fail2ban/jail.d/sshd.conf
  fi
  if command -v systemctl >/dev/null 2>&1; then
    systemctl enable fail2ban >/dev/null 2>&1 || true
    systemctl restart fail2ban || systemctl start fail2ban || true
  elif command -v rc-service >/dev/null 2>&1; then
    rc-update add fail2ban default >/dev/null 2>&1 || true
    rc-service fail2ban restart || rc-service fail2ban start || true
  fi
  echo "fail2ban 已启动"
fi

echo "==> 安装每日巡检脚本"
cp security-daily.sh /usr/local/bin/security-daily.sh
chmod +x /usr/local/bin/security-daily.sh

echo "==> 建基线（用户列表、authorized_keys 指纹、监听端口）"
mkdir -p /var/lib/security-monitor
cut -d: -f1 /etc/passwd | sort > /var/lib/security-monitor/passwd.baseline
find /root /home -name authorized_keys 2>/dev/null | sort | xargs -r sha256sum > /var/lib/security-monitor/authkeys.baseline 2>/dev/null || true
(ss -ltnp 2>/dev/null || netstat -ltnp 2>/dev/null) | sort > /var/lib/security-monitor/ports.baseline

echo "==> 加 cron，每天 06:00 巡检"
CRONLINE="0 6 * * * /usr/local/bin/security-daily.sh >> /var/log/security-daily.log 2>&1"
if command -v crontab >/dev/null 2>&1; then
  (crontab -l 2>/dev/null | grep -v security-daily.sh; echo "$CRONLINE") | crontab -
  echo "cron 已加（crontab）"
elif [ -d /etc/crontabs ]; then
  echo "$CRONLINE" >> /etc/crontabs/root
  echo "cron 已加（/etc/crontabs/root，Alpine）"
elif [ -d /etc/cron.d ]; then
  echo "$CRONLINE" > /etc/cron.d/security-daily
  echo "cron 已加（/etc/cron.d）"
else
  echo "没找到 cron，巡检脚本已装好，手动跑：/usr/local/bin/security-daily.sh"
fi

echo "==> 立即跑一次巡检"
sh /usr/local/bin/security-daily.sh
echo
echo "完成。以后随时看报告：cat /var/log/security-daily.log"
echo "看 fail2ban 封了谁：fail2ban-client status sshd"
