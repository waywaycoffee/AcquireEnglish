import 'package:flutter/material.dart';

/// 品牌色板：主 App（黑红）与森林守卫（夜森林）共用的唯一取色入口。
///
/// 规则（见 `design/game-replica/visual-system.md`）：
/// 1. 深墨底 `inkBase` 是全 App 统一背景，游戏场景底色向其靠拢，不用纯绿当底；
/// 2. 红色有两层语义，永不混用：
///    - `brandRed` / `brandRedSoft`：学习区的品牌色（主按钮、进度、强调）；
///    - `danger`：仅表示危险（血量告急、Boss 攻击、错误作答）。
///    进游戏后品牌强调交给 `gold` / `candy` 承接，红色只留危险与退出。
/// 3. `candy` / `gold` 是奖励语义，只用于糖果、碎片、进化、抽奖，不做危险提示。
/// 4. `leaf*` 是场景色（植物、地形），不得用于界面底或按钮主色。
class BrandPalette {
  BrandPalette._();

  // —— 基底 ——
  /// 全 App 深墨背景。
  static const Color inkBase = Color(0xFF14181A);

  /// 略浅一档的卡片底（深色模式下与主 App surface 对齐）。
  static const Color inkSurface = Color(0xFF1C1F22);

  /// 亮色页面底（学习区浅色版）。
  static const Color paperBase = Color(0xFFF3F4F7);

  // —— 品牌：学习区 ——
  static const Color brandRed = Color(0xFFD94838);
  static const Color brandRedSoft = Color(0xFFF26D5B);
  static const Color brandPink = Color(0xFFFFD6CF);

  // —— 奖励语义（游戏区品牌强调也走这里）——
  static const Color gold = Color(0xFFFFC23C);
  static const Color candy = Color(0xFFF0663F);

  // —— 危险语义（唯一表示掉血 / 出错 / 警告）——
  static const Color danger = Color(0xFFE23B2E);
  static const Color dangerDeep = Color(0xFF8E1B13);

  // —— 场景色（仅地形与植物）——
  static const Color leaf = Color(0xFF5FA845);
  static const Color leafDark = Color(0xFF2F6B2C);
  static const Color leafNight = Color(0xFF1B2A20);

  // —— 文本 ——
  static const Color textOnDark = Color(0xFFF3F1EC);
  static const Color textOnDarkSoft = Color(0xB3F3F1EC);
  static const Color inkOnPaper = Color(0xFF2E3A2F);

  // —— 圆角与动效：两边共用，避免各写一套手感 ——
  static const double radiusCard = 18;
  static const double radiusSheet = 22;
  static const double radiusPill = 999;

  static const Duration durFast = Duration(milliseconds: 160);
  static const Duration durBase = Duration(milliseconds: 260);
  static const Duration durSlow = Duration(milliseconds: 420);
  static const Curve easeOutBrand = Curves.easeOutCubic;
  static const Curve easeInOutBrand = Curves.easeInOutCubic;
}
