import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../authentication/presentation/auth_session.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../digital_human/data/guided_lesson_client.dart';
import '../../digital_human/domain/coach_explain_style.dart';
import '../../digital_human/presentation/coach_explain_style_provider.dart';
import '../../digital_human/presentation/guided_lesson_layer.dart';
import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../domain/tutor_focus_material.dart';

/// Shared-focus material picker (Pencil confirm-ai-tutor-material-picker).
class AiTutorMaterialPickerScreen extends ConsumerStatefulWidget {
  const AiTutorMaterialPickerScreen({
    this.materialId = '',
    this.materialType = '',
    super.key,
  });

  final String materialId;
  final String materialType;

  @override
  ConsumerState<AiTutorMaterialPickerScreen> createState() =>
      _AiTutorMaterialPickerScreenState();
}

class _AiTutorMaterialPickerScreenState
    extends ConsumerState<AiTutorMaterialPickerScreen> {
  final TextEditingController _search = TextEditingController();
  String _filter = 'all'; // all | chunk | word | reading | episode | tapbook
  late TutorFocusMaterial _selected;
  List<TutorFocusMaterial> _items = TutorFocusMaterial.catalog;
  bool _loading = true;

  GuidedLessonClient _guided() => GuidedLessonClient(
        apiBaseUrl: ref.read(learningSettingsProvider).resolvedCloudApiBaseUrl,
        authToken: ref.read(authSessionProvider).accessToken,
      );

  @override
  void initState() {
    super.initState();
    _selected = TutorFocusMaterial.resolve(
      materialId: widget.materialId,
      materialType: widget.materialType,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_load());
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final List<Map<String, dynamic>> scripts = await _guided().listScripts();
      if (scripts.isNotEmpty) {
        final List<TutorFocusMaterial> next = <TutorFocusMaterial>[];
        for (final Map<String, dynamic> row in scripts) {
          final String mid = '${row['material_id'] ?? ''}'.trim();
          final String mtype = '${row['material_type'] ?? ''}'.trim();
          final String title = '${row['title'] ?? ''}'.trim();
          if (mid.isEmpty || mtype.isEmpty) continue;
          next.add(
            TutorFocusMaterial(
              materialType: mtype,
              materialId: mid,
              label: title.isEmpty ? '$mtype · $mid' : title,
              subtitle: '${row['subtitle'] ?? ''}'.trim(),
            ),
          );
        }
        if (next.isNotEmpty) _items = next;
      }
    } catch (_) {
      // Keep catalog fallback.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<TutorFocusMaterial> get _visible {
    final String q = _search.text.trim().toLowerCase();
    return _items.where((TutorFocusMaterial m) {
      if (_filter != 'all') {
        final String t = m.materialType;
        if (_filter == 'chunk' && t != 'chunk' && t != 'phrase') return false;
        if (_filter == 'word' && t != 'word') return false;
        if (_filter == 'reading' && t != 'reading') return false;
        if (_filter == 'episode' &&
            t != 'episode' &&
            t != 'video' &&
            t != 'film' &&
            t != 'movie') {
          return false;
        }
        if (_filter == 'tapbook' &&
            t != 'tapbook' &&
            t != 'picture_book' &&
            t != 'picturebook') {
          return false;
        }
      }
      if (q.isEmpty) return true;
      return m.label.toLowerCase().contains(q) ||
          m.materialId.toLowerCase().contains(q) ||
          m.materialType.toLowerCase().contains(q);
    }).toList(growable: false);
  }

  void _startTutoring() {
    final Uri uri = Uri(
      path: '/ai-tutor/session',
      queryParameters: <String, String>{
        'material': _selected.materialId,
        'type': _selected.materialType,
        'mode': 'guided',
      },
    );
    context.pushReplacement(uri.toString());
  }

  @override
  Widget build(BuildContext context) {
    final DigitalHumanPersona persona =
        ref.watch(learningSettingsProvider).selectedDigitalHuman;
    final CoachExplainStyle style = ref.watch(coachExplainStyleProvider);
    final String personaName =
        tutorPersonaDisplayName(persona.id, persona.displayName);
    final String styleLabel =
        style.speaksChinese ? '中文老师' : '纯外教';
    final List<TutorFocusMaterial> visible = _visible;

    return PadScaffold(
      currentDestination: AppNavDestination.aiTutor,
      showContinueLearning: false,
      backgroundColor: AppDesignTokens.softWhite,
      body: ColoredBox(
        color: AppDesignTokens.softWhite,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
                child: Row(
                  children: <Widget>[
                    IconButton(
                      onPressed: () {
                        if (context.canPop()) {
                          context.pop(_selected);
                        } else {
                          context.go('/ai-tutor');
                        }
                      },
                      icon: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 18,
                        color: AppDesignTokens.textPrimary,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '锚定素材',
                            style: TextStyle(
                              color: AppDesignTokens.textPrimary,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '精讲跟读与文字答疑共用焦点；换素材两边一起换',
                            style: TextStyle(
                              color: AppDesignTokens.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppDesignTokens.appWhite,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppDesignTokens.borderGray),
                  ),
                  child: Row(
                    children: <Widget>[
                      ClipOval(
                        child: Image.asset(
                          persona.assetPath,
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                          errorBuilder: (BuildContext context, Object error,
                              StackTrace? st) {
                            return CircleAvatar(
                              radius: 22,
                              backgroundColor: AppDesignTokens.navAccentSoft,
                              child: Icon(
                                Icons.person,
                                color: AppDesignTokens.navAccent,
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Text(
                                  personaName,
                                  style: TextStyle(
                                    color: AppDesignTokens.textPrimary,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppDesignTokens.navAccent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    styleLabel,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '当前辅导形象',
                              style: TextStyle(
                                color: AppDesignTokens.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(color: AppDesignTokens.textPrimary),
                  decoration: InputDecoration(
                    hintText: '搜索脚本或素材 ID',
                    hintStyle: TextStyle(color: AppDesignTokens.textSecondary),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: AppDesignTokens.textSecondary,
                    ),
                    filled: true,
                    fillColor: AppDesignTokens.appWhite,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: AppDesignTokens.borderGray),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: AppDesignTokens.borderGray),
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(
                  spacing: 8,
                  children: <Widget>[
                    for (final MapEntry<String, String> e
                        in const <MapEntry<String, String>>[
                      MapEntry<String, String>('all', '全部'),
                      MapEntry<String, String>('chunk', '语块'),
                      MapEntry<String, String>('word', '单词'),
                      MapEntry<String, String>('reading', '阅读'),
                      MapEntry<String, String>('episode', '视频'),
                      MapEntry<String, String>('tapbook', '绘本'),
                    ])
                      _FilterChip(
                        label: e.value,
                        selected: _filter == e.key,
                        onTap: () => setState(() => _filter = e.key),
                      ),
                  ],
                ),
              ),
              if (_loading)
                LinearProgressIndicator(
                  minHeight: 2,
                  color: AppDesignTokens.navAccent,
                  backgroundColor: AppDesignTokens.softGray,
                ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  itemCount: visible.length,
                  separatorBuilder: (BuildContext context, int index) =>
                      const SizedBox(height: 10),
                  itemBuilder: (BuildContext context, int index) {
                    final TutorFocusMaterial item = visible[index];
                    final bool selected =
                        item.materialId == _selected.materialId &&
                            item.materialType == _selected.materialType;
                    return _MaterialCard(
                      item: item,
                      selected: selected,
                      personaAsset: persona.assetPath,
                      onTap: () => setState(() => _selected = item),
                      onGuidedPreview: () => unawaited(
                        showGuidedLessonLayer(
                          context,
                          materialType: item.materialType,
                          materialId: item.materialId,
                          words: item.materialType == 'word'
                              ? <String>[item.materialId]
                              : const <String>[],
                          extraContext:
                              '素材预览精讲：${item.focusLine}\n${item.subtitle}',
                        ),
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      FilledButton(
                        onPressed: _startTutoring,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppDesignTokens.navAccent,
                          foregroundColor: AppDesignTokens.onAccent,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Column(
                          children: <Widget>[
                            Text(
                              '用此素材开始辅导',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              '同一焦点：可先精讲跟读，再文字深挖',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => unawaited(
                            showGuidedLessonLayer(
                              context,
                              materialType: _selected.materialType,
                              materialId: _selected.materialId,
                              words: _selected.materialType == 'word'
                                  ? <String>[_selected.materialId]
                                  : const <String>[],
                              extraContext:
                                  '素材预览精讲：${_selected.focusLine}\n'
                                  '${_selected.subtitle}',
                            ),
                          ),
                          child: Text(
                            '预览脚本 >',
                            style: TextStyle(
                              color: AppDesignTokens.navAccent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppDesignTokens.navAccent : AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? AppDesignTokens.navAccent
                  : AppDesignTokens.borderGray,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected
                  ? AppDesignTokens.onAccent
                  : AppDesignTokens.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _MaterialCard extends StatelessWidget {
  const _MaterialCard({
    required this.item,
    required this.selected,
    required this.personaAsset,
    required this.onTap,
    required this.onGuidedPreview,
  });

  final TutorFocusMaterial item;
  final bool selected;
  final String personaAsset;
  final VoidCallback onTap;
  final VoidCallback onGuidedPreview;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? AppDesignTokens.navAccent
                  : AppDesignTokens.borderGray,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppDesignTokens.navAccent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      item.typeLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (!selected)
                    TextButton(
                      onPressed: onGuidedPreview,
                      style: TextButton.styleFrom(
                        foregroundColor: AppDesignTokens.navAccent,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        '精讲',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                item.materialId,
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (item.subtitle.isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  item.subtitle,
                  style: TextStyle(
                    color: AppDesignTokens.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (selected) ...<Widget>[
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: AppDesignTokens.navAccent,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '当前焦点',
                      style: TextStyle(
                        color: AppDesignTokens.navAccent,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    const Spacer(),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.asset(
                        personaAsset,
                        width: 36,
                        height: 36,
                        fit: BoxFit.cover,
                        errorBuilder: (BuildContext context, Object error,
                            StackTrace? st) {
                          return Container(
                            width: 36,
                            height: 36,
                            color: AppDesignTokens.navAccentSoft,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
