# ECS SSH 排障（Mac ↔ 广州 8.163.45.100）

## 已确认的两层问题

### 1) 本机：肥猫云 TUN 劫持（已修）

`route get 8.163.45.100` 若显示 `gateway 198.18.0.1` / `utun6`，TCP 会“假连接”，SSH 拿不到 banner。

修复（需管理员密码弹窗）：

```bash
bash tools/ops/fix_ecs_ssh_route.sh
```

会把 `8.163.45.100` 钉到局域网网关（如 `172.31.8.1` / `en0`）。

`~/.ssh/config` 中 `Host acquireenglish` 已设 `ConnectTimeout 60`（banner 有时要 ~20s）。

### 2) 服务器：能认证，但开不了 session（需控制台）

本机侧实测：

- TCP/TLS 正常；静态站 `https://acquireenglish.curlhairai.com/` → **200**
- `/api/health` → **挂起**（API 进程可能卡死）
- SSH：约 20s 出 banner → **公钥认证成功** → 卡在 `Entering interactive session`（channel open 无确认）
- Tailscale 节点 `iz7xvhybxi640caw3qhoq4z` → **offline**

这不是密钥问题，是 ECS 上 `sshd`/PAM/`systemd-logind` 或负载异常。

## 请你现在做（阿里云控制台）

1. 打开 [ECS 控制台 · 广州](https://ecs.console.aliyun.com/server/region/cn-guangzhou)
2. 找到实例（主机名类似 `iZ7xvhybxi640caw3qhoq4Z` / IP `8.163.45.100`）
3. **远程连接 → VNC/Workbench**，或直接 **重启实例**
4. 进系统后执行：

```bash
# 立刻恢复 SSH 响应
sudo sed -i 's/^#\?UseDNS.*/UseDNS no/' /etc/ssh/sshd_config
grep -q '^UseDNS no' /etc/ssh/sshd_config || echo 'UseDNS no' | sudo tee -a /etc/ssh/sshd_config
sudo systemctl restart ssh || sudo systemctl restart sshd

# 恢复 API + Tailscale
sudo systemctl restart acquireenglish-api nginx
sudo systemctl restart tailscaled || sudo service tailscaled restart
curl -sS -m 5 http://127.0.0.1:8000/api/health || true
tailscale status | head
```

5. 本机再测：

```bash
bash tools/ops/fix_ecs_ssh_route.sh
ssh acquireenglish 'hostname; curl -sS -m 5 http://127.0.0.1:8000/api/health'
```
