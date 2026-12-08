# 游戏资产包（assets/）

## 引用方式

- 静态资源目录：`assets/`，代码按 `manifest.json` 中的 `file` 字段加载。
- 示例路径（相对工程根目录）：
  - 宠物：`/assets/wg-pet-sparkFrog.png`
  - 怪物：`/assets/wg-mob-slime.png`
  - 图标：`/assets/wg-ui-candy.png`
  - 背景：`/assets/wg-td-bg.png`
  - 装饰：`/assets/wg-td-portal.png`
- 若某张图后续仅能导出 JPG，可把后缀改为 `.jpg`，加载端按 `png → jpg` 顺序回退。

## 清单与规格

| 文件 | 类别 | 内容 | 尺寸 | 透明底 |
| --- | --- | --- | --- | --- |
| wg-td-bg.png | 背景 | 塔防森林土路透视 | 1080×1920 | 否 |
| wg-pachinko-bg.png | 背景 | 弹珠台木框深绿背板 | 1080×1920 | 否 |
| wg-hub-bg.png | 背景 | 图鉴/交易森林入口插画 | 1080×1920 | 否 |
| wg-pet-sparkFrog.png | 宠物 | 火系焰蛙 | 512×512 | 是 |
| wg-pet-dewMush.png | 宠物 | 水系露菇 | 512×512 | 是 |
| wg-pet-leafCat.png | 宠物 | 草系叶猫 | 512×512 | 是 |
| wg-pet-pebbleBug.png | 宠物 | 岩系石虫 | 512×512 | 是 |
| wg-pet-voltPup.png | 宠物 | 电系电犬 | 512×512 | 是 |
| wg-mob-slime.png | 怪物 | 普通绿叶史莱姆 | 256×256 | 是 |
| wg-mob-slime-elite.png | 怪物 | 精英紫孢史莱姆 | 256×256 | 是 |
| wg-ui-candy.png | 图标 | 单词糖果 | 128×128 | 是 |
| wg-ui-marble.png | 图标 | 弹珠 | 128×128 | 是 |
| wg-ui-shard.png | 图标 | 碎片 | 128×128 | 是 |
| wg-ui-shield.png | 图标 | 护盾符 | 128×128 | 是 |
| wg-td-portal.png | 装饰 | 词汇之门拱门 | 512×512 | 是 |
| wg-td-pedestal.png | 装饰 | 石质圆台底座 | 320×200 | 是 |

## 规范

- 命名：小写、下划线分词；前缀 `wg-`，类别后缀 `pet- / mob- / ui- / td-`。
- 角色、怪物、图标、装饰为透明底 PNG；背景为不透明竖屏图。
- 全部为原创生成，仅参考 Q 版治愈森林视觉风格，不含任何受版权保护的原版角色、贴图或名称。
- 当前为静态单图，不含多帧序列、骨骼动画与 3D 模型。
