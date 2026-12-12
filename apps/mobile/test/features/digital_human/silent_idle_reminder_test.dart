import 'package:common_learn_english/features/digital_human/domain/silent_idle_reminder.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('opening and speech never trigger a reminder, and silence reminds only once', () {
    fakeAsync((FakeAsync clock) {
      bool active = true;
      bool waiting = false;
      int reminders = 0;
      final SilentIdleReminder reminder = SilentIdleReminder(
        isActive: () => active, canRemind: () => waiting,
        onReminder: () => reminders++,
      );
      reminder.schedule();
      clock.elapse(const Duration(seconds: 60));
      expect(reminders, 0);
      waiting = true;
      reminder.schedule();
      clock.elapse(const Duration(seconds: 17));
      expect(reminders, 0);
      clock.elapse(const Duration(seconds: 1));
      expect(reminders, 1);
      reminder.schedule();
      clock.elapse(const Duration(minutes: 2));
      expect(reminders, 1);
      reminder.reset();
      reminder.schedule();
      active = false;
      clock.elapse(const Duration(minutes: 1));
      expect(reminders, 1);
      expect(clock.nonPeriodicTimerCount, 0);
    });
  });

  test('new round cancels the previous timer and leaving cancels pending hints', () {
    fakeAsync((FakeAsync clock) {
      int reminders = 0;
      final SilentIdleReminder reminder = SilentIdleReminder(
        isActive: () => true, canRemind: () => true,
        onReminder: () => reminders++,
      );
      reminder.schedule();
      clock.elapse(const Duration(seconds: 17));
      reminder.reset();
      reminder.schedule();
      clock.elapse(const Duration(seconds: 1));
      expect(reminders, 0);
      reminder.cancel();
      clock.elapse(const Duration(seconds: 30));
      expect(reminders, 0);
    });
  });
}
