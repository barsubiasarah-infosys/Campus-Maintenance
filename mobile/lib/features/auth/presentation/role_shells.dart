import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../notifications/application/notifications_controller.dart';

/// Three-tab bottom navigation shell for `requester` accounts:
/// 1. Requests, 2. Alerts (with unread badge), 3. Profile.
class RequesterShell extends ConsumerWidget {
  const RequesterShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unreadCount = ref.watch(unreadNotificationsCountProvider);

    return _RoleNavigationScaffold(
      navigationShell: navigationShell,
      destinations: <NavigationDestination>[
        const NavigationDestination(
          icon: Icon(Icons.assignment_outlined),
          selectedIcon: Icon(Icons.assignment_rounded),
          label: 'Requests',
        ),
        NavigationDestination(
          icon: _AlertsBadgeIcon(
            unreadCount: unreadCount,
            icon: Icons.notifications_outlined,
          ),
          selectedIcon: _AlertsBadgeIcon(
            unreadCount: unreadCount,
            icon: Icons.notifications_rounded,
          ),
          label: 'Alerts',
        ),
        const NavigationDestination(
          icon: Icon(Icons.person_outline_rounded),
          selectedIcon: Icon(Icons.person_rounded),
          label: 'Profile',
        ),
      ],
    );
  }
}

/// Three-tab bottom navigation shell for `technician` accounts:
/// 1. Jobs, 2. Alerts (with unread badge), 3. Profile.
class TechnicianShell extends ConsumerWidget {
  const TechnicianShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unreadCount = ref.watch(unreadNotificationsCountProvider);

    return _RoleNavigationScaffold(
      navigationShell: navigationShell,
      destinations: <NavigationDestination>[
        const NavigationDestination(
          icon: Icon(Icons.handyman_outlined),
          selectedIcon: Icon(Icons.handyman_rounded),
          label: 'Jobs',
        ),
        NavigationDestination(
          icon: _AlertsBadgeIcon(
            unreadCount: unreadCount,
            icon: Icons.notifications_outlined,
          ),
          selectedIcon: _AlertsBadgeIcon(
            unreadCount: unreadCount,
            icon: Icons.notifications_rounded,
          ),
          label: 'Alerts',
        ),
        const NavigationDestination(
          icon: Icon(Icons.person_outline_rounded),
          selectedIcon: Icon(Icons.person_rounded),
          label: 'Profile',
        ),
      ],
    );
  }
}

class _AlertsBadgeIcon extends StatelessWidget {
  const _AlertsBadgeIcon({required this.unreadCount, required this.icon});

  final int unreadCount;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final labelText = unreadCount > 99 ? '99+' : '$unreadCount';

    return Badge(
      key: Key('alerts_unread_badge_${icon.codePoint}'),
      isLabelVisible: unreadCount > 0,
      backgroundColor: tokens.danger,
      textColor: tokens.surface,
      label: Text(labelText),
      child: Icon(icon),
    );
  }
}

class _RoleNavigationScaffold extends ConsumerStatefulWidget {
  const _RoleNavigationScaffold({
    required this.navigationShell,
    required this.destinations,
  });

  final StatefulNavigationShell navigationShell;
  final List<NavigationDestination> destinations;

  @override
  ConsumerState<_RoleNavigationScaffold> createState() =>
      _RoleNavigationScaffoldState();
}

class _RoleNavigationScaffoldState
    extends ConsumerState<_RoleNavigationScaffold>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(ref.read(unreadNotificationsCountProvider.notifier).refresh());
      if (ref.read(notificationsControllerProvider.exists)) {
        unawaited(ref.read(notificationsControllerProvider.notifier).refresh());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Scaffold(
      body: widget.navigationShell,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Divider(height: AppSpacing.hairline),
          NavigationBar(
            backgroundColor: tokens.surface,
            indicatorColor: tokens.accentSoft,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            selectedIndex: widget.navigationShell.currentIndex,
            onDestinationSelected: (index) {
              if (index == 1) {
                unawaited(
                  ref.read(unreadNotificationsCountProvider.notifier).refresh(),
                );
              }
              widget.navigationShell.goBranch(
                index,
                initialLocation: index == widget.navigationShell.currentIndex,
              );
            },
            destinations: widget.destinations,
          ),
        ],
      ),
    );
  }
}
