# grammar-club 内容来源说明

- 上游：https://github.com/llwslc/grammar-club  
- 原著：《语法俱乐部》旋元佑（经典传讯等版本）  
- 用途：AcquireEnglish **语法知识图谱 / 脚手架细项** 的结构化种子（章节 → 小节 → 短例句）  
- **不**把全书 markdown 打进 APK；App 仅加载 `apps/mobile/assets/grammar/grammar_club_graph.json`  
- 完整阅读请指向上游在线版：https://llwslc.github.io/grammar-club  
- 用户遭遇例句（视频 / 阅读 / 情景记忆）优先覆盖系统典型句；系统句标注「语法俱乐部 · 第 N 章」

重新抽取：

```bash
git clone --depth 1 https://github.com/llwslc/grammar-club.git /tmp/grammar-club
python3 tools/grammar_club/extract_graph.py /tmp/grammar-club/docs/content
```
