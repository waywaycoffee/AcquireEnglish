# 点读绘本 · 系列选书 + 分类分栏设计

状态：**待确认**（Pencil 稿已出，尚未改 Flutter）

## 源文件

- Pencil：`apps/mobile/design/tapbook_shelf_categories.pen`
- 生成/渲染脚本：`apps/mobile/design/tapbook_shelf_categories.py`
- 确认图：`apps/mobile/design/exports/tapbook-shelf/01-phone-home.png`、`02-phone-categories.png`、`03-tablet.png`
- 样书封面：`apps/mobile/design/assets/tapbook-shelf/`

## 三张画面

1. **手机 · 系列 + 分类分栏**：顶部系列 chips（全部 / 科普 / Book Dash / RAZ / 牛津树，可横向滑动到廖彩杏、海尼曼）；下面按科普系列的 6 个主题分栏，每栏 2 列卡片。
2. **手机 · 按系列选书**：六张系列卡：科普 100、Book Dash 47、RAZ、牛津树、廖彩杏、海尼曼；未接入的系列显示「待接入」，已接入的显示数量和三本样书。
3. **平板 · 深色系列侧栏 + 三栏**：左侧系列导航，右侧 3 列书卡；对应现有 >840 宽度 3 列逻辑。

## 设计口径

- **深色 token 对齐** `AppDesignTokens`：背景 `#1A1C20`、卡片 `#22252E`、次级面 `#2A2E38`、正文 `#F3F4F6`、次要文字 `#9AA0AE`、品牌绿 `#58CC02`。
- 系列筛选与主题筛选分开：系列决定书目集合，主题只在科普系列内分栏。
- 当前已接入：科普 100、Book Dash 47（另有 1 本无 series，归其他）；RAZ / 牛津树 / 廖彩杏 / 海尼曼显示「待接入」，避免用假数量。
- 手机分类内部 **2 列**；平板 **3 列 + 左侧系列栏**。
- 书卡含 A1 角标、标题、「科普 · 2 页」元信息，便于和现有卡片样式衔接。

## 下一步

用户确认“按这个做”后，再改 `tap_picture_book_shelf_screen.dart`：
- 接入 series 筛选与「按系列选书」入口；
- 科普系列内保留 6 个主题分栏；
- 手机 2 列、平板左侧系列栏 + 3 列；
- 深色主题直接走 `AppDesignTokens`，不硬编码浅色底。
