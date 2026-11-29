# AcquireEnglish 初高中英语语法知识库（全量 22 章）
> 适配项目：<https://github.com/llwslc/grammar-club>（旋元佑《语法俱乐部》目录结构）
> 用途：数据库建表、FSRS 卡片调度、课件 Skill 出题、RAG 检索、学习路径编排
> 交付内容：JSON Schema + 22 章全量数据集 + 建表 SQL + 加载校验脚本 + Cursor 开发提示词

## 0 文件清单

| 文件 | 说明 |
| --- | --- |
| `grammar_knowledge_full.md` | 本文档：规范、Schema、SQL、脚本、开发提示词 |
| `grammar_knowledge.json` | 机器可读数据集，22 条知识点，可直接入库或校验 |

版权提示：本文档只定义**结构**与**知识点划分**，不包含 grammar-club 原文内容。后续按 `source_ref` 抓取正文、例句前，请自行核对原书版权，不建议直接商用原文。

## 1 整体说明

- **分级**：`junior`（初中｜义务教育英语课标 2022 版三级）、`senior`（高中）
- **依赖**：`depends_on` 是拓扑前置关系，用于学习路径排序、卡片解锁判断
- **标签**：固定枚举，用于专项组卷、考点筛选、推荐
- **主键**：`id` 统一格式 `grammar-{kebab-case}`，全局唯一
- **回源**：`source_ref` 对应 grammar-club 章节目录（`chapter-01` ~ `chapter-22`），用于定位原文

## 2 22 章知识点总览

| 章 | id | 名称 | 级别 | 直接依赖 | 标签 | 高频考点 |
| --- | --- | --- | --- | --- | --- | --- |
| 01 | grammar-basic-sentence-complement | 基本句型及补语 | junior | — | 句法、写作常用 | 是 |
| 02 | grammar-noun-phrase-article | 名词词组与冠词 | junior | 01 | 词法、冠词、完形高频、改错高频 | 是 |
| 03 | grammar-tense | 动词时态 | junior | 01 | 时态、句法、完形高频、写作常用 | 是 |
| 04 | grammar-infinitive | 不定词短语（不定式） | senior | 03, 01 | 非谓语、句法、改错高频 | 是 |
| 05 | grammar-gerund | 动名词 | senior | 03, 04 | 非谓语、句法、易混辨析 | 是 |
| 06 | grammar-participle | 分词 | senior | 03, 05 | 非谓语、句法、完形高频、改错高频 | 是 |
| 07 | grammar-adjective | 形容词 | junior | 01 | 词法、形容词副词、比较等级 | 是 |
| 08 | grammar-adverb | 副词 | junior | 07 | 词法、形容词副词、比较等级 | 是 |
| 09 | grammar-mood | 语气（情态与虚拟基础） | senior | 03 | 情态动词、虚拟语气、句法 | 是 |
| 10 | grammar-preposition | 介系词（介词） | junior | 01 | 词法、介词、完形高频、改错高频 | 是 |
| 11 | grammar-subject-verb-agreement | 主语动词一致性 | junior | 01, 02 | 主谓一致、改错高频 | 是 |
| 12 | grammar-noun-clause | 名词从句 | senior | 01, 03 | 从句、句法、完形高频、写作常用 | 是 |
| 13 | grammar-adverbial-clause | 副词从句（状语从句） | junior | 01 | 从句、句法、连词、完形高频 | 是 |
| 14 | grammar-relative-clause | 关系从句（定语从句） | senior | 13, 12 | 从句、句法、完形高频、写作常用 | 是 |
| 15 | grammar-coordinate-clause | 对等连接词与对等从句 | junior | 01 | 句法、连词、写作常用 | 是 |
| 16 | grammar-clause-reduction-general | 从属从句简化的通则 | senior | 14, 12, 13 | 从句、省略、特殊句式 | 否 |
| 17 | grammar-adjective-clause-reduction | 形容词从句简化 | senior | 16, 14 | 从句、省略、非谓语 | 否 |
| 18 | grammar-noun-clause-reduction | 名词从句简化 | senior | 16, 12 | 从句、省略、非谓语 | 否 |
| 19 | grammar-adverbial-clause-reduction-1 | 副词从句简化之一 | senior | 16, 13 | 从句、省略、非谓语 | 否 |
| 20 | grammar-adverbial-clause-reduction-2 | 副词从句简化之二 | senior | 19 | 从句、省略、非谓语 | 否 |
| 21 | grammar-clause-reduction-practice | 简化从句综合练习 | senior | 20, 18, 17 | 从句、易混辨析 | 否 |
| 22 | grammar-inversion | 倒装句 | senior | 01, 13 | 倒装、特殊句式、改错高频 | 是 |

