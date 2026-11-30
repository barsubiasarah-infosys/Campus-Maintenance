import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Injectable connectivity interface so widget tests never invoke platform channels.
abstract interface class ConnectivitySource {
  Future<List<ConnectivityResult>> checkConnectivity();
  Stream<List<ConnectivityResult>> get onConnectivityChanged;
}

/// Default [ConnectivitySource] backed by `connectivity_plus`.
class PlusConnectivitySource implements ConnectivitySource {
  PlusConnectivitySource({Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() =>
      _connectivity.checkConnectivity();

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      _connectivity.onConnectivityChanged;
}

/// Returns `true` when [results] reports no active network transport.
bool isConnectivityNone(List<ConnectivityResult> results) {
  return results.isEmpty ||
      results.every((result) => result == ConnectivityResult.none);
}

final connectivitySourceProvider = Provider<ConnectivitySource>((ref) {
  return PlusConnectivitySource();
});

final connectivityResultsStreamProvider =
    StreamProvider<List<ConnectivityResult>>((ref) async* {
      final source = ref.watch(connectivitySourceProvider);
      try {
        yield await source.checkConnectivity();
      } on Object {
        // Advisory only: ignore platform probe errors and assume connected.
        yield const <ConnectivityResult>[ConnectivityResult.wifi];
      }
      yield* source.onConnectivityChanged.handleError((Object _) {});
    }, retry: (_, _) => null);

/// Advisory slim banner shown when connectivity reports `none`.
///
/// Never blocks or gates user actions or outgoing HTTP requests.
class OfflineBanner extends ConsumerWidget {
  const OfflineBanner({super.key, this.connectivityStream});

  static const String offlineMessage = 'No internet connection';

  /// Optional direct stream override for standalone widget usage.
  final Stream<List<ConnectivityResult>>? connectivityStream;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final directStream = connectivityStream;
    if (directStream != null) {
      return StreamBuilder<List<ConnectivityResult>>(
        stream: directStream,
        builder: (context, snapshot) {
          final results = snapshot.data;
          if (results == null || !isConnectivityNone(results)) {
            return const SizedBox.shrink();
          }
          return const _OfflineBannerBar();
        },
      );
    }

    final connectivityAsync = ref.watch(connectivityResultsStreamProvider);
    final isOffline = connectivityAsync.when(
      data: isConnectivityNone,
      loading: () => false,
      error: (_, _) => false,
    );

    if (!isOffline) {
      return const SizedBox.shrink();
    }
    return const _OfflineBannerBar();
  }
}

class _OfflineBannerBar extends StatelessWidget {
  const _OfflineBannerBar();

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final alertColors = tokens.alertWarning;
    final textStyle = Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: alertColors.foreground);

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s16,
          vertical: AppSpacing.s8,
        ),
        decoration: BoxDecoration(
          color: alertColors.background,
          border: Border(
            bottom: BorderSide(
              color: tokens.border,
              width: AppSpacing.hairline,
            ),
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.wifi_off_rounded,
              size: AppSpacing.s16,
              color: alertColors.foreground,
            ),
            const SizedBox(width: AppSpacing.s8),
            Expanded(
              child: Text(
                OfflineBanner.offlineMessage,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textStyle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
