import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:adguard_home_manager/providers/app_config_provider.dart';
import 'package:adguard_home_manager/widgets/liquid_glass/liquid_glass_shader.dart';

/// Shared layout metrics for the floating Liquid Glass dock so scrollable pages
/// always leave comfortable clearance beneath the capsule bar.
class LiquidGlassMetrics {
  LiquidGlassMetrics._();

  static const double dockHeight = 64.0;
  static const double dockBottomMargin = 12.0;
  static const double dockHorizontalMargin = 16.0;

  /// Total bottom inset needed by scrollable content.
  ///
  /// When hosted inside [Layout]'s `Scaffold(extendBody: true)` with
  /// [LiquidGlassDock], Flutter automatically injects the floating dock height
  /// into `MediaQuery.paddingOf(context).bottom`. Using that value avoids both
  /// double-padding and spurious gaps when screens are pushed standalone.
  static double bottomScrollPadding(BuildContext context,
      {bool liquidGlass = true}) {
    final mqBottom = MediaQuery.paddingOf(context).bottom;
    if (!liquidGlass) return 24.0;
    return mqBottom > 0 ? mqBottom + 16.0 : 24.0;
  }
}

/// Visual presets tuned for restrained, high-readability utility glass.
enum LiquidGlassPreset {
  /// Floating bottom dock: crisp bevel refraction + gentle dispersion.
  dock,

  /// Active dragged/pressed dock lens: higher magnification + bevel bend.
  lens,

  /// Content cards: ultra-clean translucent glass with fine 1px rim highlight.
  card,

  /// Top app bars & floating search capsules.
  bar,

  /// Modals and bottom sheets.
  sheet,
}

/// Helper to read whether Liquid Glass mode is currently enabled.
/// Safe even in isolated widget tests without an [AppConfigProvider] ancestor.
bool isLiquidGlassEnabled(BuildContext context, {bool listen = true}) {
  try {
    final provider = Provider.of<AppConfigProvider>(context, listen: listen);
    return provider.liquidGlassEnabled;
  } catch (_) {
    return true;
  }
}

/// A real GPU-refracted Liquid Glass surface powered by Flutter 3.47+ Impeller
/// [ui.ImageFilter.shader], with automatic graceful fallback to crisp frosted
/// `BackdropFilter` + specular rim border on unsupported backends/tests.
///
/// Zero idle CPU/GPU wakeups: no background timers or continuous animations.
class LiquidGlassSurface extends StatefulWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final LiquidGlassPreset preset;
  final EdgeInsetsGeometry? padding;
  final Color? tintColor;
  final double? refraction;
  final double? chroma;
  final double? blur;
  final double? band;
  final double? magnification;
  final double? edgeOpacity;
  final bool useShader;
  final bool enabled;

  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(22)),
    this.preset = LiquidGlassPreset.card,
    this.padding,
    this.tintColor,
    this.refraction,
    this.chroma,
    this.blur,
    this.band,
    this.magnification,
    this.edgeOpacity,
    this.useShader = true,
    this.enabled = true,
  });

  @override
  State<LiquidGlassSurface> createState() => _LiquidGlassSurfaceState();
}

