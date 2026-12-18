import 'cambridge_catalog.dart';
import 'cambridge_mock.dart';

class CambridgeVideoLesson {
  const CambridgeVideoLesson(this.id, this.prefix, this.quiz);
  final String id;
  final String prefix;
  final MockPaper quiz;
  bool matches(String name) =>
      name.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').startsWith(prefix);
}

const Map<CambridgeLevelId, CambridgeVideoLesson>
videoLessons = <CambridgeLevelId, CambridgeVideoLesson>{
  CambridgeLevelId.ket: CambridgeVideoLesson(
    'complete.ket.01',
    'ket01. ice breaking',
    MockPaper('家庭关系', <MockItem>[
      MockItem(
        "Mia is my mother's sister. Mia is my …",
        <String>['cousin', 'aunt', 'niece'],
        1,
        '妈妈的姐妹是 aunt。先辨别辈分，再判断性别。',
      ),
      MockItem(
        'My uncle has a son, Ben. Ben is my …',
        <String>['cousin', 'grandfather', 'brother'],
        0,
        '叔舅的孩子和你同辈，是 cousin。',
      ),
      MockItem(
        'Eva is Tom’s daughter. Eva has a son, Leo. Who is Tom to Leo?',
        <String>['uncle', 'father', 'grandfather'],
        2,
        '画出 Tom → Eva → Leo。Tom 是 Leo 的外祖父。',
      ),
    ]),
  ),
  CambridgeLevelId.pet: CambridgeVideoLesson(
    'complete.pet.01',
    '001 pet1. starting off',
    MockPaper('辨别说话人的最终决定', <MockItem>[
      MockItem(
        '“I meant to walk, but it started pouring. Dad offered a lift and I accepted.” How did she travel?',
        <String>['On foot', 'By car', 'By bus'],
        1,
        'meant to 是原计划。accepted a lift 表示最后搭了车。',
      ),
      MockItem(
        '“Six is too early. How about half past? Actually, the film starts at seven, so let’s meet at quarter to.” When will they meet?',
        <String>['6:00', '6:30', '6:45'],
        2,
        'quarter to 指七点差一刻。抓住 actually 后的修正。',
      ),
      MockItem(
        '“I liked the red one best, but it was too big. The blue fitted perfectly, so that’s the one I took.” What did she buy?',
        <String>['The blue one', 'The red one', 'Both'],
        0,
        '区分偏好和购买行为。took 指向最后选中的蓝色款。',
      ),
    ]),
  ),
};
