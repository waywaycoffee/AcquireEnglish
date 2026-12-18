import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';

import '../../../router/rail_branch_stack.dart';
import '../../authentication/presentation/account_storage.dart';
import '../../digital_human/data/digital_human_catalog.dart';
import '../../onboarding/presentation/feature_tour_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../shared/presentation/global_back_bubble.dart';
import '../domain/private_tutor_daily_theme.dart';
import 'fsrs_tutor_lesson.dart';
import 'tutor_duration.dart';

/// Only mounted on 今日待办. The rail keeps covered branches mounted, so both
/// the branch navigator and the root navigator must be visible and idle.
class FsrsTutorInvitation extends ConsumerStatefulWidget {
  const FsrsTutorInvitation({
    super.key,
    this.now = DateTime.now,
    this.openLesson = openFsrsTutorLesson,
  });

  final DateTime Function() now;
  final Future<void> Function(BuildContext context) openLesson;

  @override
  ConsumerState<FsrsTutorInvitation> createState() => _InvitationState();
}

class _InvitationState extends ConsumerState<FsrsTutorInvitation>
    with WidgetsBindingObserver {
  Timer? _settle;
  Timer? _midnight;
  bool _showing = false;
  String _lastShown = '';
  DialogRoute<bool>? _invitation;
  String? _invitedAccount;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    appRouteStackProbe.ticks.addListener(_schedule);
    _watchDay();
  }

  void _watchDay() {
    _midnight?.cancel();
    final DateTime now = widget.now().toLocal();
    _midnight = Timer(
      DateTime(now.year, now.month, now.day + 1).difference(now),
      _refreshTime,
    );
  }

  void _refreshTime() {
    if (!mounted) return;
    _watchDay();
    // Time can reset the daily quota or make reviews due without a disk write.
    ref.invalidate(fsrsTutorItemsProvider);
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _settle?.cancel();
    if (state == AppLifecycleState.resumed) _refreshTime();
  }

  @override
  void dispose() {
    appRouteStackProbe.ticks.removeListener(_schedule);
    WidgetsBinding.instance.removeObserver(this);
    _settle?.cancel();
    _midnight?.cancel();
    _dismissInvitation();
    super.dispose();
  }

  // A root dialog can outlive the study tab or its learner. Close this
  // particular route without popping an unrelated page above it.
  void _dismissInvitation() {
    final DialogRoute<bool>? route = _invitation;
    if (route == null) return;
    _invitation = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final NavigatorState? navigator = route.navigator;
      if (navigator != null && navigator.mounted && route.isActive) {
        navigator.removeRoute(route);
      }
    });
  }

  bool get _visible =>
      RailBranchActive.of(context) &&
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.isCurrentOf(context) ?? false) &&
      MediaQuery.viewInsetsOf(context).bottom == 0 &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _schedule() {
    if (_showing || (_settle?.isActive ?? false)) return;
    _settle = Timer(const Duration(milliseconds: 650), _invite);
  }

  bool get _canAsk =>
      _visible &&
      !Navigator.of(context, rootNavigator: true).canPop() &&
      !ref.read(featureTourProvider).active;

  Future<void> _invite() async {
    if (!mounted || _showing || !_canAsk || !Hive.isBoxOpen('prefs')) return;
    final String account = ref.read(studyAccountProvider);
    if (account.isEmpty) return;
    final String key = studyStorageKey('fsrsTutorInvite', account);
    final String day = PrivateTutorDailyTheme.dayKey(widget.now().toLocal());
    final Box<String> prefs = Hive.box<String>('prefs');
    if (_lastShown == '$key/$day' ||
        prefs.get(key) == day ||
        ref.read(fsrsTutorCountProvider) < minFsrsTutorItems) {
      return;
    }

    final DigitalHumanPersona persona = ref
        .read(learningSettingsProvider)
        .selectedDigitalHuman;
    _showing = true;
    try {
      _invitedAccount = account;
      final DialogRoute<bool> route = DialogRoute<bool>(
        context: context,
        builder: (BuildContext dialog) => AlertDialog(
          scrollable: true,
          icon: Center(
            child: ClipOval(
              child: Image.asset(
                persona.assetPath,
                width: 72,
                height: 72,
                fit: BoxFit.cover,
                cacheWidth: 216,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.school_rounded, size: 48),
              ),
            ),
          ),
          title: Text('${persona.displayName} 陪你复习'),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('每日精品私教课 · 想跟我一起复习最近的知识点吗？'),
              SizedBox(height: 14),
              TutorDurationPicker(),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('今天不用'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(dialog, true),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('一起复习'),
            ),
          ],
        ),
      );
      _invitation = route;
      final Future<bool?> choice = Navigator.of(
        context,
        rootNavigator: true,
      ).push(route);
      // Mark only after the route is pushed. Back, swipe or dismissal count
      // as declining for today. No lesson is created before explicit consent.
      _lastShown = '$key/$day';
      unawaited(prefs.put(key, day).catchError((Object _) {}));
      if (await choice != true || !mounted || _invitation != route) return;
      _invitation = null;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted ||
          !_canAsk ||
          account != ref.read(studyAccountProvider) ||
          ref.read(fsrsTutorCountProvider) < minFsrsTutorItems) {
        return;
      }
      await widget.openLesson(context);
    } finally {
      _invitation = null;
      _invitedAccount = null;
      _showing = false;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final String account = ref.watch(studyAccountProvider);
    if (account != _invitedAccount) _dismissInvitation();
    final bool touring = ref.watch(
      featureTourProvider.select((FeatureTourState s) => s.active),
    );
    if (account.isNotEmpty &&
        !touring &&
        _visible &&
        ref.watch(
          fsrsTutorCountProvider.select((int n) => n >= minFsrsTutorItems),
        )) {
      _schedule();
    } else {
      _settle?.cancel();
    }
    return const SizedBox.shrink();
  }
}
