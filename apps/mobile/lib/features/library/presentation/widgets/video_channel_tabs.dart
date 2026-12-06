/// 视频页的二级页标识。
///
/// 来源 Tab 已取消（C 方案）：首页只有一层货架，片源不再作为一级导航。
/// 这个枚举只用于「从首页工具入口进入的二级页」与深链参数兼容。
enum LibraryShelfTab {
  bilibili,
  englishBrowse,
  drama,
  youtube,
  dubbing,
  earGrind,
}