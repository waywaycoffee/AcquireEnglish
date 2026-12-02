# 爱快英语 AcquireEnglish｜接受性词汇量测试模块 PRD
文档版本：v1.0
定位：Yes/No 假词校正词汇量测试（复刻 X-Lex / V_YesNo 范式）
目标：测量用户真实 receptive 词汇量，抑制虚报，输出置信区间、分层掌握率，对接FSRS；先落地固定分层抽样版本，后续可升级CAT-IRT自适应
适用端：Web / Flutter 全端
依赖：项目已有 20000 分层词库、预生成假词池、现有FSRS系统、用户体系

> **文档位置**：原误放在 `tools/teacher_loop/teacher_loop.md`。伴读（素材绑定聊天机器人）PRD 见 [`../teacher_loop/teacher_loop.md`](../teacher_loop/teacher_loop.md)。

> 重要约束：本测试只测**接受性词汇量（看到单词识别）**，不代表产出词汇（会写、会说）；结果附带置信区间，不做绝对真值承诺

## 1. 需求概述
### 1.1 业务目标
1. 解决普通勾选词汇测试用户乱点“认识”带来结果虚高问题，通过假词（pseudoword）计算虚报率校正结果
2. 输出：预估词汇量、95%置信区间、虚报率、各词频分层掌握情况
3. 自动把本次识别失败的真实单词送入FSRS复习流
4. 生成用户词汇增长历史曲线，用于学习仪表盘、课程推荐、CEFR定级映射
5. 区分标准版（高精度）、快速版（首页轻筛查）两套测试

### 1.2 非目标（v1 不做）
- 不做拼写/造句等产出词汇测试（v3规划）
- v1不做IRT自适应CAT（v2迭代）
- 不提供单词释义、音标、例句（范式要求，避免线索干扰）
- 不用于排名PK，仅作为诊断工具

### 1.3 用户
- 全部爱快英语用户：K12、中考高考、KET/PET、雅思托福学习者

## 2. 核心原理简述（给产品/研发查阅）
Yes/No 词汇判断范式：
- 试题混合【真实单词】+【符合英文拼写规则的假词】
- 用户仅二选一：认识 / 不认识
- 假词被用户选为“认识”的比例 = 虚报率，用来校正原始识别率

公式：
$$P_{true}=max(P(H)-P(F),0)$$
$$Est = P_{true} \times PoolSize$$

附带95%置信区间估算。

## 3. 测试规格
### 3.1 两套测试模式
|模式|真实词数量|假词数量|总题量|推荐时长|限流规则|
| ---- | ---- | ---- | ---- | ---- | ---- |
|standard 标准版|50|25|75|4–6 min|同一用户 20min 冷却（可多次复测后综合）|
|quick 快速筛查版|20|10|30|1–2 min|同一用户 5min 冷却|

### 3.2 词分层规则（复用项目已有20k词库）
分层键：frequency_rank
1. layer0：0–1000
2. layer1：1001–3000
3. layer2：3001–6000
4. layer3：6001–10000
5. layer4：10001–20000

抽样策略：按分层词数量比例加权抽样，保证每一层都有样本，不集中抽简单词；每次抽样独立随机。

### 3.3 假词池规则
- 预生成假词池：2000条，提前离线生成，不实时在线生成
- 假词约束：3–10字母、符合英语拼写模式、**不在真实20k词库**、避免和真实单词形近（避免误判）
- 出题时从假词池随机抽取；每次测试假词不重复（对同一个用户）
- 假词禁止复用在同一次测试

### 3.4 出题逻辑
1. 根据 test_type，确定需要抽取真词、假词数量
2. 分层加权抽取真实单词
3. 从假词池随机抽取对应数量假词
4. 合并两个列表，**全局打乱顺序**，返回给前端
5. 返回字段：word, is_real（true/false），不附加任何释义、音标

## 4. 用户交互流程
### 4.1 入口
- 仪表盘：【词汇诊断｜标准版】【快速词汇筛查】两个入口
- 新手引导：首次登录可弹窗推荐快速筛查（可选）
- 课程模块：前置定级入口（可选）

### 4.2 测试前引导页（固定文案）
> 词汇量测试说明
> 本次测试里一部分是真实英文单词，一部分是仿照英文拼写构造的假词。
> 请凭第一感觉选择：认识 / 不认识。
> 不要猜测、不要查词典。猜测越多，结果参考价值越低。
> 测试不计时间。
> 点击开始后进入答题。

### 4.3 答题页
- 页面主体：单词居中放大
- 操作按钮：【认识】、【不认识】
- 底部：进度条（当前 / 总题数）
- 禁止：返回上一题、跳过题目；必须二选一才能下一题
- 无音标、无释义、无例句

### 4.4 结果页输出内容
1. 核心数值：预估词汇量，95%置信区间 [下限,上限]
2. 虚报率 PF（0~1）
   - PF > 0.2：提示文案：本次猜测较多，结果仅供参考
   - PF 0.1~0.2：温和提示：存在少量猜测
   - PF <0.1：提示：结果可信度较高
