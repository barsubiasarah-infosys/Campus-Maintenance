import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Animated placeholder list used while loading server-backed records.
class SkeletonList extends StatefulWidget {
  const SkeletonList({
    super.key,
    this.itemCount = 5,
    this.itemHeight = 96.0,
    this.disableAnimations,
  }) : assert(itemCount >= 0),
       assert(itemHeight > 0);

  final int itemCount;
  final double itemHeight;
  final bool? disableAnimations;

  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.normal * 4,
  );

  bool _isAnimationDisabled(BuildContext context) {
    return widget.disableAnimations ??
        MediaQuery.maybeDisableAnimationsOf(context) ??
        false;
  }

  void _syncAnimationState() {
    if (_isAnimationDisabled(context) || widget.itemCount == 0) {
      if (_controller.isAnimating) {
        _controller.stop();
      }
      _controller.value = 0.0;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimationState();
  }

  @override
  void didUpdateWidget(covariant SkeletonList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimationState();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Semantics(
      container: true,
      label: 'Loading',
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final barColor =
              Color.lerp(
                tokens.border,
                tokens.background,
                _controller.value * 0.65,
              ) ??
              tokens.border;

          return ListView.separated(
            shrinkWrap: true,
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.s16),
            itemCount: widget.itemCount,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.s12),
            itemBuilder: (context, index) {
              return Container(
                height: widget.itemHeight,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s16,
                  vertical: AppSpacing.s8,
                ),
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(AppRadii.card),
                  border: Border.all(
                    color: tokens.border,
                    width: AppSpacing.hairline,
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final availableHeight = constraints.maxHeight;
                    if (availableHeight < 44) {
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: _SkeletonBar(
                          height: AppSpacing.s12,
                          widthFactor: 0.65,
                          color: barColor,
                        ),
                      );
                    }
                    if (availableHeight < 72) {
                      return Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          _SkeletonBar(
                            height: AppSpacing.s12,
                            widthFactor: 0.4,
                            color: barColor,
                          ),
                          const SizedBox(height: AppSpacing.s8),
                          _SkeletonBar(
                            height: AppSpacing.s12,
                            widthFactor: 0.8,
                            color: barColor,
                          ),
                        ],
                      );
                    }
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            Expanded(
                              child: _SkeletonBar(
                                height: AppSpacing.s12,
                                widthFactor: 0.45,
                                color: barColor,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.s12),
                            SizedBox(
                              width: 72,
                              child: _SkeletonBar(
                                height: AppSpacing.s16,
                                widthFactor: 1.0,
                                color: barColor,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.s8),
                        _SkeletonBar(
                          height: AppSpacing.s12,
                          widthFactor: 0.85,
                          color: barColor,
                        ),
                        const SizedBox(height: AppSpacing.s8),
                        _SkeletonBar(
                          height: AppSpacing.s12,
                          widthFactor: 0.55,
                          color: barColor,
                        ),
                      ],
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _SkeletonBar extends StatelessWidget {
  const _SkeletonBar({
    required this.height,
    required this.widthFactor,
    required this.color,
  });

  final double height;
  final double widthFactor;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFactor,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(AppRadii.chip),
        ),
      ),
    );
  }
}
