# 词跃丛林（OpenGame platformer module）

基于 [OpenGame](https://github.com/leigest519/OpenGame) 官方 **platformer** 模板：

- `BasePlayer` + `PlatformerMovement`
- `BaseLevelScene` 生命周期 / 碰撞钩子
- core `Preloader` / `TitleScreen` / 结算 UI 场景图

玩法层（词台、gloss、点心结算、Flutter 桥）在 `src/ciyue/` 与 `CiyueLevelScene`。

## 开发

```bash
cd tools/opengame-proto/ciyue-jungle
npm install
npm run dev
```

## 打进 App

```bash
npm run build
# dist/ → apps/mobile/assets/webview/ciyue_jungle/
```
