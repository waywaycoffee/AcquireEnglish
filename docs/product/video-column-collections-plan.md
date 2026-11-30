# 视频专栏合集清单（栏目 × 水平 × 年龄）

> **本步只定清单与解析规则**，B 站 BV / 软字幕播种是下一步。  
> 机器可读源：`services/api/data/video_column_collections_plan.json`  
> 重新生成：`python3 tools/video/generate_column_collections_plan.py`

## 三轴

| 轴 | 取值 |
|----|------|
| **栏目** | 每日精选、为你推荐 + 兴趣 7（旅行/影视/游戏/校园/职场/科技/日常生活）+ 技能 6（TED/口语/听力/发音/考试/双语）= **15** |
| **英语水平** | **零基础**、A1、A2、B1、B2、C1（共 6；零基础单独档，不并入 A1） |
| **年龄** | 小学 / 初中 / 高中 / 大学 / 职场成人（对齐 onboarding `ageBandId`） |

每格固定 **5** 个全英口播合集槽位：入门 / 精听 / 跟读 / 话题 / 挑战。

## 与用户画像的映射

| onboarding | 清单字段 |
|------------|----------|
| `abilityId=beginner` | `level_id=zero`（明确零基础） |
| `words` / `unsure` | `A2`（unsure 也可落到 A1，首版跟 A2） |
| `daily` | `B1` |
| `complex` | `B2`（进阶可升 C1） |
| `ageBandId` | `age_id` |
| 兴趣 `interestIds` / 点开的专栏 | `column_id` |

**解析**：`(column_id, level_id, age_id)` → 返回该格 5 条 `collections`（须 `spoken=en`）。

## 合理裁剪（避免无效格）

- B1 不起小学；B2 不起小学/初中；C1 仅大学+成人  
- 考试专栏不起小学  
- 职场专栏在零基础/A1 不起小学/初中  
- TED 在零基础/A1 不起小学  

当前统计约：**351 格 × 5 = 1755 槽**（全部 `status=planned`，`bvid=null`）。

## 槽位示例

**旅行 × A2 × 初中**

1. 旅行·基础 A2·初中·入门合集  
2. 旅行·基础 A2·初中·精听合集  
3. 旅行·基础 A2·初中·跟读合集  
4. 旅行·基础 A2·初中·话题合集  
5. 旅行·基础 A2·初中·挑战合集  

**口语 × 零基础 × 小学** → 少儿慢速启蒙五槽  
**TED × B2 × 成人** → 中高阶原声演讲五槽  

每条带 `bilibili_search`（含 “English only / original English spoken”，排除中文解说）。

## 下一步（你确认清单后再做）

1. 按格挑选 B 站**纯英文口播**合集，写入 `bvid` / `season_id`，`status → locked`  
2. ECS：`seed_recommended_bilibili_subs` + 缺英字幕则 GPU ASR 入队  
3. API：`GET /api/feed/column-collections?column=&level=&age=`  
4. App 视频首页专栏读固定 5 合集，不再只靠实时搜索  

## App 栏目（已扩）

见 `apps/mobile/lib/features/library/data/video_home_taxonomy.dart`（兴趣 / 技能 / 年级芯片 + 专栏卡）。年级专栏用于浏览分轨；**推荐解析以 `ageBandId` + 水平为主**，避免与年龄轴重复爆炸。
