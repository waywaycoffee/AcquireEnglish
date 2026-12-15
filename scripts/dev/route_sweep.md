# Android 逐页采样

使用项目构建队列，额外参数为 `EXTRA_ARGS="--dart-define=APP_UPDATE_OFF=true --dart-define=PERF_LOG=true --dart-define=ROUTE_SWEEP=true"`。仅用于本地测试。构建后按项目规则独占测试机，设置 ADB_SERIAL，核对应用已经登录且手机处于前台可用状态，再运行 `python3 scripts/dev/route_sweep.py 设备构建号 路径.jsonl`。脚本将重启本应用。测试结束释放设备。普通正式构建没有自动导航功能。

工具枚举运行时路由，跳过动态参数及需会话或可能改变状态的入口。打开后等待 650 ms，若检测到可滚动纵向区域则往返滚动。opened 表示路由匹配且检查时未发现 Flutter ErrorWidget，不能证明业务数据已加载完成。另行检查重定向、遮挡、失败、未测条目与 push.csv 中的命令式导航调用点。路由层数不等于实际点击层级。

帧预算取采样开始时 Flutter 报告的显示刷新率倒数。slow 指 build 或 raster 耗时超预算，p95Us 为两者较大值的第 95 百分位。activeFps 由 Flutter vsync 时间间隔估计，排除超过 100 ms 的间隔并另计 longGaps，这些间隔可能是静止或卡死。interval95Us 采用同样的间隔样本。短窗口和 Flutter 批量回调有边界误差。不能拿它当实际屏幕呈现帧率或跨设备基准。采样不足、切换和静态页需单独核实。

使用 `python3 scripts/dev/route_report.py 路径.jsonl` 生成同目录离线筛选报告。第二轮工具使用固定样例打开部分参数化路径，并按开始帧时间戳过滤跨页回调。其余带参数路由、被覆盖或重定向的页面不计入有效样本。

## 深层页面与验收

测试包同时枚举 GoRouter 路径和 sweep_pages.dart 中注册的独立 Navigator 页面，后者以 push/ 开头。直接打开页面可以检验构建和滚动，完整的父子导航、返回栈与各业务状态仍需另测。push.csv 中的静态调用点可能指向相同页面，不能直接计作页面数。测试仅选择已有插图的闪卡和已有试卷，关闭视频自动播放。设备本地解析样本编号，报告只保留模板。

可重复使用参数 `--only /settings/preferences --only push/game-map` 做定向复测。报告中的暂定渲染预算按设备刷新率计算，最少 30 帧、P95 不超过单帧预算且超预算率不超过 1%。低样本、缺失、重定向、被遮挡、错误和失败均不能视为通过。报告不测触摸延迟或 GPU 实际呈现时刻，帧间隔和长停顿需另查。
