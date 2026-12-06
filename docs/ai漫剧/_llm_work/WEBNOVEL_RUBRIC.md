# WebNovelBench 评分细则（DeepSeek 评委适配版）

> 改编自论文《WebNovelBench: Placing LLM Novelists on the Web Novel Distribution》
> (EACL 2026 Findings, github.com/OedonLestrange42/webnovelbench)。
> 评委 = DeepSeek（deepseek-chat，论文同款评委家族），由 `webnovel_score.py --judge <书名>`
> 用论文原版提示词逐章直连调用；定量归一也由该脚本完成。

## 使用方式（全自动）

```bash
python3 _llm_work/webnovel_score.py <书名> --judge    # 打分 + 归一 + 登记
python3 _llm_work/webnovel_score.py --list            # 查看重写队列
```

- 脚本自动：读 `books/<书名>.md` → 按 `## 第N章` 切分正文（忽略文首元信息与文末词表）→
  逐章调评委 → 写 `_llm_work/scores/<书名>.score.json` → 算百分位与 verdict → 登记 `_llm_work/rewrite_queue.json`
- 评委 key 配置：`webnovelbench/judge_config.json`（含密钥，已 gitignore，不入库）
- **校准说明**：正文 `【word 释义】` / `word【释义】` 是本项目强制体例，
  评委按原论文口径评价故事本身；标注是透明脚注，不构成扣分理由。

## 8 个维度（1=很差，5=优秀，与论文一致）

| key | 维度 | 打分要点 |
|---|---|---|
| rhetoric | 修辞手法 | 复杂修辞（隐喻/象征/悖论/通感）的数量与提炼质量；是否用得准而非堆砌 |
| sensory | 感官描述丰富度 | 视觉、听觉、嗅觉、触觉描写的数量与质感；五感是否落地 |
| character_balance | 角色平衡度 | 主要角色出场频率、对话占比、心理描写的分配是否均衡；有无工具人 |
| dialogue_uniqueness | 角色对白独特性 | 遮住名字能否认出是谁在说话；台词是否长在人物身份上 |
| character_consistency | 角色一致性 | 语言、动作、选择是否匹配其身份背景；有无前后割裂 |
| atmosphere | 意境匹配度 | 场景描写是否服务于整体氛围与情感基调；情绪色谱是否连贯 |
| context | 语境适配度 | 环境细节是否贴合时代/地域/阶层设定；有无穿帮的现代词、错位物件 |
| scene_transition | 跨场景衔接度 | 场景切换是否自然、有因果或时间锚点；有无生硬跳切 |

## 评分总体校准锚点

- 5：接近茅盾文学奖作品的该维度水准
- 4：优秀热门网文水准，有记忆点
- 3：及格的商业网文水准，能读但不惊艳（网文中位线附近）
- 2：明显短板，影响阅读体验
- 1：严重缺陷，出戏或看不懂

LLM 生成的网文常见分布在 2.5–4.0 区间；请敢打低分，不要默认送 3 分。

## score.json 模板（脚本自动生成，无需手写）

```json
{
  "novel": "033_穿越_错位的灯",
  "scored_at": "2026-12-06T13:40",
  "judge": "deepseek-chat",
  "incomplete_chapters": [],
  "per_chapter": [
    {"chapter": 1,
     "scores": {"rhetoric":3,"sensory":3,"character_balance":4,
                "dialogue_uniqueness":3,"character_consistency":4,
                "atmosphere":3,"context":4,"scene_transition":4}}
  ],
  "rewrite_advice": "脚本留空；重写时由 Agent 按 weak_dims 自行定位"
}
```

## verdict 口径（webnovel_score.py 自动判定）

- percentile ≥ 70：PASS_HIGH（优秀，直接收官）
- threshold ≤ percentile < 70：PASS（合格，记录弱项供后续参考）
- percentile < threshold（默认 35）：LOW → 进重写队列，按 weak_dims + rewrite_advice 调整重写
- 同一本书最多重写 2 次，仍低分则锁定，防止无限消耗额度
