# 小王子 · 分层复用伴读版

一本书的"动画互动伴读"原型，用来验证**不按句子出图**能不能撑起整本书的视觉。

线上：<https://ocnjs22s4q12.doubao.link/app/app_17khjyfu0g0>（app_id `app_17khjyfu0g0`）

## 核心思路

一张图服务多句，靠"背景层 + 角色层 + 镜头运动"合成，而不是一句一图。

同一幕里换句子只换字幕，画面靠缓慢推镜/平移保持活着；角色要不要出现、站在哪、多高，都是数据配置。

出图量对比（按 20 章书估算）：

| 做法 | 张数 | 说明 |
| --- | --- | --- |
| 逐句出图 | 600–1000 | 一句话一张，成本最高 |
| 逐幕出图 | 100–160 | 一场景一张，人物烘进图里 |
| **分层复用** | **30–60** | 背景 10–20 + 角色 3–6 + 道具若干 |

长篇的推荐路线：全书用 A 朗读版打底（零出图），挑 20–30% 高光章节做 B 动画版。

## 资产清单（11 张，已传长期链接）

背景（JPEG，无人物）：沙漠迫降地 `D8trbCfdtoEMfixzuEJc6EFgnXc`、海岸沙丘 `CpcYbb0ZaoMGnjxIdp1cJlVrnAf`、沙漠空地 `Ppv6byKscoka0Yx4RELcKdvAnEx`、木箱 `S3zRbfYE1o0LvDxYtyZc9UtFnrh`、星空沙丘 `DIhobyGnbo4gq5xwXERcb5hLnle`

角色（透明 PNG）：王子站立侧望 `R8Lub6Ic6odGNFxvk2Rc3rpGnic`、坐地写信 `BYRQbKi6qo4Qk0xqnfncaP3mnee`、仰望惊喜 `TknPbaE5aoKE4fxai77cwJXFn2c`、背手微笑 `DJfXbidwYo9bcYxtmO9cctggnde`、飞行员蹲姿 `IeLubjuIvoSi7oxgRbzcMIEXn9c`、小羊蜷卧 `Q6ribN0SQoC2flx2yZTcxNNenmM`

前缀：`https://media.doubao.com/space/api/box/stream/download/all_by_mount_point/`

`assets/raw`（28M 原图）和 `assets/opt`（3.2M 压缩图）不入库，按下面方法可重新生成。

## 重做资产

1. 背景：以原场景图为参考，用 image_edit 指令"去掉人物与羊，保留构图和色调"。背景可转 JPEG 压到 1100px / q72，单张 67–183KB。
2. 角色：image_gen `transparent=true` 生成，**必须以第一张角色图为设定参考图**，否则同一角色会出现不同围巾颜色和外套。角色只能存 PNG（JPEG 会丢透明）。
3. 抠底兜底：image_edit 二次生成可能返回 RGB 黑底而非 RGBA。检查 `im.mode`，若为 `RGB` 用 PIL：`floodfill`（KEY 洋红，thresh 34）→ 按 key 色建 alpha → `GaussianBlur(0.6)` → `MinFilter(3)` 腐蚀 1px 去白边 → `Blur(0.5)`。
4. 上线前用 `lark-cli drive +html-image-upload --file ./x.jpg` 换长期链接，直接写 HTML 用的就是长期地址。

macOS 的 `sips` 不能输出 webp。

## 页面结构

单文件 `prince-ab.html`，两张数据表驱动：

- `LIB` — 幕表。每幕 `{bg, cast:[...], lines:[...]}`，`lines` 是英文原文 + 中文译文 + 关键词 + 小测。
- `SHOTS` — 镜头表，每幕的推镜/平移参数。

角色定位：`{who, x(水平中心 0–1), y(脚底 0–1), h(高度占舞台), anim, flip, at(第几句出现), noShadow}`。

关键函数：`showShot(i)` 切幕、`stepLine()` 推进句子、`toQuiz()`/`answer()` 答题门、`setMode('read'|'film')` 切 A/B 两版。

两个易踩的点：

- **素材就绪门控**：`showShot` 里用 `new Image()` 逐张 onload 计数，全部就绪才启动镜头动画和字幕，兜底 `setTimeout(go, 7000)`。否则 17 张图并发下载时首屏会空白 10 秒以上，看起来像"角色没渲染"。
- **底栏避让**：页面底部有豆包注入的登录浮标，`.fbar` 的 `padding-bottom` 要留 36px，A 版正文 `.body` 要留 84px，否则会压住"继续"按钮和最后一个选项。

## 8 幕

| 幕 | 背景 | 角色 | 句数 |
| --- | --- | --- | --- |
| 1 迫降 | 沙漠迫降地 | 飞行员蹲姿 | 3 |
| 2 星空 | 星空沙丘 | — | 2 |
| 3 日出 | 海岸沙丘 | 王子站立侧望 | 3 |
| 4 微笑 | 沙漠空地 | 王子背手微笑 | 3 |
| 5 画箱子 | 沙漠空地 | 王子坐地写信 | 3 |
| 6 小羊 | 木箱 | 小羊（第 2 句出现） | 2 |
| 7 抬头 | 星空沙丘 | 王子仰望惊喜 | 3 |
| 8 尾声 | 海岸沙丘 | 王子站立（镜像） | 2 |

合计 21 句覆盖第一章原文。

## 截图验证

```bash
node shot.mjs "file://$PWD/prince-ab.html" '[{"wait":5000},{"eval":"setMode(\"film\");showShot(3);1"},{"wait":7000},{"shot":"/tmp/v.png"}]'
```

需要先起 Chrome：`--headless=new --remote-debugging-port=9333 --user-data-dir=/tmp/cg --no-first-run --disable-gpu`。
