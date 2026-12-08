# 语言学习 Prompt 手册导入说明

来源：`AI_language_learning_prompt_playbook_v2.pdf`（18 组模板）

## 源文件

| 文件 | 作用 |
|------|------|
| `docs/prompts/aikua_language_learning_playbook.json` | 完整模板 + 可注入策略 policies + module_bindings |
| `shared/aikua_playbook.py` | 加载与 `module_policy_block()` / `render_template()` |

## 已接入模块

| 模块 | 策略 |
|------|------|
| 伴读 `tutor_persona` | master_tutor / correction / one_question / try_first / level_match |
| 私教课程 `tutor_curriculum` | 同上 + scaffold |
| 数字人口语 `aikua_english_prompts` | speaking_free / roleplay / correction / scaffold |
| 水平探针 `level_probe` | one_question / try_first / level_match |
| 每天一节课 `basic_lesson` | master_tutor / 微课节奏 |
| 语法分析 `grammar_analyze` | grammar_teach / correction |
| 写作批改 `writing` | writing / correction / try_first |
| 今日故事 `story_from_words` | graded_story |
| 拍照识物 `aikua_photo_learning` | authentic_material |
| App 情景种子 `learning_scenario.dart` | 自由聊 / 伴读 / 餐厅 / 酒店 / 考试口语 |

完整 18 组原文模板仍在 JSON `templates` 中，可用 `render_template(id, variables=...)` 取用。
