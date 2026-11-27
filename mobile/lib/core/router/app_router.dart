import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../presentation/foundation_placeholder_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: FoundationPlaceholderScreen.routePath,
    routes: <RouteBase>[
      GoRoute(
        path: FoundationPlaceholderScreen.routePath,
        name: FoundationPlaceholderScreen.routeName,
        builder: (context, state) => const FoundationPlaceholderScreen(),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
