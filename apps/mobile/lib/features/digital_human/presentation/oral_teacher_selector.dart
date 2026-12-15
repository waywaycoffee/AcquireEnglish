import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../data/digital_human_catalog.dart';

class OralTeacherSelector extends ConsumerWidget {
  const OralTeacherSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DigitalHumanPersona teacher = ref.watch(
      learningSettingsProvider.select(
        (LearningSettingsState settings) => settings.selectedDigitalHuman,
      ),
    );
    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '我的外教 · ${teacher.displayName}',
                style: TextStyle(
                  color: AppDesignTokens.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton(
              onPressed: () => openOralTeacherPicker(context, ref),
              child: const Text('选择数字人 ›'),
            ),
          ],
        ),
        _CompactPartnerRow(onAdd: () => openOralTeacherPicker(context, ref)),
      ],
    );
  }
}

Future<void> openOralTeacherPicker(BuildContext context, WidgetRef ref) async {
  final Color accent = AppDesignTokens.navAccent;
  final String selectedId = ref.read(learningSettingsProvider).digitalHumanId;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppDesignTokens.appWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppDesignTokens.borderGray,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '选择数字人形象',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '点头像即可切换学习伙伴',
                style: TextStyle(
                  fontSize: 13,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.45,
                ),
                child: GridView.builder(
                  shrinkWrap: true,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.78,
                  ),
                  itemCount: digitalHumanCatalog.length,
                  itemBuilder: (BuildContext context, int index) {
                    final DigitalHumanPersona persona =
                        digitalHumanCatalog[index];
                    final bool active = persona.id == selectedId;
                    return InkWell(
                      onTap: () {
                        ref
                            .read(learningSettingsProvider.notifier)
                            .setDigitalHumanId(persona.id);
                        Navigator.of(sheetContext).pop();
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Column(
                        children: <Widget>[
                          Expanded(
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: <Widget>[
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: active
                                            ? accent
                                            : AppDesignTokens.borderGray,
                                        width: active ? 2.5 : 1,
                                      ),
                                    ),
                                    child: ClipOval(
                                      child: Image.asset(
                                        persona.assetPath,
                                        fit: BoxFit.cover,
                                        width: double.infinity,
                                        height: double.infinity,
                                      ),
                                    ),
                                  ),
                                  if (active)
                                    Positioned(
                                      right: 0,
                                      bottom: 0,
                                      child: Container(
                                        width: 18,
                                        height: 18,
                                        decoration: BoxDecoration(
                                          color: accent,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: AppDesignTokens.appWhite,
                                            width: 1.5,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.check_rounded,
                                          size: 12,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            persona.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppDesignTokens.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Circular avatar strip — no tall cards / filter chips / CTA clutter.
class _CompactPartnerRow extends ConsumerWidget {
  const _CompactPartnerRow({required this.onAdd});

  final VoidCallback onAdd;

  static const double _size = 56;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String selectedId = ref.watch(
      learningSettingsProvider.select(
        (LearningSettingsState s) => s.digitalHumanId,
      ),
    );
    final Color accent = AppDesignTokens.navAccent;
    // Full finished catalog (not a 4-item preview). Scroll horizontally.
    final List<DigitalHumanPersona> shown = List<DigitalHumanPersona>.of(
      digitalHumanCatalog,
    );

    return SizedBox(
      height: _size + 22,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: shown.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (BuildContext context, int index) {
          if (index >= shown.length) {
            return _AddPartnerChip(size: _size, onTap: onAdd);
          }
          final DigitalHumanPersona persona = shown[index];
          final bool active = persona.id == selectedId;
          return _PartnerAvatarChip(
            persona: persona,
            selected: active,
            size: _size,
            accent: accent,
            onTap: () {
              ref
                  .read(learningSettingsProvider.notifier)
                  .setDigitalHumanId(persona.id);
            },
          );
        },
      ),
    );
  }
}

class _PartnerAvatarChip extends StatelessWidget {
  const _PartnerAvatarChip({
    required this.persona,
    required this.selected,
    required this.size,
    required this.accent,
    required this.onTap,
  });

  final DigitalHumanPersona persona;
  final bool selected;
  final double size;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: SizedBox(
        width: size,
        height: size + 18,
        child: Column(
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? accent : AppDesignTokens.borderGray,
                      width: selected ? 2.5 : 1,
                    ),
                  ),
                  child: ClipOval(
                    child: Image.asset(
                      persona.assetPath,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => ColoredBox(
                        color: AppDesignTokens.navAccentSoft,
                        child: Icon(Icons.person_rounded, color: accent),
                      ),
                    ),
                  ),
                ),
                if (selected)
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppDesignTokens.appWhite,
                          width: 1.5,
                        ),
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        size: 12,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  persona.displayName,
                  style: TextStyle(
                    fontSize: 12,
                    color: selected ? accent : AppDesignTokens.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddPartnerChip extends StatelessWidget {
  const _AddPartnerChip({required this.size, required this.onTap});

  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent = AppDesignTokens.navAccent;
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: SizedBox(
        width: size + 8,
        child: Column(
          children: <Widget>[
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: accent, width: 1.5),
              ),
              child: Icon(Icons.add_rounded, color: accent, size: 26),
            ),
            const SizedBox(height: 4),
            Text(
              '添加伙伴',
              style: TextStyle(
                color: accent,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
