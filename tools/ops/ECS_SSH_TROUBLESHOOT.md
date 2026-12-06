# ECS SSH 排障（Mac ↔ 广州 8.163.45.100）

## 实例

| 项 | 值 |
|---|---|
| InstanceId | `i-7xvhybxi640caw3qhoq4` |
| 地域 | `cn-guangzhou` |
| 公网 IP | `8.163.45.100` |
| Tailscale | `100.91.187.101` |
| SSH Host 别名 | `acquireenglish` / `acquireenglish-ts` |

控制台详情：  
https://ecs.console.aliyun.com/server/i-7xvhybxi640caw3qhoq4/detail?regionId=cn-guangzhou

## 已确认的两层问题

### 1) 本机：肥猫云 TUN 劫持（已修）

`route get 8.163.45.100` 若显示 `gateway 198.18.0.1` / `utun6`，TCP 会“假连接”，SSH 拿不到 banner。

```bash
bash tools/ops/fix_ecs_ssh_route.sh
```

会把 `8.163.45.100` 钉到局域网网关（如 `172.31.8.1` / `en0`）。  
`Host acquireenglish` 已设 `ConnectTimeout 60`（banner 常要 ~20–30s）。

### 2) 服务器：banner 有，认证阶段被对端关掉 / session 挂死

实测模式：

- TCP:22 能连；banner 约 25s 才出（`UseDNS`/负载）
- 接着 `Connection closed by 8.163.45.100`（公钥阶段）→ sshd/PAM/负载异常，不是密钥错
- `/api/health` 常超时；Tailscale 常 offline
- 控制台可见实例 **运行中**、CPU 偏高（曾见 ~66%）

**立即恢复**：控制台点 **重启**，或 **远程连接** 进系统后跑下方 watchdog。

## 夜班自动化（睡觉也能盯）

### A) Mac LaunchAgent（已装脚本）

每 10 分钟：修路由 → 探 API/SSH → 通了就装/跑 ECS watchdog；不通则打开控制台详情页。

```bash
# 已安装到 ~/Library/LaunchAgents/com.acquireenglish.ecs-night-monitor.plist
launchctl kickstart -k gui/$(id -u)/com.acquireenglish.ecs-night-monitor
tail -f ~/Library/Logs/acquireenglish/ecs-night-monitor.log
```

相关文件：

- `tools/ops/mac_ecs_night_monitor.sh`
- `tools/ops/com.acquireenglish.ecs-night-monitor.plist`

### B) ECS 上 5 分钟 watchdog（SSH 通后装一次）

硬化 sshd（`UseDNS no`、ClientAlive、MaxStartups）、保证 swap/API/Tailscale，并 `--skip-existing` 续跑 Minecraft OSS 迁移：

```bash
# 从 Mac 推送并安装
scp -i ~/.ssh/id_ed25519 tools/ops/ecs_ssh_night_watchdog.sh tools/ops/install_ecs_ssh_night_watchdog.sh \
  acquireenglish:/tmp/
ssh acquireenglish 'bash /tmp/install_ecs_ssh_night_watchdog.sh'
# 日志：/var/tmp/ae-ops/ssh-night-watchdog.log
```

## 控制台手动一步（Computer Use / 你本人）

1. 打开详情页（上表链接）
2. 点 **重启**（或先 **远程连接** → Workbench）
3. 起来后：

```bash
ssh acquireenglish 'bash -s' < tools/ops/install_ecs_ssh_night_watchdog.sh
ssh acquireenglish 'curl -fsS -m 5 http://127.0.0.1:5200/api/health; swapon --show; pgrep -af migrate_published || true'
```

## 备注

- 本机 `services/api/.env` 的 `ALIYUN_SMS_*` 为空，**不能**用 OpenAPI 自动 `RebootInstance`；要 API 重启需配置带 `AliyunECSFullAccess` 的 RAM AK（勿提交 git）。
- Chrome「允许 Apple 事件中的 JavaScript」默认关着时，AppleScript 无法点控制台按钮；Computer Use 可直接点 UI。