依赖图主干：

```
01 基本句型
 ├─02 名词词组与冠词 ─┬─11 主谓一致
 ├─03 动词时态 ───────┼─04 不定式 → 05 动名词 → 06 分词
 │                    ├─09 语气
 │                    └─12 名词从句
 ├─07 形容词 → 08 副词
 ├─10 介词
 ├─13 副词从句 ───────┬─14 定语从句
 │                    └─22 倒装
 └─15 并列句

16 从句简化通则（依赖 12/13/14）
 ├─17 形容词从句简化
 ├─18 名词从句简化
 └─19 副词从句简化一 → 20 简化二 → 21 综合练习
```

## 3 JSON Schema（Draft-07）

```json
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "title": "AcquireEnglish 初高中英语语法知识点库 Schema",
  "description": "适配 grammar-club 22 章：分级、依赖、考点标签、FSRS 路径、课件生成",
  "type": "object",
  "properties": {
    "meta": {
      "type": "object",
      "properties": {
        "version": { "type": "string" },
        "top_schema": { "type": "string" },
        "source_base": { "type": "string" },
        "notice": { "type": "string" }
      }
    },
    "grammar_list": {
      "type": "array",
      "items": {
        "type": "object",
        "properties": {
          "id": { "type": "string", "pattern": "^grammar-[a-z0-9-]+$" },
          "name": { "type": "string" },
          "level": { "type": "string", "enum": ["junior", "senior"] },
          "parent_id": { "type": ["string", "null"], "default": null },
          "depends_on": {
            "type": "array",
            "items": { "type": "string", "pattern": "^grammar-[a-z0-9-]+$" }
          },
          "tags": {
            "type": "array",
            "minItems": 1,
            "items": {
              "type": "string",
              "enum": [
                "词法", "句法", "时态", "语态", "非谓语", "从句", "连词", "介词",
                "主谓一致", "冠词", "代词", "形容词副词", "情态动词", "虚拟语气",
                "倒装", "强调句", "省略", "比较等级", "特殊句式", "易混辨析",
                "完形高频", "写作常用", "改错高频"
              ]
            }
          },
          "brief": { "type": "string", "maxLength": 120 },
          "source_ref": { "type": "string", "pattern": "^chapter-[0-9]{2}$" },
          "is_exam_key": { "type": "boolean", "default": false }
        },
        "required": [
          "id", "name", "level", "parent_id", "depends_on",
          "tags", "brief", "source_ref", "is_exam_key"
        ],
        "additionalProperties": false
      }
    }
  },
  "required": ["grammar_list"],
  "additionalProperties": false
}
```

字段语义：

| 字段 | 类型 | 含义 |
| --- | --- | --- |
| `id` | string | 全局唯一知识点 ID |
| `name` | string | 知识点名称 |
| `level` | enum | `junior` 初中 / `senior` 高中 |
| `parent_id` | string\|null | 树形父节点，根节点为 null |
| `depends_on` | string[] | 前置依赖，学习顺序约束 |
| `tags` | enum[] | 考点标签 |
| `brief` | string | 一句话定义，用于卡片标题、RAG 摘要 |
| `source_ref` | string | grammar-club 章节目录映射 |
| `is_exam_key` | boolean | 是否中高考高频考点 |

## 4 数据集

完整 22 条数据见同目录 `grammar_knowledge.json`，结构为 `{ meta, grammar_list[] }`。

单个条目示例（可直接对照字段）：

```json
{
  "id": "grammar-relative-clause",
  "name": "关系从句（定语从句）",
  "level": "senior",
  "parent_id": "grammar-adverbial-clause",
  "depends_on": ["grammar-adverbial-clause", "grammar-noun-clause"],
  "tags": ["从句", "句法", "完形高频", "写作常用"],
  "brief": "修饰名词的形容词性从句；关系代词 that/which/who/whose、关系副词 when/where/why",
  "source_ref": "chapter-14",
  "is_exam_key": true
}
```

