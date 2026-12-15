import '../../home/presentation/learning_dashboard_provider.dart';
import 'game/wg_pet_actor.dart';

enum ForestMoment {
  greet('招手迎接', WgPetAction.wave, '从画面左侧小跑两步，停住，右爪挥两下，耳朵跟着弹起。'),
  read('陪你阅读', WgPetAction.read, '坐下打开一本无字的小书，眼睛从左到右扫过一行，抬头轻点。'),
  listen('侧耳听音', WgPetAction.listen, '一侧耳朵竖起，头偏向声源，爪子轻拍两次节奏。'),
  speak('跟读鼓励', WgPetAction.speak, '吸一口气，示范短音节，向前伸爪邀请同伴开口。'),
  collect('接住词卡', WgPetAction.collect, '一张小卡片落下，双爪接住贴向胸口，尾巴愉快摆动。'),
  retry('再试一次', WgPetAction.cheer, '降低重心，眼神温和，爪子轻拍地面两次，点头鼓励。'),
  highFive('默契击掌', WgPetAction.highFive, '蹲下蓄力，右爪伸向镜头击掌，接触点闪两枚星光，轻轻落地。'),
  streak('连对庆祝', WgPetAction.evolve, '快速蹲下跳起，空中张开双臂，彩色小星绕身半圈，落地回弹。'),
  attack('攻击', WgPetAction.attack, '蓄力后向前发动专属攻击，回到原位。'),
  hurt('受伤', WgPetAction.hurt, '受击后仰，再站稳。'),
  sleep('睡觉', WgPetAction.rest, '蜷起身子，闭眼呼吸。'),
  eat('进食', WgPetAction.eat, '捧起喜欢的点心，鼓起脸颊咀嚼。'),
  love('撒娇', WgPetAction.love, '歪头眨眼，开心地求抱抱。'),
  clear('冒险归来', WgPetAction.win, '抱回一枚小叶子徽章，高高举起，笑着转向观众。');

  const ForestMoment(this.title, this.action, this.prompt);
  final String title, prompt;
  final WgPetAction action;
}

List<String> forestTasks(LearningDailyRecord r) => [
  if (r.readArticleKeys.isNotEmpty || r.readingStudyMilliseconds >= 120000)
    '阅读',
  if (r.watchedVideoKeys.isNotEmpty || r.videoStudyMilliseconds >= 120000) '视听',
  if (r.shadowingCount >= 3) '跟读',
  if (r.vocabStudyMilliseconds >= 120000) '复习',
  if (r.savedWordCount + r.savedPhraseCount + r.savedSentenceCount >= 3) '收藏',
];

(ForestMoment, String)? forestReaction(
  LearningDailyRecord a,
  LearningDailyRecord b,
) {
  if (a.dayKey != b.dayKey) return null;
  if (!a.checkedIn && b.checkedIn) return (ForestMoment.streak, '今天也来啦！给你一颗星。');
  if (b.readArticleKeys.length > a.readArticleKeys.length)
    return (ForestMoment.read, '读完一篇啦！试着用一句话讲讲？');
  if (b.watchedVideoKeys.length > a.watchedVideoKeys.length)
    return (ForestMoment.listen, '看完啦！还记得哪句台词？');
  if (a.shadowingCount < 3 && b.shadowingCount >= 3)
    return (ForestMoment.speak, '今天已经跟读 3 次，击个掌！');
  if (b.savedWordCount > a.savedWordCount &&
      (b.savedWordCount == 1 || b.savedWordCount % 5 == 0))
    return (ForestMoment.collect, '今天已经收藏 ${b.savedWordCount} 个词啦。');
  if (b.savedSentenceCount > a.savedSentenceCount && b.savedSentenceCount == 1)
    return (ForestMoment.collect, '收好第一句了，晚点一起复习。');
  return null;
}
