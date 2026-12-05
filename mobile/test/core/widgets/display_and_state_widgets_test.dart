import 'dart:async';

import 'package:campusfix/core/theme/app_theme.dart';
import 'package:campusfix/core/theme/app_tokens.dart';
import 'package:campusfix/core/widgets/empty_state.dart';
import 'package:campusfix/core/widgets/error_state.dart';
import 'package:campusfix/core/widgets/offline_banner.dart';
import 'package:campusfix/core/widgets/priority_dot.dart';
import 'package:campusfix/core/widgets/request_card.dart';
import 'package:campusfix/core/widgets/skeleton_list.dart';
import 'package:campusfix/core/widgets/status_chip.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';

class _FakeConnectivitySource implements ConnectivitySource {
  _FakeConnectivitySource({required this.initial, required this.stream});

  final List<ConnectivityResult> initial;
  final Stream<List<ConnectivityResult>> stream;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => initial;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => stream;
}

Widget _wrapInScaffold(Widget child, {bool disableAnimations = false}) {
  final app = MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(body: SafeArea(child: child)),
  );
  if (!disableAnimations) {
    return app;
  }
  return Builder(
    builder: (context) {
      final existing = MediaQuery.maybeOf(context) ?? const MediaQueryData();
      return MediaQuery(
        data: existing.copyWith(disableAnimations: true),
        child: app,
      );
    },
  );
}