3. 分层掌握率图表：5个词频层级，每个层级展示掌握百分比
4. 本次识别失败单词列表（可一键加入复习）
5. 历史趋势入口：查看多次词汇量变化曲线
6. CEFR等级映射（后端映射）：A1/A2/B1/B2/C1，再映射到对标考试标签（中考/高考/KET/PET等）
7. 推荐学习路径：根据薄弱词层推荐对应词书、视频课

> 文案示例：
> ✅ 预估接受词汇量：4620；置信区间：[3910,5330]
> 虚报率：0.14

## 5. 后端接口定义
### 5.1 POST /vocab-test/start
入参
```json
{
  "user_id": "u123456",
  "test_type": "standard"
}
```

校验逻辑：

1. 读取用户最近提交记录，执行限流
2. 分层抽样真实单词、随机抽取假词
3. 生成 uuid test_id

返回

```
{
  "test_id": "uuid-xxxx",
  "test_type": "standard",
  "items": [
    {"word": "abandon", "is_real": true},
    {"word": "blim", "is_real": false}
  ]
}
```

### 5.2 POST /vocab-test/submit

入参

```
{
  "user_id": "u123456",
  "test_id": "uuid-xxxx",
  "test_type": "standard",
  "real_words": ["abandon","..."],
  "pseudo_words": ["blim","..."],
  "answers": {
    "abandon": "yes",
    "blim": "no"
  }
}
```

业务计算逻辑：

1. 统计 hit（真词选 yes）、false_alarm（假词选 yes）
2. 运行校正公式，得到 estimate、ci_low、ci_high、p_true、ph、pf
3. 按分层统计每层单词的识别情况，输出 layer_stats
4. 写入数据库 VocabTestRecord
5. 异步任务：本次标记为不认识的真实单词，送入 FSRS 队列
   - 单词已在 FSRS：更新本次观测，不重置熟练度
   - 单词不在 FSRS：新增卡片，按默认调度

返回

```
{
  "estimate": 4620,
  "ci_low": 3910,
  "ci_high": 5330,
  "pf": 0.14,
  "layer_stats": {
    "0-1000": 0.97,
    "1001-3000":0.78,
    "3001-6000":0.41,
    "6001-10000":0.12,
    "10001-20000":0.03
  },
  "unknown_words": ["..."]
}
```

## 6. 数据库表 VocabTestRecord（SQLModel）

```
class VocabTestRecord(SQLModel, table=True):
    __tablename__ = "vocab_test_record"
    id: Optional[int] = Field(default=None, primary_key=True)
    user_id: str = Field(index=True)
    test_id: str = Field(index=True)
    test_type: str = Field(index=True)
    created_at: datetime = Field(default_factory=datetime.utcnow)

    hit_count: int
    false_alarm_count: int
    n_real: int
    n_pseudo: int
    pool_size: int

    estimate: float
    ci_low: float
    ci_high: float
    p_true: float
    ph: float
    pf: float

    real_words: str    # json array
    pseudo_words: str  # json array
    answers: str       # json dict
    layer_stats: str   # json dict
```

索引：user_id、test_id、created_at，方便查询历史、画趋势图

## 7. 数据看板 & 档案

1. 用户档案持久保存所有历史测试记录，**不覆盖旧记录**
2. 仪表盘绘制时序曲线：X 轴时间，Y 轴预估词汇量，附带置信区间阴影
3. 分层掌握率用于：词书推荐、视频片段推荐、AI 私教难度调节
4. CEFR 映射规则（后端配置表，可调整）
   - <1000 → A1
   - 1000–2000 → A2
   - 2000–4000 → B1
   - 4000–6000 → B2
   - 6000–8000 → C1
   - > 
   > 8000 → C2

> 
> 备注：映射仅参考，不能直接对标官方考试分数

## 8. 异常与边界处理

1. pf 过高导致 p_true <0：强制 p_true = 0，词汇量 = 0
2. 后端计算是唯一可信源；前端计算仅做预览，**提交以后端结果为准**
3. 用户中途退出：记录不保存，不计入限流；只有 submit 成功才落库、消耗一次额度
4. 假词池不足：抛出异常，运维补充假词，不允许在线临时生成
5. 重复提交同一个 test_id：幂等，只计算一次

## 9. 埋点（用于产品分析）

- 事件：vocab_test_start
参数：user_id, test_type
- 事件：vocab_test_submit
参数：user_id, test_type, estimate, pf, layer_stats
- 分析目标：不同层级用户虚报分布、测试完成率、词汇增长速率

## 10. 迭代路线（Roadmap）

- v1（当前 PRD）：固定分层抽样 Yes/No + 假词校正；对接 FSRS
- v2：升级 CAT IRT 自适应测试，减少题量、提升精度（OpenVLT 范式）
- v3：增加产出词汇测试（拼写 / 造句），区分 receptive /productive

## 11. 风险与说明（给产品端）

1. 该指标是**统计估计值**，不是绝对精确词汇量，前端文案禁止使用 “精准测出你有 XX 单词”
2. 虚报率是核心质控指标，需要在结果页明确展示，引导用户诚实作答
3. 适合二语学习者，母语者不适用这套校正模型