class _LiquidGlassSurfaceState extends State<LiquidGlassSurface> {
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    LiquidGlassShader.preload();
    LiquidGlassShader.readyVersion.addListener(_onShaderReady);
  }

  @override
  void dispose() {
    LiquidGlassShader.readyVersion.removeListener(_onShaderReady);
    _shader?.dispose();
    super.dispose();
  }

  void _onShaderReady() {
    if (mounted) setState(() {});
  }

  ({
    double refraction,
    double chroma,
    double blur,
    double band,
    double magnify,
    double edgeWidth,
    double edgeOpacity,
    double fallbackBlur,
    double lightTintAlpha,
    double darkTintAlpha,
  }) _presetParams() {
    return switch (widget.preset) {
      LiquidGlassPreset.dock => (
          refraction: 24.0,
          chroma: 4.5,
          blur: 1.35,
          band: 38.0,
          magnify: 1.03,
          edgeWidth: 1.3,
          edgeOpacity: 0.78,
          fallbackBlur: 20.0,
          lightTintAlpha: 0.62,
          darkTintAlpha: 0.56,
        ),
      LiquidGlassPreset.lens => (
          refraction: 38.0,
          chroma: 7.5,
          blur: 1.0,
          band: 46.0,
          magnify: 1.22,
          edgeWidth: 1.5,
          edgeOpacity: 0.92,
          fallbackBlur: 10.0,
          lightTintAlpha: 0.24,
          darkTintAlpha: 0.22,
        ),
      LiquidGlassPreset.card => (
          refraction: 14.0,
          chroma: 2.2,
          blur: 1.2,
          band: 26.0,
          magnify: 1.0,
          edgeWidth: 1.1,
          edgeOpacity: 0.65,
          fallbackBlur: 14.0,
          lightTintAlpha: 0.76,
          darkTintAlpha: 0.68,
        ),
      LiquidGlassPreset.bar => (
          refraction: 18.0,
          chroma: 3.0,
          blur: 1.4,
          band: 30.0,
          magnify: 1.0,
          edgeWidth: 1.15,
          edgeOpacity: 0.72,
          fallbackBlur: 18.0,
          lightTintAlpha: 0.72,
          darkTintAlpha: 0.66,
        ),
      LiquidGlassPreset.sheet => (
          refraction: 16.0,
          chroma: 2.5,
          blur: 1.5,
          band: 32.0,
          magnify: 1.0,
          edgeWidth: 1.15,
          edgeOpacity: 0.68,
          fallbackBlur: 22.0,
          lightTintAlpha: 0.84,
          darkTintAlpha: 0.80,
        ),
    };
  }

  ui.ImageFilter _buildFilter({
    required BuildContext context,
    required Size size,
    required double dpr,
    required bool isDark,
    required Color tint,
    required double radius,
  }) {
    final p = _presetParams();
    final canUseShader = widget.useShader &&
        LiquidGlassShader.isReady &&
        size.width >= 8 &&
        size.height >= 8;

    if (canUseShader) {
      final nextShader = LiquidGlassShader.createShader();
      if (nextShader != null) {
        _shader?.dispose();
        _shader = nextShader;

        Offset globalOrigin = Offset.zero;
        final ro = context.findRenderObject();
        if (ro is RenderBox && ro.hasSize && ro.attached) {
          try {
            globalOrigin = ro.localToGlobal(Offset.zero);
          } catch (_) {}
        }

        final scale = dpr.clamp(1.0, 2.5);
        final refr = (widget.refraction ?? p.refraction) * scale;
        final chroma = (widget.chroma ?? p.chroma) * scale;
        final blurPx = (widget.blur ?? p.blur) * scale;
        final bandPx = (widget.band ?? p.band) * scale;
        final magnify = widget.magnification ?? p.magnify;
        final edgeW = p.edgeWidth * scale;
        final edgeOp = widget.edgeOpacity ?? p.edgeOpacity;

        // Index 0 & 1 are u_size (populated by Impeller). Custom floats start at 2.
        nextShader
          ..setFloat(2, globalOrigin.dx * dpr)
          ..setFloat(3, globalOrigin.dy * dpr)
          ..setFloat(4, size.width * dpr)
          ..setFloat(5, size.height * dpr)
          ..setFloat(6, radius * dpr)
          ..setFloat(7, refr)
          ..setFloat(8, chroma)
          ..setFloat(9, blurPx)
          ..setFloat(10, bandPx)
          ..setFloat(11, magnify)
          ..setFloat(12, edgeW)
          ..setFloat(13, edgeOp)
          ..setFloat(14, isDark ? 1.0 : 0.0)
          ..setFloat(15, tint.r)
          ..setFloat(16, tint.g)
          ..setFloat(17, tint.b)
          ..setFloat(18, tint.a);

        return ui.ImageFilter.shader(nextShader);
      }
    }

    return ui.ImageFilter.blur(
      sigmaX: p.fallbackBlur,
      sigmaY: p.fallbackBlur,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    if (!widget.enabled) {
      return Container(
        padding: widget.padding,
        decoration: BoxDecoration(
          color: widget.tintColor ?? colorScheme.surfaceContainerHigh,
          borderRadius: widget.borderRadius,
        ),
        child: widget.child,
      );
    }

    final p = _presetParams();
    final baseTint = widget.tintColor ??
        (isDark
            ? colorScheme.surfaceContainerHigh
                .withValues(alpha: p.darkTintAlpha)
            : colorScheme.surface.withValues(alpha: p.lightTintAlpha));

    // Only apply real-time BackdropFilter for floating glass layers (dock/lens/bar/sheet).
    // For static cards, use crisp translucent layered glass + specular rim border so scrolling
    // stays locked at 120fps on all devices with minimal GPU memory bandwidth.
    final needsBackdrop = widget.preset != LiquidGlassPreset.card;

    final rimColor = isDark
        ? Colors.white.withValues(alpha: widget.preset == LiquidGlassPreset.lens ? 0.42 : 0.16)
        : Colors.white.withValues(alpha: widget.preset == LiquidGlassPreset.lens ? 0.90 : 0.78);
    final subtleOuterLine = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : colorScheme.outlineVariant.withValues(alpha: 0.42);

    final content = Container(
      padding: widget.padding,
      decoration: BoxDecoration(
        borderRadius: widget.borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  Colors.white.withValues(
                      alpha: widget.preset == LiquidGlassPreset.lens ? 0.16 : 0.09),
                  baseTint,
                  Colors.black.withValues(
                      alpha: widget.preset == LiquidGlassPreset.lens ? 0.06 : 0.12),
                ]
              : [
                  Colors.white.withValues(
                      alpha: widget.preset == LiquidGlassPreset.lens ? 0.55 : 0.84),
                  baseTint,
                  colorScheme.surfaceContainerLow.withValues(
                      alpha: widget.preset == LiquidGlassPreset.lens ? 0.18 : 0.64),
                ],
        ),
        border: Border.all(
          color: needsBackdrop ? rimColor : subtleOuterLine,
          width: widget.preset == LiquidGlassPreset.lens ? 1.25 : 0.95,
        ),
      ),
      child: widget.child,
    );

    if (!needsBackdrop) {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: widget.borderRadius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.04),
              blurRadius: isDark ? 16 : 12,
              offset: const Offset(0, 4),
              spreadRadius: -2,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: widget.borderRadius,
          child: content,
        ),
      );
    }

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final effectiveRadius = widget.borderRadius.topLeft.x;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: widget.borderRadius,
        boxShadow: widget.preset == LiquidGlassPreset.dock
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.10),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                  spreadRadius: -4,
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: widget.borderRadius,
        child: LayoutBuilder(
          builder: (ctx, constraints) {
            final size = constraints.biggest.isFinite
                ? constraints.biggest
                : const Size(320, 64);
            return BackdropFilter(
              filter: _buildFilter(
                context: ctx,
                size: size,
                dpr: dpr,
                isDark: isDark,
                tint: baseTint,
                radius: effectiveRadius,
              ),
              child: content,
            );
          },
        ),
      ),
    );
  }
}
