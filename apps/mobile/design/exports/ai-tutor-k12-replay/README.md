# AI私教 · K12 外教直播回放（已确认 · option 2）

氛围对齐 Ages 4-6 English：**柔和天蓝底 + 白圆角课件卡 + 友好填充插画**，竖屏回放结构不变。  
旧稿 `exports/ai-tutor-classroom-stage/` 保留不改。

| # | 文件 | 说明 |
|---|------|------|
| 1 | `01_courseware_controls.png` | **主帧** · 控件可见 + 课件 tab |
| 2 | `02_controls_hidden.png` | 3s 无操作 · 控件自动收起 |
| 3 | `03_vocab_cards.png` | 词汇卡片 tab |
| 4 | `04_notes.png` | 课堂笔记 tab |
| 5 | `05_word_popup.png` | 点词 → 单词卡弹层（联动词库） |
| 6 | `06_tablet_landscape.png` | 平板横屏自适应草图 |
| 7 | `07_dark_optional.png` | 暗色对照（非主推） |

源：`apps/mobile/design/ai_tutor_k12_replay.pen`  
渲染：`ai_tutor_k12_replay_render.py`  
Flutter：`AiTutorLiveclassScreen`（`/ai-tutor/liveclass`）  
内容：`POST /api/learn-loop/lessons/basic` → `replay` / `vocab` / `notes`（DeepTutor 优先）
