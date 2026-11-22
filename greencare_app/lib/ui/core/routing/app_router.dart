import 'package:go_router/go_router.dart';

import '../../features/alerts/views/alerts_view.dart';
import '../../features/assistant/views/assistant_view.dart';
import '../../features/auth/view_models/session_view_model.dart';
import '../../features/auth/views/login_view.dart';
import '../../features/control/views/control_view.dart';
import '../../features/dashboard/views/dashboard_view.dart';
import '../../features/diagnostic/views/diagnostic_view.dart';
import '../../features/shell/views/app_shell.dart';

/// Declarative GoRouter configuration (flutter-setup-declarative-routing).
GoRouter createAppRouter(SessionViewModel session) {
  return GoRouter(
    initialLocation: '/login',
    refreshListenable: session,
    redirect: (context, state) {
      final loggedIn = session.isSignedIn;
      final loggingIn = state.matchedLocation == '/login';
      if (!loggedIn && !loggingIn) return '/login';
      if (loggedIn && loggingIn) return '/home';
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginView(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const DashboardView(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/control',
                builder: (context, state) => const ControlView(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/assistant',
                builder: (context, state) => const AssistantView(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/diagnose',
                builder: (context, state) => const DiagnosticView(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/alerts',
                builder: (context, state) => const AlertsView(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}
