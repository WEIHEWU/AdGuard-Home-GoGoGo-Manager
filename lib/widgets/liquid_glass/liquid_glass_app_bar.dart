import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Continuously collapsing large-title SliverAppBar (`PageMotion-Pack 03`).
///
/// As the user scrolls from 0 to [collapseDistance], the title smoothly shrinks
/// from 30px to 20px and the bar fades from clean transparent into frosted glass
/// with a subtle 1px hairline divider.
class LiquidGlassSliverAppBar extends StatelessWidget {
  final String title;
  final Widget? leading;
  final List<Widget>? actions;
  final double expandedHeight;
  final bool glassEnabled;

  const LiquidGlassSliverAppBar({
    super.key,
    required this.title,
    this.leading,
    this.actions,
    this.expandedHeight = 104,
    required this.glassEnabled,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    if (!glassEnabled) {
      return SliverAppBar(
        pinned: true,
        floating: false,
        centerTitle: false,
        leading: leading,
        title: Text(title),
        actions: actions,
      );
    }

    return SliverAppBar(
      pinned: true,
      floating: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      expandedHeight: expandedHeight,
      collapsedHeight: kToolbarHeight,
      leading: leading,
      actions: actions,
      flexibleSpace: LayoutBuilder(
        builder: (context, constraints) {
          final topPad = MediaQuery.paddingOf(context).top;
          final minH = kToolbarHeight + topPad;
          final maxH = expandedHeight + topPad;
          final denom = (maxH - minH).clamp(1.0, 1000.0);
          final p = (1.0 - (constraints.maxHeight - minH) / denom)
              .clamp(0.0, 1.0);

          final bgColor = (isDark
                  ? colorScheme.surface.withValues(alpha: 0.72 * p)
                  : colorScheme.surface.withValues(alpha: 0.78 * p));
          final dividerColor = (isDark ? Colors.white : Colors.black)
              .withValues(alpha: 0.08 * p);
          final fontSize = ui.lerpDouble(29.0, 20.0, p)!;
          final titleLeft = leading != null
              ? ui.lerpDouble(18.0, 56.0, p)!
              : ui.lerpDouble(18.0, 18.0, p)!;
          final titleBottom = ui.lerpDouble(12.0, 15.0, p)!;

          Widget bg = Container(
            decoration: BoxDecoration(
              color: bgColor,
              border: Border(
                bottom: BorderSide(color: dividerColor, width: 0.8),
              ),
            ),
          );

          if (p > 0.02) {
            bg = ClipRect(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: 16.0 * p,
                  sigmaY: 16.0 * p,
                ),
                child: bg,
              ),
            );
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              bg,
              Positioned(
                left: titleLeft,
                right: 72,
                bottom: titleBottom,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w700,
                    letterSpacing: ui.lerpDouble(-0.4, 0.0, p),
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Subtle frosted glass background helper for standard [AppBar.flexibleSpace].
class LiquidGlassAppBarBackdrop extends StatelessWidget {
  final bool enabled;

  const LiquidGlassAppBarBackdrop({
    super.key,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          decoration: BoxDecoration(
            color: isDark
                ? colorScheme.surface.withValues(alpha: 0.72)
                : colorScheme.surface.withValues(alpha: 0.78),
            border: Border(
              bottom: BorderSide(
                color: (isDark ? Colors.white : Colors.black)
                    .withValues(alpha: 0.06),
                width: 0.7,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
