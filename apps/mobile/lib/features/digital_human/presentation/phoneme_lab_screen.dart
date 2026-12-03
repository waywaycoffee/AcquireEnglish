import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../navigation/presentation/navigation_destination.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/pad/app_design_tokens.dart';
import '../../shared/presentation/pad/pad_scaffold.dart';
import '../../shared/presentation/pad/pad_top_bar.dart';
import '../data/digital_human_catalog.dart';
import 'widgets/phoneme_demo_card.dart';

/// 音素示范区：12 个音的预渲染真实唇形关键帧。
///
/// 为什么单独一页：网格表情只有 3 档开口度，做不出展唇、圆唇、舌尖抵齿。
/// 这一页把 16 个角色 × 12 个音的唇形帧按角色切换播放，主头像与陪练流程不受影响。
class PhonemeLabScreen extends ConsumerStatefulWidget {
  const PhonemeLabScreen({super.key});

  @override
  ConsumerState<PhonemeLabScreen> createState() => _PhonemeLabScreenState();
}

class _PhonemeLabScreenState extends ConsumerState<PhonemeLabScreen> {
  String? _overrideCharId;

  @override
  Widget build(BuildContext context) {
    final String settingsId = ref.watch(
      learningSettingsProvider.select(
        (LearningSettingsState s) => s.digitalHumanId,
      ),
    );
    final String charId = _overrideCharId ?? settingsId;
    final DigitalHumanPersona persona = digitalHumanCatalog.firstWhere(
      (DigitalHumanPersona p) => p.id == charId,
      orElse: () => digitalHumanCatalog.first,
    );

    final Color ink = AppDesignTokens.textPrimary;
    final Color muted = AppDesignTokens.textSecondary;

    return PadScaffold(
      currentDestination: AppNavDestination.oralCoach,
      showContinueLearning: false,
      backgroundColor: AppDesignTokens.softWhite,
      topBar: PadTopBar(
        title: '音素示范',
        description: '真实唇形关键帧 · 主头像不受影响',
        leading: padSidebarRevealLeading(ref),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          _PersonaStrip(
            selectedId: persona.id,
            onSelected: (String id) => setState(() => _overrideCharId = id),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(
                  'assets/img/digital_human/${persona.id}/phoneme/neutral.webp',
                  width: 64,
                  height: 64,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      persona.displayName,
                      style: TextStyle(
                        color: ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '12 个音的唇形帧，点卡片可重播。主头像与陪练流程不受影响。',
                      style: TextStyle(color: muted, fontSize: 13, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _SectionTitle(
            text: '第一批 · 展唇 / 圆唇 / 舌尖',
            hint: '三档开口度做不出来的形状',
            ink: ink,
            muted: muted,
          ),
          const SizedBox(height: 10),
          _PhonemeGrid(charId: persona.id, phonemes: kPilotPhonemesBatch1),
          const SizedBox(height: 22),
          _SectionTitle(
            text: '第二批 · 摩擦 / 破擦 / 大开口',
            hint: '/l/ 舌尖在口腔内，靠下方提示补舌位',
            ink: ink,
            muted: muted,
          ),
          const SizedBox(height: 10),
          _PhonemeGrid(charId: persona.id, phonemes: kPilotPhonemesBatch2),
        ],
      ),
    );
  }
}

class _PersonaStrip extends StatelessWidget {
  const _PersonaStrip({required this.selectedId, required this.onSelected});

  final String selectedId;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 62,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: digitalHumanCatalog.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int index) {
          final DigitalHumanPersona p = digitalHumanCatalog[index];
          final bool active = p.id == selectedId;
          return GestureDetector(
            onTap: () => onSelected(p.id),
            child: Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: active
                      ? AppDesignTokens.navAccent
                      : AppDesignTokens.borderGray,
                  width: active ? 2 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Image.asset(
                  'assets/img/digital_human/${p.id}/phoneme/neutral_closeup.webp',
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.person_rounded,
                    size: 22,
                    color: Color(0xFFB0AAA2),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.text,
    required this.hint,
    required this.ink,
    required this.muted,
  });

  final String text;
  final String hint;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          text,
          style: TextStyle(
            color: ink,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(hint, style: TextStyle(color: muted, fontSize: 12)),
      ],
    );
  }
}

class _PhonemeGrid extends StatelessWidget {
  const _PhonemeGrid({required this.charId, required this.phonemes});

  final String charId;
  final List<String> phonemes;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: phonemes.length,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 140,
        mainAxisSpacing: 14,
        crossAxisSpacing: 10,
        childAspectRatio: 0.62,
      ),
      itemBuilder: (BuildContext context, int index) {
        final String p = phonemes[index];
        return Column(
          children: <Widget>[
            PhonemeDemoCard(
              phoneme: p,
              char: charId,
              size: 96,
              borderRadius: 14,
            ),
            const SizedBox(height: 2),
            Text(
              phonemeKeyword(p),
              style: TextStyle(
                fontSize: 11,
                color: AppDesignTokens.textSecondary,
              ),
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                phonemeHint(p),
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.25,
                  color: AppDesignTokens.textSecondary,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
