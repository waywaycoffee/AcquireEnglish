# Commerce (full suite)

Product modules (`video` / `reading` / `exam` / `vocab` / `digital_human`; `course` free), free-tier + paid quotas, trial, points, and minimal gamification.

**Storefront (2026-11):**

| Product | Price | Duration |
|---------|-------|----------|
| Pro 全开卡 | ¥19.9 | **7 天**（唯一会员短卡） |
| 阅读模块 | ¥199 | 年卡 |
| 视频模块 | ¥299 | 年卡 |
| 考试模块 | ¥199 | 年卡 |
| 口语入门探索版（数字人） | ¥25 | 月卡（每天20分钟全双工 · 5文档库 · 基础数字人/720P/RAG/播客；含自定义数字人；不含声音复刻/高清导出/团队协作） |
| 单词 / 词书 | **免费** | 永久 |
| 课程板块 | **免费** | 永久 |

创作者词书（`.aewb`）可以带市集占位：`author`、`license`、`sku`、`priceCents`。目录里对应 `marketplace.purchasable = false`。App 只保存这些字段，不按本收款，也不恢复已下架的词书年卡。见 [AEWB_FORMAT.md](./AEWB_FORMAT.md)。

Retired from storefront: module monthly/permanent, combos, vocab packs, efficiency packs, Pro day/month/year cards.

Legacy content×capability codes (`exam_reading` …) still resolve via `LEGACY_MODULE_ALIASES`.

**WeChat MCH:** App/API 链路已就绪；生产仍 **BLOCKED** until `WECHAT_MCH_*` filled on ECS. Use `deploy/apply_wechat_pay_from_local.sh` or `deploy/configure_wechat_pay_env.sh`. Production → 503 / App **待配置商户**. Non-prod → `provider=mock` + `mark-paid`.

OpenMAIC is **out of scope** (separate track).

## Status checklist (2026-11-23)

| Area | Status | Notes |
|------|--------|--------|
| A1 Usage quotas + free-tier + quota_exhausted | **DONE** | `usage_counters`, `/commerce/quotas*`, HTTP 402 |
| A2 Points spend → real effects | **DONE** | coach +10, ai_explain credit, … |
| A3 Server-side earn + thresholds/caps | **DONE** | accuracy/duration/dedupe; ignore client amount |
| Pricing SKUs (7d / yearly / DH monthly) | **DONE** | `catalog.py` + `membership.pro.7d` |
| Vocab free access | **DONE** | `FREE_MODULE_CODES` |
| B6 rank_state + 学力值 | **DONE** | bronze→master |
| B7 Arena MVP (词义速配) | **DONE** | `/commerce/arena/*` |
| B8 Anti-abuse basics | **DONE** | 7d dedupe, duration floor, caps |
| C Analytics events | **DONE** | `commerce_events` |
| Admin commerce peek | **DONE** | `/api/admin/commerce/*` |
| WeChat App pay | **BLOCKED** | code+callback OK; needs MCH secrets on ECS |
| Full 4 arena modes / 2D avatar | **DEFERRED** | art + matchmaking |

## Modules

| Code | Title | Sell |
|------|--------|------|
| `video` | 视频模块 | yearly ¥299 |
| `reading` | 阅读模块 | yearly ¥199 |
| `exam` | 考试模块 | yearly ¥199 |
| `digital_human` | 口语入门探索版 | monthly ¥25 |
| `vocab` | 单词 / 词书 | free |
| `course` | 课程板块 | free (not on paid storefront) |

## Quotas

Free: 精读 1/日、AI 精讲 2/周、外教 10 分/周、上传 5/日 · 20/月、对战 3/日.  
Paid: from `MODULE_DEFS.quota`. Arena free 3 / paid 10 + extras.

## Free tier (permanent starters)

See [FREE_TIER.md](./FREE_TIER.md). Each paid module keeps ~5 permanent free starters; vocab/course stay free; personal uploads ≥15.

## Default owner Pro

Display name `weiwei` is granted **lifetime Pro** on API startup and after each successful auth.

## Trial

Welcome Pro trial **7 days** (claim-once). Login streak can claim +7d extend coupon.

## WeChat Pay merchant

Required env (API host `/opt/acquireenglish/services/api/.env`):

```bash
WECHAT_MCH_ID=
WECHAT_MCH_SERIAL_NO=
WECHAT_MCH_API_V3_KEY=          # 32 chars
WECHAT_MCH_PRIVATE_KEY=/opt/acquireenglish/secrets/wechat_pay/apiclient_key.pem
WECHAT_PAY_NOTIFY_URL=https://acquireenglish.curlhairai.com/api/assets/wechat/notify
```

Bind the merchant to Open Platform AppID (`wx00b4272a8eabb1cd`). Apply via:

```bash
bash deploy/apply_wechat_pay_from_local.sh   # from Mac, with env + PEM path
# or on ECS:
sudo bash /opt/acquireenglish/deploy/configure_wechat_pay_env.sh
```

Confirm `wechat_pay_configured=true` on `/api/health` and `wechat_configured=true` on `/api/commerce/pay-status`.

## App

Membership: Pro 7 天卡、模块年卡、数字人月卡；微信或开发模拟支付；restore entitlements.

## Admin

`GET /api/admin/commerce/overview|orders|points-ledger|events` · `GET /api/admin/skus?kind=`

## Blocked / deferred only

1. **BLOCKED:** WeChat MCH secrets  
2. **DEFERRED:** battle pass, 2D avatar, 3 more arena modes  
3. **NEVER:** audio/video in APK; invent exam packs
