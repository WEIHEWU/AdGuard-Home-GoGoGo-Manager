import 'package:flutter/material.dart';

/// Restrained sweeping-shimmer skeleton loader (`PageMotion-Pack 04`).
///
/// Only animates while mounted in loading state; immediately disposes its
/// [AnimationController] when real content fades in (zero idle power cost).
class LiquidGlassSkeletonScope extends StatefulWidget {
  final Widget child;

  const LiquidGlassSkeletonScope({
    super.key,
    required this.child,
  });

  @override
  State<LiquidGlassSkeletonScope> createState() =>
      _LiquidGlassSkeletonScopeState();
}

class _LiquidGlassSkeletonScopeState extends State<LiquidGlassSkeletonScope>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFE8EBF0);
    final highlight = isDark
        ? Colors.white.withValues(alpha: 0.15)
        : Colors.white.withValues(alpha: 0.85);

    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final slide = _controller.value * 2.4 - 0.7;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) {
            return LinearGradient(
              begin: Alignment(slide - 0.55, -0.18),
              end: Alignment(slide + 0.55, 0.18),
              colors: [base, highlight, base],
              stops: const [0.15, 0.5, 0.85],
            ).createShader(bounds);
          },
          child: child,
        );
      },
    );
  }
}

class SkeletonBlock extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;

  const SkeletonBlock({
    super.key,
    this.width,
    required this.height,
    this.radius = 12,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : const Color(0xFFE8EBF0),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Home screen skeleton matching `ProtectionSwitch` + 2x2 `HomeSummaryCards`.
class HomeSkeletonView extends StatelessWidget {
  const HomeSkeletonView({super.key});

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSkeletonScope(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: const [
          SkeletonBlock(height: 156, radius: 22),
          SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: SkeletonBlock(height: 132, radius: 20)),
              SizedBox(width: 12),
              Expanded(child: SkeletonBlock(height: 132, radius: 20)),
            ],
          ),
          SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: SkeletonBlock(height: 132, radius: 20)),
              SizedBox(width: 12),
              Expanded(child: SkeletonBlock(height: 132, radius: 20)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Logs / list skeleton matching dense log tiles.
class ListSkeletonView extends StatelessWidget {
  final int itemCount;

  const ListSkeletonView({
    super.key,
    this.itemCount = 8,
  });

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSkeletonScope(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: itemCount,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, __) => const SkeletonBlock(height: 60, radius: 16),
      ),
    );
  }
}
