# grammar-club 内容来源说明

- 上游：https://github.com/llwslc/grammar-club  
- 原著：《语法俱乐部》旋元佑（经典传讯等版本）  
- 用途：AcquireEnglish **语法知识图谱 / 脚手架细项** 的结构化种子（章节 → 小节 → 短例句）  
- **不**把全书或全量图谱打进 APK；数据在 **ECS** `services/api/data/grammar_club/`，App 按展开调用：  
  - `GET /api/grammar/graph/outline`  
  - `GET /api/grammar/graph/chapters/{1..22}`  
- 完整阅读请指向上游在线版：https://llwslc.github.io/grammar-club  
- 用户遭遇例句优先覆盖系统典型句

重新抽取并写入 ECS 数据目录：

```bash
git clone --depth 1 https://github.com/llwslc/grammar-club.git /tmp/grammar-club
python3 tools/grammar_club/extract_graph.py /tmp/grammar-club/docs/content
```
