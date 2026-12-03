# 点读绘本 · 分类分栏设计

状态：**待确认**（Pencil 稿已出，尚未改 Flutter）

## 源文件

- Pencil：`apps/mobile/design/tapbook_shelf_categories.pen`
- 生成/渲染脚本：`apps/mobile/design/tapbook_shelf_categories.py`
- 确认图：`apps/mobile/design/exports/tapbook-shelf/01-phone-home.png`、`02-phone-categories.png`、`03-tablet.png`
- 样书封面：`apps/mobile/design/assets/tapbook-shelf/`

## 三张画面

1. **手机 · 分类分栏**：顶部主题筛选 chips；继续上次卡；每个主题一个区块，区块内 2 列卡片，不再是全量单列。
2. **手机 · 六类总览**：自然/植物/人体/动物/交通/环境六张分类卡，带数量与三本样书，进入后看该类。
3. **平板 · 三栏 + 主题侧栏**：左侧主题导航，右侧 3 列书卡；对应现有 >840 宽度 3 列逻辑。

## 设计口径

- 数据直接使用 catalog 的 `series` 与数量：自然 18、植物 5、人体 15、动物 13、交通 40、环境 9，总计 148。
- 手机分类内部为 **2 列**；平板为 **3 列 + 左侧分类栏**。
- 颜色沿用 `brandGreen #58CC02`，背景 `#F6F8F4`，卡片白底、16–18 圆角。
- 书卡含 A1 角标、标题、Day 编号；分类卡含数量与封面缩略图。

## 下一步

用户确认“按这个做”后，再改 `tap_picture_book_shelf_screen.dart`：手机 2 列、分类筛选、分类总览入口；平板接侧栏 + 3 列。
