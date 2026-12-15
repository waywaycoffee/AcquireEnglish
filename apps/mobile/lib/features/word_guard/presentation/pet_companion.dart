import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/presentation/pad/app_design_tokens.dart';
import '../domain/word_guard_collectibles.dart';
import 'fx/mochu_media.dart';
import 'fx/pet_stage_frame.dart';
import 'game/wg_pet_actor.dart';
import 'word_guard_collectibles_provider.dart';

/// 学习同伴使用的那一刻的语气。
enum PetCompanionMood {
  /// 等你回忆，不插话。
  waiting,

  /// 揭晓答案（看到释义）。
  reveal,

  /// 自评记得 / 答对。
  cheer,

  /// 自评忘记 / 答错。
  soft,
}

/// 是否让宠物以「同学」身份出现在学习界面。
class PetCompanionEnabled extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool value) => state = value;

  void toggle() => state = !state;
}

final NotifierProvider<PetCompanionEnabled, bool> petCompanionEnabledProvider =
    NotifierProvider<PetCompanionEnabled, bool>(PetCompanionEnabled.new);

/// 宠物同学：和伴学老师不同，它不给讲解、不出题、不评分，
/// 只是在卡片旁边待着，用一两句话陪着把这关过完。
class PetCompanionHint extends ConsumerWidget {
  const PetCompanionHint({
    required this.mood,
    this.word = '',
    this.compact = false,
    super.key,
  });

  final PetCompanionMood mood;
  final String word;
  final bool compact;

  static const Map<PetCompanionMood, List<String>> _lines =
      <PetCompanionMood, List<String>>{
        PetCompanionMood.waiting: <String>[
          '我举着放大镜，你先想。',
          '这词我有印象，你翻翻看。',
          '不着急，找不到也没事。',
        ],
        PetCompanionMood.reveal: <String>[
          '找到了，原来长这样。',
          '记在书页上，回头我翻。',
          '这个词我们收好了。',
        ],
        PetCompanionMood.cheer: <String>['这一页翻得漂亮。', '又捡到一个，继续。', '比刚才快了不少。'],
        PetCompanionMood.soft: <String>[
          '没事，这个词我也容易混。',
          '忘一次才记得住，正常。',
          '先过，它明天还会回来。',
        ],
      };

  String _line(WordGuardPetId id) {
    final List<String> pool = _lines[mood] ?? const <String>['一起学。'];
    final int seed = (word.isEmpty ? id.name : word).codeUnits.fold(
      7,
      (int acc, int c) => (acc * 31 + c) & 0x7fffffff,
    );
    return pool[seed % pool.length];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool enabled = ref.watch(petCompanionEnabledProvider);
    if (!enabled) return const SizedBox.shrink();
    final WordGuardCollectiblesState state = ref.watch(
      wordGuardCollectiblesProvider,
    );
    final WordGuardPetDef pet = petDef(state.equippedPet);
    final double size = compact ? 34 : 42;

    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 6 : 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          PetStageFrame(
            tier: state.tierOf(pet.id),
            showHalo: false,
            child: ForestPortrait(
              id: switch (mood) {
                PetCompanionMood.soft => '${pet.id.name}_sleep',
                PetCompanionMood.cheer => '${pet.id.name}_love',
                _ => pet.id.name,
              },
              size: size,
              fallback: WgPetActor(
                petId: pet.id,
                size: size,
                animateIdle: false,
                action: switch (mood) {
                  PetCompanionMood.cheer => WgPetAction.win,
                  PetCompanionMood.soft => WgPetAction.rest,
                  PetCompanionMood.reveal => WgPetAction.play,
                  PetCompanionMood.waiting => WgPetAction.idle,
                },
                actionSeq: mood.index,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: AppDesignTokens.softGray,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(4),
                  topRight: Radius.circular(12),
                  bottomLeft: Radius.circular(12),
                  bottomRight: Radius.circular(12),
                ),
              ),
              child: Text(
                '${pet.name}：${_line(pet.id)}',
                style: TextStyle(
                  fontSize: compact ? 11 : 12,
                  height: 1.4,
                  color: AppDesignTokens.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
