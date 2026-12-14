import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'arcade.dart';

class DoorShortcut {
  const DoorShortcut(this.icon, this.label, String path)
    : route = path,
      onTap = null;
  const DoorShortcut.action(this.icon, this.label, VoidCallback action)
    : route = null,
      onTap = action;

  final IconData icon;
  final String label;
  final String? route;
  final VoidCallback? onTap;
}

/// Let the labels wrap and grow at large font sizes, without horizontal scrolling.
class ShortcutGroup extends StatelessWidget {
  const ShortcutGroup({required this.items, this.title, super.key});

  final List<DoorShortcut> items;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (title != null) ArcadeTitle(title!, hint: '${items.length} 个入口'),
        ArcadePanel(
          padding: 8,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              final double unit =
                  MediaQuery.textScalerOf(context).scale(12) * 5.25;
              final int cols =
                  items.length == 3 && box.maxWidth >= unit * 3 + 16
                  ? 3
                  : box.maxWidth >= 720 && items.length >= 8 && unit <= 78
                  ? 8
                  : box.maxWidth < unit * 4 + 24
                  ? 2
                  : 4;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final (int i, DoorShortcut item) in items.indexed)
                    SizedBox(
                      width: (box.maxWidth - 8 * (cols - 1)) / cols,
                      child: Material(
                        color: context.arcade.tile,
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: Semantics(
                          key: ValueKey<String>(
                            'shortcut-${item.route ?? item.label}',
                          ),
                          label: item.label,
                          hint: _hints[item.label],
                          button: true,
                          excludeSemantics: true,
                          onTap: item.onTap ?? () => context.push(item.route!),
                          child: InkWell(
                            onTap:
                                item.onTap ?? () => context.push(item.route!),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 6,
                                horizontal: 2,
                              ),
                              child: Column(
                                children: <Widget>[
                                  Icon(
                                    item.icon,
                                    size: 19,
                                    color: context.arcade.spectrum[i % 4],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    item.label,
                                    style: context.arcade.text(12),
                                    textAlign: TextAlign.center,
                                  ),
                                  if (_hints[item.label] != null)
                                    Text(
                                      _hints[item.label]!,
                                      style: context.arcade.text(
                                        10,
                                        context.arcade.mist,
                                        FontWeight.w500,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

const Map<String, String> _hints = <String, String>{
  '视频库': '我在看',
  '本地文件': '已导入',
  '磨耳朵': '听力',
  '配音': '练台词',
  '剧场': '看剧',
  'YouTube': '视频',
  '我的关注': '追更',
  '导入视频': '链接 / 文件',
  '在线书库': '选书',
  'AI 漫剧': '连载',
  '素材课程': '按主题',
  '词表导入': '导入生词',
  '小说': '原著',
  '绘本': '点读',
  '杂志': '精读',
  '课本': '教材',
  '本周口语': '练习计划',
  '私教课': '一对一',
  '双人对练': '找搭档',
  '核心句库': '9000 句',
  '拍照识词': '拍照讲解',
  '音素示范': '看口型',
  '场景对话': '情境练习',
  '口语错题': '待复习',
  '伴读首页': '继续学',
  '选择素材': '课本 / 视频',
  '课程模式': '按课学',
  '数字陪练': '练对话',
  '选词书': '按目标',
  '单词闪卡': '记忆',
  '语法图谱': '知识点',
  '考试备考': '专项',
  '听力小测': '听辨',
  '阅读小测': '理解',
  '错题本': '复习',
  '整卷模考': '限时',
  '国际音标': 'BBC',
  '美式音标': '慢速',
  '自然拼读': '拼读',
  '应用语块': '整句',
  '核心口语': '9000 句',
  '情景记忆': '复习',
  '学习报告': '分析',
  '徽章墙': '成就',
  '学习历程': '里程碑',
  '学习目标': '计划',
  '水平测试': '定级',
  '学习配置': '偏好',
  '会员中心': '权益',
  '资源社区': '分享',
  '设置': '账号与同步',
  '弹珠台': '抽伙伴',
  '宠物房': '互动',
  '赛季排行': '查看名次',
};
