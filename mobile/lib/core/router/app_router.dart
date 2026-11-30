import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/auth/application/session_controller.dart';
import '../../features/auth/application/session_state.dart';
import '../../features/auth/domain/auth_user.dart';
import '../../features/auth/presentation/admin_notice_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/role_shells.dart';
import '../../features/auth/presentation/session_bootstrap_screen.dart';
import '../../features/auth/presentation/signup_screen.dart';
import '../../features/auth/presentation/unknown_role_screen.dart';
import '../../features/notifications/presentation/notifications_screen.dart';
import '../../features/profile/presentation/profile_screen.dart';
import '../../features/requests/presentation/home_screen.dart';
import '../../features/requests/presentation/new_request_screen.dart';
import '../../features/requests/presentation/request_detail_screen.dart';
import '../../features/technician/presentation/technician_jobs_screen.dart';

abstract final class AppRoutes {
  static const String startup = '/startup';
  static const String login = '/login';
  static const String signup = '/signup';
  static const String adminNotice = '/admin-notice';
  static const String accessDenied = '/access-denied';

  static const String requesterRequests = '/requester/requests';
  static const String requesterAlerts = '/requester/alerts';
  static const String requesterProfile = '/requester/profile';

  static const String newRequest = '/requests/new';
  static const String requestDetail = '/requests/:id';
  static String requestDetailPath(int id) => '/requests/$id';

  static const String technicianJobs = '/technician/jobs';
  static const String technicianAlerts = '/technician/alerts';
  static const String technicianProfile = '/technician/profile';
}

bool _isSharedRequestDetailLocation(String location) {
  if (!location.startsWith('/requests/')) {
    return false;
  }
  if (location == AppRoutes.newRequest ||
      location.startsWith('${AppRoutes.newRequest}/')) {
    return false;
  }
  final suffix = location.substring('/requests/'.length);
  return suffix.isNotEmpty && !suffix.contains('/');
}

/// Pure session- and role-based route guard.
///
/// Every [SessionState] maps to a disjoint set of allowed locations whose
/// redirect target is itself allowed in 1 hop, preventing redirect loops.
String? resolveSessionRedirect(SessionState sessionState, String location) {
  switch (sessionState) {
    case SessionChecking():
    case SessionCheckFailed():
      return location == AppRoutes.startup ? null : AppRoutes.startup;

    case SessionUnauthenticated():
      return (location == AppRoutes.login || location == AppRoutes.signup)
          ? null
          : AppRoutes.login;

    case SessionUnknownRole():
      return location == AppRoutes.accessDenied ? null : AppRoutes.accessDenied;

    case SessionAuthenticated(:final user):
      switch (user.role) {
        case UserRole.requester:
          final isRequesterAllowed =
              location.startsWith('/requester/') ||
              location.startsWith('/requests/');
          return isRequesterAllowed ? null : AppRoutes.requesterRequests;
        case UserRole.technician:
          final isTechnicianAllowed =
              location.startsWith('/technician/') ||
              _isSharedRequestDetailLocation(location);
          return isTechnicianAllowed ? null : AppRoutes.technicianJobs;
        case UserRole.admin:
          return location == AppRoutes.adminNotice
              ? null
              : AppRoutes.adminNotice;
        case UserRole.unknown:
          return location == AppRoutes.accessDenied
              ? null
              : AppRoutes.accessDenied;
      }
  }
}

class _RouterRefreshNotifier extends ChangeNotifier {
  void trigger() => notifyListeners();
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ref.listen<SessionState>(
    sessionControllerProvider,
    (_, _) => refreshNotifier.trigger(),
  );

  final router = GoRouter(
    initialLocation: AppRoutes.startup,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final sessionState = ref.read(sessionControllerProvider);
      return resolveSessionRedirect(sessionState, state.matchedLocation);
    },
    routes: <RouteBase>[
      GoRoute(path: '/', redirect: (context, state) => AppRoutes.startup),
      GoRoute(
        path: AppRoutes.startup,
        builder: (context, state) => const SessionBootstrapScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.signup,
        builder: (context, state) => const SignupScreen(),
      ),
      GoRoute(
        path: AppRoutes.adminNotice,
        builder: (context, state) => const AdminNoticeScreen(),
      ),
      GoRoute(
        path: AppRoutes.accessDenied,
        builder: (context, state) => const UnknownRoleScreen(),
      ),
      GoRoute(
        path: AppRoutes.newRequest,
        builder: (context, state) => const NewRequestScreen(),
      ),
      GoRoute(
        path: AppRoutes.requestDetail,
        builder: (context, state) {
          final idParam = state.pathParameters['id'] ?? '';
          final parsedId = int.tryParse(idParam) ?? -1;
          return RequestDetailScreen(requestId: parsedId);
        },
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return RequesterShell(navigationShell: navigationShell);
        },
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.requesterRequests,
                builder: (context, state) => const RequesterHomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.requesterAlerts,
                builder: (context, state) => const NotificationsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.requesterProfile,
                builder: (context, state) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return TechnicianShell(navigationShell: navigationShell);
        },
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.technicianJobs,
                builder: (context, state) => const TechnicianJobsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.technicianAlerts,
                builder: (context, state) => const NotificationsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.technicianProfile,
                builder: (context, state) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );

  ref.onDispose(() {
    router.dispose();
    refreshNotifier.dispose();
  });
  return router;
});
