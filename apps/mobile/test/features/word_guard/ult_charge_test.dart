import 'package:common_learn_english/features/word_guard/domain/wg_ult_charge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('答对 5 次才充满，充满不会自动释放', () {
    final WgUltCharge ult = WgUltCharge();
    expect(ult.needed, 5);
    expect(ult.slowSeconds, 3);
    expect(ult.ready(0), isFalse);

    for (int i = 0; i < 4; i++) {
      expect(ult.noteCorrect(), isFalse, reason: '第 ${i + 1} 次还没满');
    }
    expect(ult.charge, 4);
    expect(ult.tryRelease(now: 1, atk: 10), isNull);
    expect(ult.charge, 4);
    expect(ult.cooldownUntil, 0);

    expect(ult.noteCorrect(), isTrue);
    expect(ult.full, isTrue);
    expect(ult.charge, 5);
    expect(ult.ready(1), isTrue);
    // 多出来的答对停在上限，仍然要等手动释放。
    expect(ult.noteCorrect(), isFalse);
    expect(ult.noteCorrect(3), isFalse);
    expect(ult.charge, 5);
    expect(ult.cooldownUntil, 0);
  });

  test('一次记入多题、0 和负数都不改能量', () {
    final WgUltCharge ult = WgUltCharge();
    expect(ult.noteCorrect(0), isFalse);
    expect(ult.noteCorrect(-2), isFalse);
    expect(ult.charge, 0);

    expect(ult.noteCorrect(2), isFalse);
    expect(ult.charge, 2);
    expect(ult.noteCorrect(9), isTrue);
    expect(ult.charge, 5);
  });

  test('手动释放：减速 3 秒、范围伤害、清零并进入冷却', () {
    final WgUltCharge ult = WgUltCharge()..noteCorrect(5);

    final WgUltCast? cast = ult.tryRelease(now: 2, atk: 10);
    expect(cast, isNotNull);
    expect(cast!.slowSeconds, 3);
    expect(cast.damage, 24);
    expect(ult.charge, 0);
    expect(ult.full, isFalse);
    expect(ult.ready(2), isFalse);
    expect(ult.cooldownUntil, 5);
    expect(ult.tryRelease(now: 2, atk: 10), isNull);
    expect(ult.charge, 0);
  });

  test('冷却期间重新计数，冷却结束且再次充满才能放', () {
    final WgUltCharge ult = WgUltCharge()..noteCorrect(5);
    expect(ult.tryRelease(now: 2, atk: 44), isNotNull);

    for (int i = 0; i < 5; i++) {
      ult.noteCorrect();
    }
    expect(ult.full, isTrue);
    expect(ult.ready(4.9), isFalse);
    expect(ult.tryRelease(now: 4.9, atk: 44), isNull);
    expect(ult.charge, 5);

    expect(ult.ready(5), isTrue);
    final WgUltCast? again = ult.tryRelease(now: 5, atk: 44, atkMul: 1.25);
    expect(again, isNotNull);
    expect(again!.damage, WgUltCharge.damageFor(atk: 44, atkMul: 1.25));
    expect(ult.charge, 0);
    expect(ult.cooldownUntil, 8);
  });

  test('伤害按攻击结算，并有下限', () {
    expect(WgUltCharge.damageFor(atk: 10), 24);
    expect(WgUltCharge.damageFor(atk: 10, atkMul: 1.25), 30);
    expect(WgUltCharge.damageFor(atk: 1), WgUltCharge.minDamage);
    expect(WgUltCharge.damageFor(atk: 0), WgUltCharge.minDamage);
    expect(WgUltCharge.damageFor(atk: -4), WgUltCharge.minDamage);
    expect(WgUltCharge.damageFor(atk: 10, atkMul: double.nan), 24);
    expect(WgUltCharge.damageFor(atk: 10, atkMul: -1), WgUltCharge.minDamage);
  });

  test('按钮环只表示充能，冷却只挡住释放', () {
    final WgUltCharge ult = WgUltCharge()..noteCorrect(2);
    expect(ult.ringProgress, closeTo(0.4, 1e-9));

    ult.noteCorrect(3);
    expect(ult.ringProgress, 1);
    ult.tryRelease(now: 0, atk: 10);

    expect(ult.charge, 0);
    expect(ult.ringProgress, 0);
    expect(ult.coolingDown(1.5), isTrue);
    ult.noteCorrect(2);
    expect(ult.ringProgress, closeTo(0.4, 1e-9));
    expect(ult.ready(1.5), isFalse);
    expect(ult.coolingDown(3), isFalse);
    expect(ult.ringProgress, closeTo(0.4, 1e-9));
    expect(ult.ready(3), isFalse);
  });
}
