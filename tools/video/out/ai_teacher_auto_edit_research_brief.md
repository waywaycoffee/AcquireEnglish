# 专项研究 · AI 伴读老师「自动剪辑成片」

> 用途：在**新开的 Cursor Agent 对话**里单独研究这件事。  
> 本文件 = 开场 brief + 可粘贴开场白。  
> 相关但勿混谈：片库入库/审计、`ai_teacher_content_ops_playbook.md`（运营）、NeonClipping（已 defer）。

---

## 一句话目标

做出一条**半自动～全自动**流水线：网盘美剧原料 → 选教学窗 → 伴读老师讲解稿 → **成片（引用+讲解+跟读+导流）** → 可发 B 站 / 可进 App 伴学。  
观感必须是「高质量老师在教」，不是搬运号。

---

## 已定调（别再争论）

| 项 | 结论 |
|---|---|
| 片源 | 整季留网盘/OpenList；用户看的是精华短片 |
| 播源（C 端） | 短片优先上 **B 站**；OSS 存 softsub + 高光 clip |
| 人设 | AE 伴读老师；每集只钉 **1 个语言点** |
| NeonClipping | **不做主路径**（竖屏能量向 / 硬烧字幕 / AGPL） |
| 你本人 | 不刷全集；AI 选窗+写稿；人只锁窗与抽检 |

---

## 本仓库已有积木（研究时要对齐）

1. **选窗 / 高光**：`services/api/data/drama_highlights.json` + `scripts/ingest_drama_highlight_clips.py`（绝望主妇已通；Friends pilot 已锁窗）  
2. **讲解稿模板**：`tools/video/out/ai_teacher_content_ops_playbook.md` §2（A 钩子→B 引用→C 讲解→D 跟读→E 导流）  
3. **Pilot 稿**：`tools/video/out/pilot_teacher_scripts/`（dh_01–05 / friends_01–05）  
4. **字幕**：WhisperX（本机 5060 Ti）/ DeepSeek 译（ECS）/ `attach-subs --push-oss`  
5. **App 伴学**：剧场高光 + 跟读 +「随时问伴读」（五面之一：陪看/伴读）  
6. **非目标参考**：NeonClipping 方案 `tools/video/out/neonclipping_meiju_plan.md`

---

## 新对话必须回答的问题（交付物）

请新 Agent 产出一份研究报告（建议路径  
`tools/video/out/ai_teacher_auto_edit_architecture.md`），至少写清：

1. **成片自动到哪一步？**  
   - L0 只出稿+时间轴（人剪）  
   - L1 自动切 hl + 叠字幕 + 导出时间线工程（Premiere/CapCut/Remotion）  
   - L2 全自动合成 mp4（TTS 老师声线 + 板书卡 + 片尾 CTA）  
   推荐从哪一级开工、为什么。

2. **技术选型对比（各 优/劣/是否可贴 AE 规则）**  
   - Remotion / FFmpeg 拼接 / CapCut 草稿 API / 其它  
   - TTS：哪家、是否 ECS 代理、是否要固定「老师声线」  
   - 口型/数字人：要不要上 LiveTalking（本机 GPU 规则）

3. **和 App「伴读」如何同人设**  
   - 站外成片旁白 vs App 内随时问：共用同一 system prompt / 词表吗？  
   - 深链：BV ↔ `drama_highlights` clip_id 怎么绑。

4. **版权与平台**  
   - 引用时长、教学包装话术、B 站发布 checklist。

5. **30 天实施切片**  
   - Week1 可演示的最小自动成片（用 DH 已有 1 个窗）  
   - 明确人工闸门（锁窗、过审发布）。

6. **明确不做**  
   - 全自动无审发布、整季上 OSS、把 NeonClipping 当主剪辑器。

---

## 复制到新对话的开场白（整段粘贴）

```text
专项研究：AI 伴读老师「自动剪辑成片」（单独话题，不要扯兴趣片库审计/闪卡）。

请先读：
- tools/video/out/ai_teacher_auto_edit_research_brief.md
- tools/video/out/ai_teacher_content_ops_playbook.md
- tools/video/out/neonclipping_meiju_plan.md（已知 defer）
- tools/video/out/pilot_teacher_scripts/README.md

目标：设计并论证「网盘原料 → 教学短片成片」的自动化架构，观感是高质量伴读老师，可导流 App。
交付：tools/video/out/ai_teacher_auto_edit_architecture.md
按 brief 里的 6 个问题写完；本机有 5060 Ti；密钥只放 ECS；媒体不上 APK。
先研究与方案，未经我说「可以做」不要大改业务代码。
```

---

## 你怎么开新窗口

1. Cursor 里 **New Agent Chat**（新开一个对话）  
2. 把上面「开场白」整段粘贴发送  
3. 本对话可继续管：入库、字幕、DH/Friends 切片入库等，**不跟成片引擎绑死**
