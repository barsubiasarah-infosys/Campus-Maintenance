import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_tokens.dart';

/// Three-tab bottom navigation shell for `requester` accounts:
/// 1. Requests, 2. Alerts, 3. Profile.
class RequesterShell extends StatelessWidget {
  const RequesterShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    return _RoleNavigationScaffold(
      navigationShell: navigationShell,
      destinations: const <NavigationDestination>[
        NavigationDestination(
          icon: Icon(Icons.assignment_outlined),
          selectedIcon: Icon(Icons.assignment_rounded),
          label: 'Requests',
        ),
        NavigationDestination(
          icon: Icon(Icons.notifications_outlined),
          selectedIcon: Icon(Icons.notifications_rounded),
          label: 'Alerts',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline_rounded),
          selectedIcon: Icon(Icons.person_rounded),
          label: 'Profile',
        ),
      ],
    );
  }
}

/// Three-tab bottom navigation shell for `technician` accounts:
/// 1. Jobs, 2. Alerts, 3. Profile.
class TechnicianShell extends StatelessWidget {
  const TechnicianShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    return _RoleNavigationScaffold(
      navigationShell: navigationShell,
      destinations: const <NavigationDestination>[
        NavigationDestination(
          icon: Icon(Icons.handyman_outlined),
          selectedIcon: Icon(Icons.handyman_rounded),
          label: 'Jobs',
        ),
        NavigationDestination(
          icon: Icon(Icons.notifications_outlined),
          selectedIcon: Icon(Icons.notifications_rounded),
          label: 'Alerts',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline_rounded),
          selectedIcon: Icon(Icons.person_rounded),
          label: 'Profile',
        ),
      ],
    );
  }
}

class _RoleNavigationScaffold extends StatelessWidget {
  const _RoleNavigationScaffold({
    required this.navigationShell,
    required this.destinations,
  });

  final StatefulNavigationShell navigationShell;
  final List<NavigationDestination> destinations;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Divider(height: AppSpacing.hairline),
          NavigationBar(
            backgroundColor: tokens.surface,
            indicatorColor: tokens.accentSoft,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            selectedIndex: navigationShell.currentIndex,
            onDestinationSelected: (index) {
              navigationShell.goBranch(
                index,
                initialLocation: index == navigationShell.currentIndex,
              );
            },
            destinations: destinations,
          ),
        ],
      ),
    );
  }
}

/// Placeholder screen for role-shell tabs implemented in later batches.
class RoleTabPlaceholderScreen extends StatelessWidget {
  const RoleTabPlaceholderScreen({
    required this.title,
    required this.description,
    required this.icon,
    super.key,
  });

  final String title;
  final String description;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tokens = context.tokens;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(AppSpacing.hairline),
          child: Divider(height: AppSpacing.hairline),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.s16),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.s24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.s12),
                      decoration: BoxDecoration(
                        color: tokens.accentSoft,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                      ),
                      child: Icon(
                        icon,
                        color: tokens.accent,
                        size: AppSpacing.s24,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s16),
                    Text(title, style: textTheme.titleLarge),
                    const SizedBox(height: AppSpacing.s8),
                    Text(
                      description,
                      style: textTheme.bodyMedium?.copyWith(
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
