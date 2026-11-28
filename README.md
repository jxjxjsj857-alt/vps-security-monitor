# vps-security-monitor

轻量 VPS 安全监控：fail2ban 自动封 SSH 爆破 + 每日安全巡检脚本。64MB 小鸡也能跑。

## 一键安装（服务器上以 root 执行）

```sh
cd /tmp && curl -fsSL https://raw.githubusercontent.com/jxjxjsj857-alt/vps-security-monitor/main/install.sh -o install.sh && curl -fsSL https://raw.githubusercontent.com/jxjxjsj857-alt/vps-security-monitor/main/security-daily.sh -o security-daily.sh && sh install.sh
```

## 装了什么

- **fail2ban**：SSH 5 分钟内 5 次输错密码就封 1 小时；`fail2ban-client status sshd` 看封了谁
- **每日巡检**（每天 06:00，cron）：当天失败登录数 + 攻击最多的 IP、成功登录记录、新增用户、authorized_keys 变化（被加后门钥匙的信号）、监听端口变化
- 报告在 `/var/log/security-daily.log`，随时看：`cat /var/log/security-daily.log`

## 适用

Debian / Ubuntu / Alpine。阿萨（Altare）等容器如果没 systemd，用 rc-service 启动 fail2ban。