数据统计（可用于自检）：共 22 条，`junior` 9 条、`senior` 13 条，高频考点 16 条。

## 5 建表 SQL（SQLite / MySQL 通用）

三张表：主表 + 标签多对多 + 依赖多对多。依赖拆表是为了做拓扑排序与解锁判断，不把数组塞进主表。

```sql
CREATE TABLE grammar_node (
  id            VARCHAR(64)  PRIMARY KEY,
  name          VARCHAR(128) NOT NULL,
  level         VARCHAR(16)  NOT NULL CHECK (level IN ('junior','senior')),
  parent_id     VARCHAR(64)  NULL,
  brief         TEXT         NOT NULL,
  source_ref    VARCHAR(128) NOT NULL,
  is_exam_key   BOOLEAN      DEFAULT 0,
  content       MEDIUMTEXT   NULL COMMENT '章节原文，回源抓取后写入',
  examples      JSON         NULL COMMENT '例句数组',
  common_mistakes JSON       NULL COMMENT '易错点数组',
  difficulty_score TINYINT   DEFAULT 5 COMMENT '0-10 难度分',
  created_at    TIMESTAMP    DEFAULT CURRENT_TIMESTAMP,
  updated_at    TIMESTAMP    DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  FOREIGN KEY (parent_id) REFERENCES grammar_node(id)
);

CREATE TABLE grammar_tag (
  grammar_id VARCHAR(64) NOT NULL,
  tag        VARCHAR(32) NOT NULL,
  PRIMARY KEY (grammar_id, tag),
  FOREIGN KEY (grammar_id) REFERENCES grammar_node(id)
);

CREATE TABLE grammar_depends (
  grammar_id VARCHAR(64) NOT NULL,
  depend_id  VARCHAR(64) NOT NULL,
  PRIMARY KEY (grammar_id, depend_id),
  FOREIGN KEY (grammar_id) REFERENCES grammar_node(id),
  FOREIGN KEY (depend_id)  REFERENCES grammar_node(id)
);

CREATE INDEX idx_grammar_level  ON grammar_node(level);
CREATE INDEX idx_grammar_parent ON grammar_node(parent_id);
CREATE INDEX idx_tag_tag        ON grammar_tag(tag);
CREATE INDEX idx_depends_depend ON grammar_depends(depend_id);
```

SQLite 侧注意：`ON UPDATE CURRENT_TIMESTAMP` 与 `MEDIUMTEXT`、`COMMENT` 需替换为 `TEXT` 并用触发器维护 `updated_at`。

## 6 加载与校验脚本

`load_grammar.py`：读取 JSON → 结构校验 → 循环依赖检测 → 写入数据库 → 输出拓扑学习顺序。

