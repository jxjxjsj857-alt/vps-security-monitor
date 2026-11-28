#!/bin/sh
# security-daily.sh 每日安全巡检：失败登录、成功登录、新用户、authorized_keys 变化、异常监听端口
# 输出到 stdout；由 cron 追加到 /var/log/security-daily.log
# 兼容 Debian/Ubuntu（/var/log/auth.log + systemd）和 Alpine（/var/log/messages）

DATE=$(date '+%Y-%m-%d %H:%M')
BASE=/var/lib/security-monitor
echo "===== $DATE 安全巡检 ====="

# --- 日志来源：优先 auth.log/messages，没有就用 systemd journal ---
LOG=""
[ -f /var/log/auth.log ] && LOG=/var/log/auth.log
[ -z "$LOG" ] && [ -f /var/log/messages ] && LOG=/var/log/messages
TODAY=$(date '+%b %e')

# 输出今天的 sshd 日志行（文件或 journal 二选一）
today_ssh() {
  if [ -n "$LOG" ]; then
    grep "$TODAY" "$LOG" 2>/dev/null
  elif command -v journalctl >/dev/null 2>&1; then
    journalctl -u ssh --since today --no-pager -o cat 2>/dev/null
  fi
}

# --- 1. SSH 爆破：失败登录统计（只看当天） ---
echo "--- 1. 失败登录（今天） ---"
if [ -n "$LOG" ] || command -v journalctl >/dev/null 2>&1; then
  FAILED=$(today_ssh | grep -ci 'Failed password')
  echo "失败次数: $FAILED"
  if [ "$FAILED" -gt 0 ]; then
    echo "攻击最多的 IP（前 10）："
    today_ssh | grep 'Failed password' | grep -oE 'from [0-9.]+' | awk '{print $2}' | sort | uniq -c | sort -rn | head -10
  fi
else
  echo "没找到 auth.log、messages，也没有 journalctl，跳过（装个 rsyslog 就有了：apt-get install -y rsyslog）"
fi
if command -v fail2ban-client >/dev/null 2>&1; then
  echo "fail2ban 当前封禁："
  fail2ban-client status sshd 2>/dev/null | grep -E 'Currently banned|Total banned' || echo "（fail2ban 未运行）"
fi

# --- 2. 成功登录（今天） ---
echo "--- 2. 成功登录（今天） ---"
if [ -n "$LOG" ] || command -v journalctl >/dev/null 2>&1; then
  today_ssh | grep 'Accepted ' | sed 's/.*Accepted \([a-z]*\) for \([^ ]*\) from \([^ ]*\).*/\1 \2 <- \3/' | sort | uniq -c | sort -rn | head -10
  SUCC=$(today_ssh | grep -c 'Accepted ')
  [ "$SUCC" -eq 0 ] && echo "今天无人成功登录"
else
  echo "跳过（无日志）"
fi
echo "最近 10 次登录记录（last）："
last -n 10 2>/dev/null | head -12 || echo "（无 last 记录）"

# --- 3. 新用户 ---
echo "--- 3. 用户列表变化 ---"
if [ -f "$BASE/passwd.baseline" ]; then
  cut -d: -f1 /etc/passwd | sort > /tmp/passwd.now
  NEWU=$(comm -13 "$BASE/passwd.baseline" /tmp/passwd.now)
  if [ -n "$NEWU" ]; then echo "!! 新增用户：$NEWU"; else echo "无新增用户"; fi
else
  echo "无基线，先建：cut -d: -f1 /etc/passwd | sort > $BASE/passwd.baseline"
fi

# --- 4. authorized_keys 变化（有人偷偷加了免密登录钥匙 = 已被攻破的信号） ---
echo "--- 4. authorized_keys 变化 ---"
if [ -f "$BASE/authkeys.baseline" ]; then
  find /root /home -name authorized_keys 2>/dev/null | sort | xargs -r sha256sum > /tmp/authkeys.now 2>/dev/null || true
  if ! diff -q "$BASE/authkeys.baseline" /tmp/authkeys.now >/dev/null 2>&1; then
    echo "!! authorized_keys 变了（可能是被加了后门钥匙，也可能是你自己改的）："
    diff "$BASE/authkeys.baseline" /tmp/authkeys.now || true
  else
    echo "无变化"
  fi
else
  echo "无基线"
fi

# --- 5. 监听端口变化 ---
echo "--- 5. 监听端口变化 ---"
if [ -f "$BASE/ports.baseline" ]; then
  (ss -ltnp 2>/dev/null || netstat -ltnp 2>/dev/null) | sort > /tmp/ports.now
  if ! diff -q "$BASE/ports.baseline" /tmp/ports.now >/dev/null 2>&1; then
    echo "!! 监听端口变了："
    diff "$BASE/ports.baseline" /tmp/ports.now || true
  else
    echo "无变化"
  fi
else
  echo "无基线"
fi

# --- 6. 最近一次重启 / 系统负载 ---
echo "--- 6. 系统 ---"
uptime
echo "===== 巡检结束 ====="
echo
