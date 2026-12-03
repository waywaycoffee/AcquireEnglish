# 爱快英语 性能指标标准 + 性能检查清单（PRD 可直接粘贴）

## 一、性能指标验收标准（移动端 Release 包，中低端安卓 / 鸿蒙机型）

> 
> 基准机型：骁龙 778G / 麒麟 9000，排除高温降频场景
> | 指标项 | 合格阈值 | 优秀阈值 | 备注 |
> | ---- | ---- | ---- | ---- |
> | 页面滑动 FPS | ≥45fps | ≥55fps | 单词列表、绘本阅读页；连续上下滑动，无持续掉帧 |
> | 单帧主线程耗时 | ≤22ms | ≤16.6ms | 超过 22ms 明显感知卡顿；超过 50ms 出现明显掉帧 |
> | 页面冷启动 | ≤2000ms | ≤1000ms | 单词卡首页，从点击图标到页面可交互 |
> | 页面热切换 | ≤400ms | ≤200ms | 词书 ↔ 单词星图 ↔ AI 导师 页面跳转 |
> | 单词星图页面 FPS | ≥30fps | ≥45fps | 星图静止浏览；**页面切后台必须降到 0 帧，暂停渲染** |
> | 内存增量 | 页面退出回收后，内存回落差值≤80MB | ≤40MB | 重点：WebView+Three.js 离开页面必须释放 GPU 资源 |
> | 动画（星图点亮 / 数字人讲解） | ≥40fps | ≥50fps | 星图飞行、粒子点亮动画 |
> | 滑动埋点 | 单条埋点耗时＜3ms，不阻塞 UI | - | 禁止 onScroll 每帧上报埋点，采用节流合并上报 |

> 
> 红线规则：
> 
> 
> 1. 打开过单词星图页面，返回单词列表，**FPS 不得下降超过 5 帧**，否则判定缺陷；
> 2. 页面进入后台，WebGL 渲染循环必须暂停，粒子、动画停止更新；
> 3. Debug 包仅用于开发调试，性能指标不作为上线验收依据，上线验收一律用 Release 包。

## 二、性能逐项检查清单（开发 / 测试自测，逐条勾选）

### ✅ 基础环境检查

- 使用 Release 包测试，关闭 Profiler 调试日志、断言、debug 校验逻辑
- 测试前手机冷却，无发热，关闭省电 / 性能限制模式
- 区分：页面卡顿是**CPU 主线程阻塞**还是**GPU 渲染瓶颈**

### ✅ 单词星图（Three.js WebView）专项【最高优先级】

- 页面 visibilitychange 监听：页面隐藏时，暂停`requestAnimationFrame`渲染循环；页面可见再恢复
- 页面销毁：释放 Geometry、Texture、Shader、Points 粒子资源；销毁 WebGL 上下文
- 画布 DPR 限制：最大限制`devicePixelRatio=1.5`，不直接使用原生 3 倍 DPR
- 粒子系统：静止状态不逐帧更新粒子顶点；仅动画播放阶段启用粒子，动画结束回收
- 降低常驻节点：默认加载节点上限≤120，聚类节点折叠，不一次性展开全部单词
- WebView 不可见时，不持续执行 JS 计算、定时器轮询

### ✅ 单词列表页（上下滑动不跟手专项）

- 启用**虚拟列表（懒加载复用 Item）**，仅渲染视口内卡片
- Item 卡片固定高度，消除动态文字高度带来的 layout thrashing 布局抖动
- 卡片组件简化：移除多层`blur/opacity/shadow`叠加效果；减少 UI 嵌套层级
- 滚动回调（onScroll）**禁止同步任务**：禁止同步查 SQLite、FSRS 计算、解析大 JSON
- FSRS 熟练度、用户薄弱点计算、词库解析全部放到异步线程 / WebWorker，不占用 UI 主线程
- 图片资源：预压缩，本地缓存；视口外图片停止解码，回收图片内存

### ✅ 动画、音效、埋点

- 全局常驻呼吸动画、进度动画，页面滑滚时降低刷新频率或暂停
- 埋点：滚动事件节流（最小间隔 200ms 合并上报），禁止每帧触发埋点请求
- 音效资源：非播放时释放 Audio 资源；音效解码异步，不阻塞主线程
- 星图点亮动画队列：连续多个单词点亮，串行执行，禁止并行大量粒子动画

### ✅ IO & 数据库

- SQLite 单词库、复习记录：查询全部异步，增加常用词表 / 熟练度缓存
- 列表预加载：滑动预取数据做节流，不能在滑动瞬间同步等待接口返回
- 大 JSON 词库文件，提前分片解析，不在页面打开瞬间一次性全量加载

### ✅ 复现验证用的测试用例

1. 打开单词列表，持续上下滑动，观察 FPS；
2. 进入单词星图，浏览，返回单词列表，再次滑动，对比 FPS；
3. 连续完成 10 个单词，触发星图点亮动画，动画结束后返回列表滑动；
4. App 切后台 30s，切回前台，检查页面是否卡顿、内存是否持续上涨。

## 三、缺陷分级标准

- P0 阻断级：进入星图页面返回列表后，滑动严重掉帧（FPS＜30），无法正常使用，上线前必须修复
- P1 严重：页面冷启动超时，频繁卡顿，偶现掉帧，迭代优先修复
- P2 优化：FPS 达标但偶尔微卡顿，低优先级优化

## 四、快速定位工具指引

1. Flutter/ArkUI：自带性能面板，查看 UI 线程、GPU 线程耗时
2. WebView 页面：Chrome DevTools Performance 录制，定位长任务、渲染耗时
3. 内存：监测 Memory 曲线，看页面进出后内存是否持续泄漏

## 五、配套前端代码片段：Three.js 页面隐藏自动暂停渲染

```
let renderLoopId = null;
function startRenderLoop() {
    function render() {
        // 渲染逻辑
        renderer.render(scene, camera);
        renderLoopId = requestAnimationFrame(render);
    }
    stopRenderLoop();
    renderLoopId = requestAnimationFrame(render);
}
function stopRenderLoop() {
    if(renderLoopId) {
        cancelAnimationFrame(renderLoopId);
        renderLoopId = null;
    }
}
// 监听页面可见性
document.addEventListener('visibilitychange', ()=>{
    if(document.hidden){
        stopRenderLoop();
    }else{
        startRenderLoop();
    }
})
```