```python
"""load_grammar.py —— 语法知识库加载、校验、入库"""
import json
import sqlite3
from collections import deque
from typing import Dict, List, Set

VALID_LEVELS = {"junior", "senior"}
VALID_TAGS = {
    "词法", "句法", "时态", "语态", "非谓语", "从句", "连词", "介词",
    "主谓一致", "冠词", "代词", "形容词副词", "情态动词", "虚拟语气",
    "倒装", "强调句", "省略", "比较等级", "特殊句式", "易混辨析",
    "完形高频", "写作常用", "改错高频",
}
REQUIRED = ["id", "name", "level", "parent_id", "depends_on",
            "tags", "brief", "source_ref", "is_exam_key"]


def load(path: str) -> Dict:
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def validate(data: Dict) -> List[str]:
    """返回错误列表，空列表表示通过"""
    errors: List[str] = []
    nodes = data.get("grammar_list", [])
    ids = {n["id"] for n in nodes}
    if len(ids) != len(nodes):
        errors.append("存在重复 id")
    for n in nodes:
        for field in REQUIRED:
            if field not in n:
                errors.append(f"{n.get('id')}: 缺少字段 {field}")
        if n.get("level") not in VALID_LEVELS:
            errors.append(f"{n['id']}: 非法 level {n.get('level')}")
        bad_tags = set(n.get("tags", [])) - VALID_TAGS
        if bad_tags:
            errors.append(f"{n['id']}: 非法标签 {bad_tags}")
        if n.get("parent_id") and n["parent_id"] not in ids:
            errors.append(f"{n['id']}: parent_id 不存在 {n['parent_id']}")
        for dep in n.get("depends_on", []):
            if dep not in ids:
                errors.append(f"{n['id']}: 依赖不存在 {dep}")
            if dep == n["id"]:
                errors.append(f"{n['id']}: 自依赖")
    return errors


def find_cycles(nodes: List[Dict]) -> List[str]:
    """拓扑排序，返回未能排序的节点（即环上的节点）"""
    graph = {n["id"]: list(n["depends_on"]) for n in nodes}
    indeg = {gid: len(deps) for gid, deps in graph.items()}
    # 依赖 → 被依赖 方向的邻接表
    rev = {gid: [] for gid in graph}
    for gid, deps in graph.items():
        for d in deps:
            rev[d].append(gid)
    q = deque([g for g, d in indeg.items() if d == 0])
    visited: Set[str] = set()
    while q:
        cur = q.popleft()
        visited.add(cur)
        for nxt in rev[cur]:
            indeg[nxt] -= 1
            if indeg[nxt] == 0:
                q.append(nxt)
    return [g for g in graph if g not in visited]


def topo_order(nodes: List[Dict]) -> List[str]:
    """返回可直接用于学习路径的线性顺序（依赖先出现）"""
    graph = {n["id"]: list(n["depends_on"]) for n in nodes}
    order: List[str] = []
    done: Set[str] = set()
    remaining = set(graph)
    while remaining:
        ready = [g for g in remaining if all(d in done for d in graph[g])]
        if not ready:
            raise ValueError(f"存在循环依赖：{sorted(remaining)}")
        for g in sorted(ready):
            order.append(g)
            done.add(g)
            remaining.discard(g)
    return order


def import_sqlite(data: Dict, db_path: str = "grammar.db") -> None:
    conn = sqlite3.connect(db_path)
    cur = conn.cursor()
    cur.executescript("""
    PRAGMA foreign_keys = ON;
    CREATE TABLE IF NOT EXISTS grammar_node (
      id TEXT PRIMARY KEY, name TEXT NOT NULL,
      level TEXT NOT NULL CHECK (level IN ('junior','senior')),
      parent_id TEXT NULL, brief TEXT NOT NULL, source_ref TEXT NOT NULL,
      is_exam_key INTEGER DEFAULT 0,
      content TEXT, examples TEXT, common_mistakes TEXT,
      difficulty_score INTEGER DEFAULT 5,
      FOREIGN KEY (parent_id) REFERENCES grammar_node(id)
    );
    CREATE TABLE IF NOT EXISTS grammar_tag (
      grammar_id TEXT NOT NULL, tag TEXT NOT NULL,
      PRIMARY KEY (grammar_id, tag),
      FOREIGN KEY (grammar_id) REFERENCES grammar_node(id)
    );
    CREATE TABLE IF NOT EXISTS grammar_depends (
      grammar_id TEXT NOT NULL, depend_id TEXT NOT NULL,
      PRIMARY KEY (grammar_id, depend_id),
      FOREIGN KEY (grammar_id) REFERENCES grammar_node(id),
      FOREIGN KEY (depend_id)  REFERENCES grammar_node(id)
    );
    """)
    # 先父节点、后子节点，避免外键约束报错
    for gid in topo_order(data["grammar_list"]):
        n = next(x for x in data["grammar_list"] if x["id"] == gid)
        cur.execute(
            "INSERT OR REPLACE INTO grammar_node "
            "(id,name,level,parent_id,brief,source_ref,is_exam_key) "
            "VALUES (?,?,?,?,?,?,?)",
            (n["id"], n["name"], n["level"], n["parent_id"],
             n["brief"], n["source_ref"], int(n["is_exam_key"])),
        )
        cur.executemany(
            "INSERT OR REPLACE INTO grammar_tag (grammar_id, tag) VALUES (?,?)",
            [(n["id"], t) for t in n["tags"]],
        )
        cur.executemany(
            "INSERT OR REPLACE INTO grammar_depends (grammar_id, depend_id) VALUES (?,?)",
            [(n["id"], d) for d in n["depends_on"]],
        )
    conn.commit()
    conn.close()


if __name__ == "__main__":
    cfg = load("grammar_knowledge.json")
    errs = validate(cfg)
    if errs:
        raise SystemExit("结构校验失败：\n" + "\n".join(errs))
    cycles = find_cycles(cfg["grammar_list"])
    if cycles:
        raise SystemExit(f"循环依赖：{cycles}")
    print("结构校验通过，节点数：", len(cfg["grammar_list"]))
    print("建议学习顺序：")
    for i, gid in enumerate(topo_order(cfg["grammar_list"]), 1):
        print(f"  {i:02d}. {gid}")
    import_sqlite(cfg)
    print("已写入 grammar.db")
```