void main() {
  setUpAll(configureOfflineTestEnvironment);

  group('StatusChip', () {
    testWidgets(
      'maps every known status to exact token colors and labels and handles unknown statuses safely',
      (tester) async {
        configureOfflineTestEnvironment();

        const expectedStatuses =
            <String, ({String label, TokenColorPair pair})>{
              'submitted': (
                label: 'Submitted',
                pair: AppColors.statusSubmitted,
              ),
              'under_review': (
                label: 'Under review',
                pair: AppColors.statusUnderReview,
              ),
              'assigned': (label: 'Assigned', pair: AppColors.statusAssigned),
              'in_progress': (
                label: 'In progress',
                pair: AppColors.statusInProgress,
              ),
              'completed': (
                label: 'Completed',
                pair: AppColors.statusCompleted,
              ),
              'closed': (label: 'Closed', pair: AppColors.statusClosed),
              'cancelled': (
                label: 'Cancelled',
                pair: AppColors.statusCancelled,
              ),
              'rejected': (label: 'Rejected', pair: AppColors.statusRejected),
            };

        for (final entry in expectedStatuses.entries) {
          await tester.pumpWidget(
            _wrapInScaffold(Center(child: StatusChip(status: entry.key))),
          );

          expect(find.text(entry.value.label), findsOneWidget);
          final container = tester.widget<Container>(
            find.descendant(
              of: find.byType(StatusChip),
              matching: find.byType(Container),
            ),
          );
          final decoration = container.decoration! as BoxDecoration;
          expect(decoration.color, entry.value.pair.background);

          final text = tester.widget<Text>(find.text(entry.value.label));
          expect(text.style?.color, entry.value.pair.foreground);
        }

        // Unknown status shows neutral chip with raw text and never throws.
        await tester.pumpWidget(
          _wrapInScaffold(
            const Center(child: StatusChip(status: 'legacy_archived')),
          ),
        );
        expect(find.text('legacy_archived'), findsOneWidget);
        final unknownContainer = tester.widget<Container>(
          find.descendant(
            of: find.byType(StatusChip),
            matching: find.byType(Container),
          ),
        );
        final unknownDeco = unknownContainer.decoration! as BoxDecoration;
        expect(unknownDeco.color, AppColors.statusSubmitted.background);
      },
    );

    testScreenAtRequiredViewports(
      'StatusChip renders all workflow and unknown statuses without overflow',
      buildApp: () => _wrapInScaffold(
        const Padding(
          padding: EdgeInsets.all(AppSpacing.s16),
          child: Wrap(
            spacing: AppSpacing.s8,
            runSpacing: AppSpacing.s8,
            children: <Widget>[
              StatusChip(status: 'submitted'),
              StatusChip(status: 'under_review'),
              StatusChip(status: 'assigned'),
              StatusChip(status: 'in_progress'),
              StatusChip(status: 'completed'),
              StatusChip(status: 'closed'),
              StatusChip(status: 'cancelled'),
              StatusChip(status: 'rejected'),
              StatusChip(status: 'custom_unknown_status'),
            ],
          ),
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.text('Under review'), findsOneWidget);
        expect(find.text('In progress'), findsOneWidget);
        expect(find.text('custom_unknown_status'), findsOneWidget);
      },
    );
  });

  group('PriorityDot', () {
    testWidgets(
      'maps every priority to exact token color and always displays text label',
      (tester) async {
        configureOfflineTestEnvironment();

        const expectedPriorities = <String, ({String label, Color color})>{
          'low': (label: 'Low', color: AppColors.priorityLow),
          'medium': (label: 'Medium', color: AppColors.priorityMedium),
          'high': (label: 'High', color: AppColors.priorityHigh),
          'urgent': (label: 'Urgent', color: AppColors.priorityUrgent),
        };

        for (final entry in expectedPriorities.entries) {
          await tester.pumpWidget(
            _wrapInScaffold(Center(child: PriorityDot(priority: entry.key))),
          );

          expect(find.text(entry.value.label), findsOneWidget);
          final dot = tester.widget<Container>(
            find.descendant(
              of: find.byType(PriorityDot),
              matching: find.byType(Container),
            ),
          );
          final decoration = dot.decoration! as BoxDecoration;
          expect(decoration.color, entry.value.color);
          expect(decoration.shape, BoxShape.circle);

          final labelText = tester.widget<Text>(find.text(entry.value.label));
          expect(labelText.style?.color, entry.value.color);
        }

        // Unknown priority never throws and still shows text label.
        await tester.pumpWidget(
          _wrapInScaffold(const Center(child: PriorityDot(priority: 'custom'))),
        );
        expect(find.text('custom'), findsOneWidget);
      },
    );

    testScreenAtRequiredViewports(
      'PriorityDot renders all priority levels without overflow',
      buildApp: () => _wrapInScaffold(
        const Padding(
          padding: EdgeInsets.all(AppSpacing.s16),
          child: Wrap(
            spacing: AppSpacing.s12,
            runSpacing: AppSpacing.s8,
            children: <Widget>[
              PriorityDot(priority: 'low'),
              PriorityDot(priority: 'medium'),
              PriorityDot(priority: 'high'),
              PriorityDot(priority: 'urgent'),
            ],
          ),
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.text('Low'), findsOneWidget);
        expect(find.text('Medium'), findsOneWidget);
        expect(find.text('High'), findsOneWidget);
        expect(find.text('Urgent'), findsOneWidget);
      },
    );
  });

  group('RequestCard', () {
    test(
      'formats UTC timestamps in Asia/Manila (UTC+8) without timezone package',
      () {
        expect(
          RequestCard.formatManilaDate(DateTime.parse('2026-11-14T16:30:00Z')),
          '15 Nov 2026',
        );
        expect(
          RequestCard.formatManilaDate(DateTime.parse('2026-11-14T15:59:59Z')),
          '14 Nov 2026',
        );
      },
    );

    testWidgets(
      'renders all fields, formats Manila date, enforces 2-line title ellipsis, semantics, and onTap',
      (tester) async {
        configureOfflineTestEnvironment();
        final semanticsHandle = tester.ensureSemantics();
        try {
          var tapCount = 0;
          const longTitle =
              'Flickering fluorescent tube and loud ballast buzz over laboratory bench row B near emergency exit door';

          await tester.pumpWidget(
            _wrapInScaffold(
              Padding(
                padding: const EdgeInsets.all(AppSpacing.s16),
                child: RequestCard(
                  reference: 'MR-2026-0042',
                  title: longTitle,
                  locationText: 'Science • Room 102 - Chemistry Lab',
                  status: 'under_review',
                  priority: 'high',
                  createdAt: DateTime.parse('2026-11-14T16:30:00Z'),
                  onTap: () => tapCount++,
                ),
              ),
            ),
          );

          expect(find.text('MR-2026-0042'), findsOneWidget);
          expect(find.text('Under review'), findsOneWidget);
          expect(find.text(longTitle), findsOneWidget);
          expect(
            find.text('Science • Room 102 - Chemistry Lab'),
            findsOneWidget,
          );
          expect(find.text('High'), findsOneWidget);
          expect(find.text('15 Nov 2026'), findsOneWidget);

          final titleWidget = tester.widget<Text>(find.text(longTitle));
          expect(titleWidget.maxLines, 2);
          expect(titleWidget.overflow, TextOverflow.ellipsis);

          final cardSize = tester.getSize(find.byType(RequestCard));
          expect(
            cardSize.height,
            greaterThanOrEqualTo(AppSpacing.minTouchTarget),
          );

          final cardMaterial = tester.widget<Material>(
            find
                .descendant(
                  of: find.byType(RequestCard),
                  matching: find.byType(Material),
                )
                .first,
          );
          expect(cardMaterial.elevation, 0);
          final shape = cardMaterial.shape! as RoundedRectangleBorder;
          expect(shape.borderRadius, BorderRadius.circular(AppRadii.card));
          expect(shape.side.width, AppSpacing.hairline);

          expect(
            find.bySemanticsLabel(
              'MR-2026-0042, $longTitle, Status: Under review, Priority: High',
            ),
            findsOneWidget,
          );

          await tester.tap(find.byType(RequestCard));
          await tester.pump();
          expect(tapCount, 1);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testScreenAtRequiredViewports(
      'RequestCard renders long values without overflow',
      buildApp: () => _wrapInScaffold(
        Padding(
          padding: const EdgeInsets.all(AppSpacing.s16),
          child: RequestCard(
            reference: 'MR-2026-0199',
            title: 'Air-conditioning unit leaking condensation water onto lecture podium and power strip',
            locationText: 'Engineering • Room 201 - Computer Lab 1 (2F)',
            status: 'in_progress',
            priority: 'urgent',
            createdAt: DateTime.parse('2026-11-14T16:30:00Z'),
            onTap: () {},
          ),
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.text('15 Nov 2026'), findsOneWidget);
        expect(find.text('In progress'), findsOneWidget);
        expect(find.text('Urgent'), findsOneWidget);
      },
    );
  });

  group('EmptyState and ErrorState', () {
    testWidgets('EmptyState renders optional action only when provided', (
      tester,
    ) async {
      configureOfflineTestEnvironment();

      await tester.pumpWidget(
        _wrapInScaffold(
          const EmptyState(
            icon: Icons.inbox_outlined,
            message: 'You have not submitted any maintenance requests yet.',
          ),
        ),
      );
      expect(
        find.text('You have not submitted any maintenance requests yet.'),
        findsOneWidget,
      );
      expect(find.byType(FilledButton), findsNothing);

      var actionTapped = 0;
      await tester.pumpWidget(
        _wrapInScaffold(
          EmptyState(
            icon: Icons.inbox_outlined,
            message: 'You have not submitted any maintenance requests yet.',
            actionLabel: 'New request',
            onAction: () => actionTapped++,
          ),
        ),
      );

      final buttonFinder = find.widgetWithText(FilledButton, 'New request');
      expect(buttonFinder, findsOneWidget);
      expect(
        tester.getSize(buttonFinder).height,
        greaterThanOrEqualTo(AppSpacing.minTouchTarget),
      );

      await tester.tap(buttonFinder);
      await tester.pump();
      expect(actionTapped, 1);
    });

    testWidgets(
      'ErrorState invokes Retry and falls back to generic message when empty',
      (tester) async {
        configureOfflineTestEnvironment();
        var retryCount = 0;

        await tester.pumpWidget(
          _wrapInScaffold(
            ErrorState(message: '   ', onRetry: () => retryCount++),
          ),
        );

        expect(find.text(ErrorState.genericMessage), findsOneWidget);
        final retryFinder = find.widgetWithText(FilledButton, 'Retry');
        expect(retryFinder, findsOneWidget);
        expect(
          tester.getSize(retryFinder).height,
          greaterThanOrEqualTo(AppSpacing.minTouchTarget),
        );

        await tester.tap(retryFinder);
        await tester.pump();
        expect(retryCount, 1);

        await tester.pumpWidget(
          _wrapInScaffold(
            ErrorState(
              message: 'Could not reach the maintenance server.',
              onRetry: () => retryCount++,
            ),
          ),
        );
        expect(
          find.text('Could not reach the maintenance server.'),
          findsOneWidget,
        );
      },
    );

    testScreenAtRequiredViewports(
      'EmptyState with action renders without overflow',
      buildApp: () => _wrapInScaffold(
        EmptyState(
          icon: Icons.assignment_outlined,
          message: 'No requests match your selected filter.',
          actionLabel: 'Clear filters',
          onAction: () {},
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.text('Clear filters'), findsOneWidget);
      },
    );

    testScreenAtRequiredViewports(
      'ErrorState renders without overflow',
      buildApp: () => _wrapInScaffold(
        ErrorState(
          message: 'Unable to load requests. Check your connection and retry.',
          onRetry: () {},
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.text('Retry'), findsOneWidget);
      },
    );
  });

  group('SkeletonList', () {
    testWidgets(
      'animates when enabled and stops animating when disableAnimations is true',
      (tester) async {
        configureOfflineTestEnvironment();

        await tester.pumpWidget(
          _wrapInScaffold(const SkeletonList(itemCount: 3, itemHeight: 88)),
        );
        expect(tester.binding.hasScheduledFrame, isTrue);
        await tester.pump(const Duration(milliseconds: 400));

        // With MediaQuery disableAnimations: true, pumpAndSettle completes cleanly
        // without timing out because the AnimationController stops.
        await tester.pumpWidget(
          _wrapInScaffold(
            const SkeletonList(itemCount: 4, itemHeight: 88),
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SkeletonList), findsOneWidget);
      },
    );

    testScreenAtRequiredViewports(
      'SkeletonList renders without overflow across viewports',
      buildApp: () => _wrapInScaffold(
        const SkeletonList(
          itemCount: 6,
          itemHeight: 92,
          disableAnimations: true,
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.byType(SkeletonList), findsOneWidget);
      },
    );
  });

  group('OfflineBanner', () {
    testWidgets(
      'shows slim banner only when connectivity reports none and never blocks actions',
      (tester) async {
        configureOfflineTestEnvironment();
        final controller =
            StreamController<List<ConnectivityResult>>.broadcast();
        addTearDown(controller.close);

        var buttonTapCount = 0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              connectivitySourceProvider.overrideWithValue(
                _FakeConnectivitySource(
                  initial: const <ConnectivityResult>[ConnectivityResult.wifi],
                  stream: controller.stream,
                ),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: Column(
                  children: <Widget>[
                    const OfflineBanner(),
                    FilledButton(
                      onPressed: () => buttonTapCount++,
                      child: const Text('Submit anyway'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initially connected -> banner hidden.
        expect(find.text(OfflineBanner.offlineMessage), findsNothing);

        // Transition to offline -> banner appears, action below remains unblocked.
        controller.add(const <ConnectivityResult>[ConnectivityResult.none]);
        await tester.pumpAndSettle();
        expect(find.text(OfflineBanner.offlineMessage), findsOneWidget);

        await tester.tap(find.text('Submit anyway'));
        await tester.pump();
        expect(buttonTapCount, 1);

        // Transition back online -> banner hides automatically.
        controller.add(const <ConnectivityResult>[ConnectivityResult.mobile]);
        await tester.pumpAndSettle();
        expect(find.text(OfflineBanner.offlineMessage), findsNothing);
      },
    );

    testScreenAtRequiredViewports(
      'OfflineBanner renders without overflow when offline',
      buildApp: () => ProviderScope(
        overrides: [
          connectivitySourceProvider.overrideWithValue(
            _FakeConnectivitySource(
              initial: const <ConnectivityResult>[ConnectivityResult.none],
              stream: const Stream<List<ConnectivityResult>>.empty(),
            ),
          ),
        ],
        child: _wrapInScaffold(
          const Column(
            children: <Widget>[
              OfflineBanner(),
              Expanded(child: SizedBox.expand()),
            ],
          ),
        ),
      ),
      verify: (tester, viewport) async {
        expect(find.text(OfflineBanner.offlineMessage), findsOneWidget);
      },
    );
  });
}
