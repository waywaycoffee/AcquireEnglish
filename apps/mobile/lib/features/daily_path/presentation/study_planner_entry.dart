import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../authentication/presentation/account_storage.dart';
import '../../authentication/presentation/auth_session.dart';
import '../../learn_loop/data/learn_loop_client.dart';
import '../../settings/presentation/settings_provider.dart';
import 'guided_study_screen.dart';

class StudyPlannerEntry extends ConsumerWidget {
  const StudyPlannerEntry({
    required this.track,
    required this.label,
    required this.menu,
    required this.goals,
    this.date,
    this.goal,
    super.key,
  });
  final String track;
  final String label;
  final List<String> goals;
  final String? date;
  final String? goal;
  final Future<StudyMenu> Function(SharedPreferences) menu;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String account = ref.watch(studyAccountProvider);
    return Material(
      color: const Color(0xffe4f4ee),
      borderRadius: BorderRadius.circular(18),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: const Icon(
          Icons.auto_awesome_rounded,
          color: Color(0xff08644e),
        ),
        title: const Text(
          'AI 备考规划师',
          style: TextStyle(
            color: Color(0xff134638),
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: const Text(
          '今日任务 · 弱项开小灶 · 动态调整',
          style: TextStyle(color: Color(0xff305e52)),
        ),
        trailing: const Icon(
          Icons.arrow_forward_rounded,
          color: Color(0xff08644e),
        ),
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => Consumer(
              builder:
                  (BuildContext context, WidgetRef sessionRef, Widget? child) {
                    if (sessionRef.watch(studyAccountProvider) != account) {
                      return Scaffold(
                        appBar: AppBar(),
                        body: const Center(child: Text('账号已切换，请重新进入计划。')),
                      );
                    }
                    return GuidedStudyScreen(
                      account: account,
                      track: track,
                      label: label,
                      goals: goals,
                      date: date,
                      goal: goal,
                      menu: menu,
                      ask: (String prompt) async {
                        final LearnLoopClient client = LearnLoopClient(
                          apiBaseUrl: sessionRef
                              .read(learningSettingsProvider)
                              .resolvedCloudApiBaseUrl,
                          authToken: sessionRef
                              .read(authSessionProvider)
                              .accessToken,
                        );
                        final Map<String, dynamic> response = await client
                            .askTutor(message: prompt, withTts: false);
                        return '${response["reply"] ?? ""}';
                      },
                    );
                  },
            ),
          ),
        ),
      ),
    );
  }
}
