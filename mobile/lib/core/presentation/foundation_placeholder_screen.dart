import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../theme/app_tokens.dart';

class FoundationPlaceholderScreen extends StatelessWidget {
  const FoundationPlaceholderScreen({super.key});

  static const String routePath = '/';
  static const String routeName = 'foundation';

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tokens = context.tokens;

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConfig.appName),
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
                        Icons.handyman_rounded,
                        color: tokens.accent,
                        size: AppSpacing.s24,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s16),
                    Text(AppConfig.appName, style: textTheme.headlineMedium),
                    const SizedBox(height: AppSpacing.s8),
                    Text(
                      'Campus Facility Maintenance and Service Request Management.',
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
