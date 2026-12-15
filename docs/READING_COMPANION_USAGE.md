# 绘本伴读用量

## 一堂课会调用哪些服务

- 打开有文字的绘本、预览和翻页时，App 只查询本地已有的看图结果。预览阶段不合成新页的开场白。正式进入一页时仍可能需要合成老师的开场白。
- 点击「看图聊」、询问当前画面、主动进入无可用文字的单页伴读时，App 才请求分析。服务端按图片内容、提示词版本和模型共享结果，一次分析覆盖同一张图的左右两面。修改模型或提示词后会形成新的缓存。
- 课程进度、选择题、常见求助和跨书复习计划由 App 处理。需要开放回答时，当前绘本短答配置使用一次 DeepSeek 请求，保留最近 8 条以内、总共最多 1,200 字符的历史，当前材料和当前发言单独传入。服务端生成限 160 个输出 token 和 7 秒，超时不自动改调第二个模型。此规则只用于已配置 deepseek-chat 的 tapbook 短答。
- 语音合成按老师、音色、语言、文本区分音频。相同请求在同一个语音服务进程中共享进行中的合成，成功后复用文件。识别孩子的录音仍会产生独立的语音识别用量。

## 首次看图预算

在 ECS 的 services/api/.env 调整以下配置后重启 acquireenglish-api 即可。默认值按北京时间每天零点重置。

| 配置 | 默认值 | 统计范围 |
|---|---:|---|
| TAPBOOK_VISION_DAILY_PER_USER | 30 | 每个账号发起的新图分析次数 |
| TAPBOOK_VISION_DAILY_TOTAL | 1000 | 共用 API 数据库的所有账号发起的新图分析次数 |

任一配置设为 0 即进入只读缓存模式。达到上限或无法记账时，仍允许复用看图缓存、读正文和自由对话。新图调用前在用量表预留一次，模型超时也占次数，因为供应商可能已经收到请求。网络失败后同图冷却 60 秒，结果未通过可信度或格式筛选时冷却 15 分钟。新图预算不限制文字对话、TTS 或 ASR 的总费用。

## 核对用量

运营账本中 `reading_vision` 对应新图分析尝试，`reading_tutor` 对应获得有效用量数据的绘本短答。可在 PostgreSQL 运行以下查询，按北京时间看近 7 个自然日的汇总。只查询平台服务端写入的记录。

```sql
SELECT (created_at AT TIME ZONE 'Asia/Shanghai')::date AS day_cn,
       module, model, count(*) AS events,
       count(*) FILTER (WHERE note = 'reserved' OR note LIKE '%usage_unknown') AS unmeasured,
       sum(prompt_tokens) AS input_tokens, sum(completion_tokens) AS output_tokens
FROM api_usage_events
WHERE module IN ('reading_vision', 'reading_tutor')
  AND client_event_id IS NULL
  AND created_at >= (((now() AT TIME ZONE 'Asia/Shanghai')::date - 6)::timestamp
                     AT TIME ZONE 'Asia/Shanghai')
GROUP BY 1, 2, 3
ORDER BY 1 DESC, 2, 3;
```

`reserved` 表示已预留，尚未回填结果。`usage_unknown` 表示供应商用量缺失。文字模型没有返回有效用量的请求不会进入上面的文字统计。账本中的金额使用项目通用费率估算，有折扣、缓存折价或计量口径差异时以供应商账单为准。

语音服务的 `coach_tts` 日志记录进入合成器的次数、字符数和结果，包含共用该服务的其他功能。命中音频文件和等待另一请求的合成结果不会增加该计数。该计数不含识别用量，不能直接当作伴读专属账单。
