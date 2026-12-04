# Harper sidecar（语法检查，Apache-2.0）

把 [Harper](https://github.com/Automattic/harper) 的 `harper.js`（WASM，完全本地）包成一个 HTTP 服务，给后端做句子级检查。选它而不是自己堆正则的原因：它带词性分析，能识别代词主语的主谓一致、冠词、拼写、搭配等问题。

## 起服务

```bash
npm install
PORT=8787 npm start
curl -s localhost:8787/health
curl -s localhost:8787/check -H 'content-type: application/json' \
  -d '{"text":"He go to school every day."}'
```

后端配置：

```bash
export HARPER_ENDPOINT=http://127.0.0.1:8787/check
```

没配或服务挂了，`grammar_level/harper.py` 会静默降级为本地规则，交卷不受影响。

## 线上部署（ECS，已上线）

```bash
apt-get install -y nodejs          # Ubuntu 26.04 自带 Node 22
cd /opt/acquireenglish/services/harper_sidecar
npm install --registry=https://registry.npmmirror.com --no-audit --no-fund
cp acquireenglish-harper.service /etc/systemd/system/
systemctl daemon-reload && systemctl enable --now acquireenglish-harper

# 让 API 找到侧车（drop-in，不改主 unit）
printf '[Service]\nEnvironment=HARPER_ENDPOINT=http://127.0.0.1:8787/check\n' \
  > /etc/systemd/system/acquireenglish-api.service.d/harper.conf
systemctl daemon-reload && systemctl restart acquireenglish-api
```

侧车只监听 `127.0.0.1:8787`，不对外暴露；常驻内存约 300 MB（含 20 MB wasm 与词典）。

## 能力边界（实测 3.2.0）

| 句子 | Harper | 说明 |
|---|---|---|
| He go to school. | ✅ Agreement → goes | 代词主语能识别 |
| He don't like coffee. | ✅ → doesn't | |
| She have a book. | ✅ → has | |
| **My mother get up at six.** | ❌ 不报 | 名词短语主语盲区 |
| **My brother don't watch TV.** | ❌ 不报 | |
| **Tom and his brother goes.** | ❌ 不报 | 并列主语盲区 |
| **Lily take the bus.** | ❌ 不报 | |

结论：**Harper 不能单独当判题依据**。K12 题目大量使用名词主语，必须叠加
`backend/grammar_level/agreement.py` 的规则（已覆盖上表 × 项），两者合并后再给反馈。

## 体积

`harper_wasm_bg.wasm` 约 20.6 MB（slim 版 20.3 MB）。这是不把它塞进 Flutter 安装包的原因：
移动端用 `local_agreement_check.dart`（<50 KB）做打字即时提示，Harper 留在服务端。
Web 端若要离线检查，可以懒加载 harper.js，代价同样是 20 MB 左右。
