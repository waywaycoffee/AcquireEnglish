import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Rail roots. A page on one of these paths is a first-level page.
const Set<String> kPrimaryPagePaths = <String>{
  '/home',
  '/library',
  '/oral',
  '/reading',
  '/vocab',
  '/grammar',
  '/private-tutor',
  '/serial-manga',
  '/tapbooks',
  '/textbooks',
  '/exam',
  '/battle',
  '/discover',
  '/growth',
  '/settings',
};

bool isAuthOrLegalPath(String path) {
  return path == '/login' ||
      path.startsWith('/login/') ||
      path == '/register' ||
      path == '/userAgreement' ||
      path == '/onboarding' ||
      path.startsWith('/onboarding/');
}

bool isPrimaryPagePath(String path) => kPrimaryPagePaths.contains(path);

/// Second-level pages should offer a way back to their first-level page.
bool isSecondaryPagePath(String path) {
  if (path.isEmpty || path == '/') return false;
  if (isAuthOrLegalPath(path) || isPrimaryPagePath(path)) return false;
  return true;
}

String? currentRoutePath(BuildContext context) {
  // A plain Navigator.push has no Page in the shell branch registry.
  // Looking it up via GoRouterState.of can walk back to the same nested
  // Navigator indefinitely. Let the AppBar pop the local route instead.
  if (ModalRoute.of(context)?.settings is! Page<Object?>) return null;
  try {
    return GoRouterState.of(context).uri.path;
  } catch (_) {
    return null;
  }
}

/// First-level route that owns [path]. Used when the stack cannot pop.
String primaryRouteFor(String path) {
  if (path.startsWith('/settings')) return '/settings';
  if (path.startsWith('/growth') || path.startsWith('/phrases')) {
    return '/growth';
  }
  if (path.startsWith('/discover')) return '/discover';
  if (path.startsWith('/battle') || path.startsWith('/season')) {
    return '/battle';
  }
  if (path.startsWith('/exam')) return '/exam';
  if (path.startsWith('/grammar')) return '/grammar';
  if (path.startsWith('/private-tutor') ||
      path.startsWith('/oral') ||
      path.startsWith('/phoneme') ||
      path.startsWith('/digital-human') ||
      path.startsWith('/peer-oral') ||
      path.startsWith('/ai-tutor')) {
    return path.startsWith('/ai-tutor') ? '/home' : '/oral';
  }
  if (path.startsWith('/textbooks') ||
      path.startsWith('/reading/textbooks') ||
      path.startsWith('/reading/nce')) {
    return '/textbooks';
  }
  if (path.startsWith('/tapbooks') || path.startsWith('/reading/tap')) {
    return '/tapbooks';
  }
  if (path.startsWith('/serial-manga') ||
      path.startsWith('/reading/serial')) {
    return '/serial-manga';
  }
  if (path.startsWith('/reading') || path.startsWith('/material-courses')) {
    return '/reading';
  }
  if (path.startsWith('/learn') ||
      path.startsWith('/vocab') ||
      path.startsWith('/words') ||
      path.startsWith('/review')) {
    return path.startsWith('/review') ? '/home' : '/vocab';
  }
  if (path.startsWith('/library') ||
      path.startsWith('/episodes') ||
      path.startsWith('/drama') ||
      path.startsWith('/importCourse') ||
      path.startsWith('/tv')) {
    return '/library';
  }
  if (path.startsWith('/home')) return '/home';
  return '/home';
}

/// Pop when a previous page exists; otherwise open the owning first-level page.
void popOrReturnPrimary(BuildContext context) {
  if (context.canPop()) {
    context.pop();
    return;
  }
  final String path = currentRoutePath(context) ?? '';
  final String target = primaryRouteFor(path);
  if (target == path) {
    context.go('/home');
    return;
  }
  context.go(target);
}
