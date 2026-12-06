# WebNovelBench 评分细则（混元评委适配版）

> 改编自论文《WebNovelBench: Placing LLM Novelists on the Web Novel Distribution》
> (EACL 2026 Findings, github.com/OedonLestrange42/webnovelbench) 的 LLM-as-Judge 提示词。
> 评委 = WorkBuddy 会话模型（混元）。定量归一由 `webnovel_score.py` 完成。

## 评委操作流程

1. 读成稿 `books/<书名>.md`，按 `## 第N章` 切分正文（忽略文首元信息块与文末词表附录）。
2. **逐章**按下表 8 个维度打 1–5 的整数分，并写一句话点评。
3. 通读全书后，在 `rewrite_advice` 里给出低分维度定位与重写方向（仅当整体偏弱时）。
4. 写入 `_llm_work/scores/<书名>.score.json`，然后运行：
   `python3 _llm_work/webnovel_score.py <书名>` 得到百分位与 verdict。

**重要校准**：正文中 `【word 释义】` / `word【释义】` 是本项目强制的词汇标注形态，
属于体例而非文笔缺陷——评分时请把它们当作透明脚注"视而不见"，
只评价标注之下的故事本身；不要因标注密度扣修辞分或感官分。

## 8 个维度（1=很差，5=优秀）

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

## score.json 模板

```json
{
  "novel": "033_穿越_错位的灯",
  "scored_at": "2026-12-06T13:30",
  "judge": "hunyuan-agent",
  "per_chapter": [
    {"chapter": 1,
     "scores": {"rhetoric":3,"sensory":3,"character_balance":4,
                "dialogue_uniqueness":3,"character_consistency":4,
                "atmosphere":3,"context":4,"scene_transition":4},
     "notes": "一句话点评"}
  ],
  "rewrite_advice": "低分维度定位 + 重写方向（低分书才需要，否则留空）"
}
```

## verdict 口径（webnovel_score.py 自动判定）

- percentile ≥ 70：PASS_HIGH（优秀，直接收官）
- threshold ≤ percentile < 70：PASS（合格，记录弱项供后续参考）
- percentile < threshold（默认 35）：LOW → 进重写队列，按 weak_dims + rewrite_advice 调整重写
- 同一本书最多重写 2 次，仍低分则锁定，防止无限消耗额度
