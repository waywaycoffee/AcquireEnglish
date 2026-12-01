import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/presentation/pad/app_design_tokens.dart';
import '../../../words/data/word_root_catalog.dart';
import '../../../words/domain/word_morphology.dart';
import '../../../words/domain/word_root_models.dart';
import '../../../words/presentation/widgets/atlas/atlas_illustration_card.dart';
import '../../../words/presentation/word_root_provider.dart';

/// 扩 · 词根词缀 (design `05_expand_morphology`). Never invents cognates:
/// empty data shows「暂无更多同源词」.
class NewWordExpandStep extends ConsumerWidget {
  const NewWordExpandStep({
    required this.word,
    required this.imageUrl,
    required this.onDone,
    required this.onSpeak,
    super.key,
  });

  final String word;
  final String imageUrl;
  final VoidCallback onDone;
  final ValueChanged<String> onSpeak;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<WordRootCatalog> catalogAsync =
        ref.watch(wordRootCatalogProvider);
    final WordRootDetail? detail = catalogAsync.maybeWhen(
      data: (WordRootCatalog c) => c.resolveWord(word, allowGuess: true),
      orElse: () => null,
    );
    final MorphologyInsight morphology = analyzeWordMorphology(word);
    final List<WordRootParsePart> parse =
        detail?.parse ?? const <WordRootParsePart>[];
    WordRootParsePart? rootPart;
    WordRootParsePart? suffixPart;
    for (final WordRootParsePart p in parse) {
      final bool isSuffix = p.type == 'suffix' || p.typeCn.contains('后缀');
      final bool isPrefix = p.type == 'prefix' || p.typeCn.contains('前缀');
      if (isSuffix) {
        suffixPart ??= p;
      } else if (!isPrefix) {
        rootPart ??= p;
      }
    }
    rootPart ??= parse.isEmpty ? null : parse.first;
    final List<AffixHit> roots = morphology.affixes
        .where((AffixHit a) => a.kind == 'root')
        .toList(growable: false);
    AffixHit? morphSuffix;
    for (final AffixHit a in morphology.affixes) {
      if (a.kind == 'suffix') {
        morphSuffix = a;
        break;
      }
    }

    final String rootLabel = rootPart != null
        ? (rootPart.matchedForm.isNotEmpty
            ? rootPart.matchedForm
            : rootPart.rootText)
        : roots.map((AffixHit a) => a.part).join(' / ');
    final String rootMeaning = rootPart?.displayMeaning ??
        roots.map((AffixHit a) => a.meaningCn).join('；');
    final String suffixLabel = suffixPart != null
        ? '${suffixPart.matchedForm.isNotEmpty ? suffixPart.matchedForm : suffixPart.rootText} · ${suffixPart.displayMeaning}'
        : (morphSuffix != null
            ? '-${morphSuffix.part} · ${morphSuffix.meaningCn}'
            : '');

    final List<(String, String)> related = <(String, String)>[
      for (final WordRootWord w in detail?.sameRootWords ?? const <WordRootWord>[])
        if (w.word.toLowerCase() != word.toLowerCase()) (w.word, w.gloss.trim()),
    ];
    if (related.isEmpty) {
      final AffixHit? seed =
          roots.isNotEmpty ? roots.first : morphSuffix;
      for (final String ex in seed?.examples ?? const <String>[]) {
        if (ex.toLowerCase() == word.toLowerCase()) continue;
        related.add((ex, ''));
        if (related.length >= 6) break;
      }
    }
    final List<(String, String)> shown = related.take(5).toList();

    final String mnemonic = detail?.parseFormula.isNotEmpty == true
        ? detail!.parseFormula
        : morphology.etymologyHintCn.trim();
    final bool hasRootData = rootLabel.isNotEmpty ||
        suffixLabel.isNotEmpty ||
        shown.isNotEmpty ||
        mnemonic.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AtlasIllustrationCard(
            word: word,
            imageUrl: imageUrl,
            gloss: '',
            showWord: false,
            showScenarioChrome: true,
            height: 120,
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: '词根树',
          child: Column(
            children: <Widget>[
              if (rootLabel.isNotEmpty) ...<Widget>[
                Text(
                  rootLabel,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
                if (rootMeaning.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      rootMeaning,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: AppDesignTokens.textSecondary,
                      ),
                    ),
                  ),
              ] else
                Text(
                  word,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
              if (suffixLabel.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                Divider(color: AppDesignTokens.borderGray.withValues(alpha: 0.5)),
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppDesignTokens.successSoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '后缀',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppDesignTokens.brandGreen,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        suffixLabel,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppDesignTokens.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '同源词族',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: AppDesignTokens.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.4,
          children: <Widget>[
            for (final (String, String) item in shown)
              _CognateTile(
                word: item.$1,
                gloss: item.$2,
                onTap: () => onSpeak(item.$1),
              ),
            if (shown.length < 4) const _EmptyCognateTile(),
          ],
        ),
        if (mnemonic.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppDesignTokens.successSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppDesignTokens.brandGreen.withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '联想串记',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppDesignTokens.brandGreen,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  mnemonic,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: AppDesignTokens.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: onDone,
          style: FilledButton.styleFrom(
            backgroundColor: AppDesignTokens.brandGreen,
            foregroundColor: AppDesignTokens.onAccent,
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: const Text(
            '完成 · 本词学完',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
          ),
        ),
        if (!hasRootData)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '无词根数据的单词：此步显示空态并可直接跳过',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                color: AppDesignTokens.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: AppDesignTokens.appWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.brandGreen,
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _CognateTile extends StatelessWidget {
  const _CognateTile({
    required this.word,
    required this.gloss,
    required this.onTap,
  });

  final String word;
  final String gloss;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppDesignTokens.appWhite,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppDesignTokens.borderGray),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                word,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: AppDesignTokens.textPrimary,
                ),
              ),
              if (gloss.isNotEmpty)
                Text(
                  gloss,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppDesignTokens.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyCognateTile extends StatelessWidget {
  const _EmptyCognateTile();

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: AppDesignTokens.softWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppDesignTokens.borderGray),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            '暂无更多同源词',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: AppDesignTokens.textSecondary,
            ),
          ),
          Text(
            '词典未收录，不编造',
            style: TextStyle(
              fontSize: 10,
              color: AppDesignTokens.textSecondary.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }
}