常用查询：

```sql
-- 按级别 + 标签筛选
SELECT n.id, n.name, n.level
FROM grammar_node n
JOIN grammar_tag t ON t.grammar_id = n.id
WHERE n.level = 'senior' AND t.tag = '完形高频';

-- 某知识点的前置链（递归 CTE，SQLite / MySQL 8 通用）
WITH RECURSIVE pre(id) AS (
  SELECT depend_id FROM grammar_depends WHERE grammar_id = 'grammar-participle'
  UNION
  SELECT d.depend_id FROM grammar_depends d JOIN pre p ON d.grammar_id = p.id
)
SELECT id FROM pre;
```

## 7 扩展字段（不改动原有 Schema，写入数据库侧）

| 字段 | 类型 | 用途 |
| --- | --- | --- |
| `content` | text | grammar-club 章节原文（回源抓取） |
| `examples` | json | 例句数组，含中英对照 |
| `common_mistakes` | json | 易错点数组 |
| `difficulty_score` | int 0–10 | 难度分，排序与推荐 |
| `fsrs_group_id` | string | 绑定 FSRS 卡组 |

## 8 Cursor 开发提示词

把下面整段作为项目内 `.cursor/rules/grammar.md` 或首轮对话内容：

```text
# 项目背景
本仓库实现"爱快英语（AcquireEnglish）"语法模块，数据规范见 grammar_knowledge_full.md，
结构化数据见 grammar_knowledge.json（22 条，覆盖 grammar-club 全 22 章）。

# 任务
1. 复用 load_grammar.py 的 validate / find_cycles / topo_order / import_sqlite，
   补齐 MySQL 版本写入函数，保留 SQLite 版本作为本地开发库。
2. 爬虫脚本：clone grammar-club 仓库，读取其章节目录，按 source_ref
   （chapter-01..22）匹配 markdown 文件，抽取：章节标题、小节标题、正文段落、例句、
   易错提示，写入 grammar_node 的 content / examples / common_mistakes 字段。
   要求：解析失败时记录日志并跳过，不中断整体流程；正文清洗为纯文本或受限 markdown。
3. FastAPI 接口：
   - GET /grammar/tree?level=junior|senior  返回树形结构
   - GET /grammar/filter?level=&tags=a,b     组合筛选
   - GET /grammar/{id}/prerequisites         递归返回前置链
   - GET /grammar/next?learned=id1,id2       返回当前可学节点（依赖已满足）
4. FSRS 适配：
   - 生成卡片前校验 depends_on 是否全部标记为已掌握，否则拒绝建卡并返回缺失前置
   - 卡片字段：grammar_id、front（知识点/例句）、back（解释/易错点）、tags、difficulty_score
5. 课件生成：按 grammar_id + 题型（选择/填空/改错）调用模型生成练习题，
   题目结构 { stem, options?, answer, explanation, grammar_id, difficulty }，
   答案必须能由 brief 与例句推导，禁止超出该知识点范围。
6. 全部代码类型注解完整，函数带 docstring；新增逻辑需有最小单元测试覆盖
   （重点测循环依赖检测、拓扑顺序、解锁判断）。
```

## 9 接入建议

1. 以本文件的知识点树作为**唯一分类口径**，不额外引入第二套大纲，避免同义节点重复建卡。
2. `brief` 只写定义，讲解内容全部走 `content`，让 RAG 检索与卡片摘要分离。
3. 高频考点（`is_exam_key = true`）优先排入默认学习路径，17–21 章的简化类知识点作为进阶选修。
4. 抓取 grammar-club 原文仅用于内部学习与结构化标注，对外发布前替换为自撰例句或已授权素材。

> （注：部分内容由豆包 AI 生成）