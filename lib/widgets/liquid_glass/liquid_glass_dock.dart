import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'package:adguard_home_manager/widgets/liquid_glass/liquid_glass_surface.dart';

class LiquidGlassDockItem {
  final IconData icon;
  final String label;

  const LiquidGlassDockItem({
    required this.icon,
    required this.label,
  });
}

/// CoolApk-inspired floating Liquid Glass bottom navigation dock.
///
/// Key optics & physics:
/// - Floating translucent glass capsule (`extendBody: true` compatible) with
///   real GLSL bevel refraction behind the bar.
/// - Resting selected item has a subtle glass pill behind it.
/// - Pressing or dragging pops out a magnifying Liquid Glass lens that extends
///   slightly above and below the 64px bar, follows the finger with zero lag,
///   stretches subtly with horizontal velocity, and snaps to the nearest tab
///   with an underdamped spring (`stiffness: 260, ratio: 0.55`) on release.
/// - Zero idle CPU/GPU cost: animations stop completely when at rest.
class LiquidGlassDock extends StatefulWidget {
  final List<LiquidGlassDockItem> items;
  final int currentIndex;
  final ValueChanged<int> onSelected;

  const LiquidGlassDock({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onSelected,
  });

  @override
  State<LiquidGlassDock> createState() => _LiquidGlassDockState();
}

class _LiquidGlassDockState extends State<LiquidGlassDock>
    with TickerProviderStateMixin {
  static final SpringDescription _posSpring =
      SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 260.0,
    ratio: 0.55,
  );
  static final SpringDescription _lensSpring =
      SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 300.0,
    ratio: 0.62,
  );

  late final AnimationController _posController;
  late final AnimationController _lensController;
  late final AnimationController _stretchController;

  bool _dragging = false;
  int _hoveredIndex = 0;
  double _dockInnerWidth = 0;

  @override
  void initState() {
    super.initState();
    _hoveredIndex = widget.currentIndex;
    _posController = AnimationController.unbounded(
      vsync: this,
      value: widget.currentIndex.toDouble(),
    );
    _lensController = AnimationController.unbounded(
      vsync: this,
      value: 0.0,
    );
    _stretchController = AnimationController.unbounded(
      vsync: this,
      value: 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant LiquidGlassDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentIndex != oldWidget.currentIndex && !_dragging) {
      _hoveredIndex = widget.currentIndex;
      _animatePosTo(widget.currentIndex.toDouble());
    }
    final maxIdx = math.max(0, widget.items.length - 1).toDouble();
    if (_posController.value > maxIdx) {
      _posController.value = maxIdx;
    }
  }

  @override
  void dispose() {
    _posController.dispose();
    _lensController.dispose();
    _stretchController.dispose();
    super.dispose();
  }

  void _animatePosTo(double target, {double velocity = 0.0}) {
    final sim = SpringSimulation(
      _posSpring,
      _posController.value,
      target,
      velocity,
    );
    _posController.animateWith(sim);
  }

  void _animateLensTo(double target) {
    final sim = SpringSimulation(
      _lensSpring,
      _lensController.value,
      target,
      _lensController.velocity,
    );
    _lensController.animateWith(sim);
  }

  void _animateStretchTo(double target) {
    final sim = SpringSimulation(
      _lensSpring,
      _stretchController.value,
      target,
      _stretchController.velocity,
    );
    _stretchController.animateWith(sim);
  }

  double _xToIndex(double localX) {
    if (widget.items.length <= 1 || _dockInnerWidth <= 0) return 0.0;
    final slotW = _dockInnerWidth / widget.items.length;
    final raw = (localX - slotW * 0.5) / slotW;
    return raw.clamp(0.0, (widget.items.length - 1).toDouble());
  }

  void _handlePointerDown(Offset localPosition) {
    _dragging = true;
    final idx = _xToIndex(localPosition.dx);
    _posController.stop();
    _posController.value = idx;
    final nearest = idx.round().clamp(0, widget.items.length - 1);
    if (nearest != _hoveredIndex) {
      _hoveredIndex = nearest;
      HapticFeedback.selectionClick();
    }
    _animateLensTo(1.0);
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (widget.items.length <= 1 || _dockInnerWidth <= 0) return;
    _dragging = true;
    final slotW = _dockInnerWidth / widget.items.length;
    final nextPos = _xToIndex(details.localPosition.dx);
    _posController.stop();
    _posController.value = nextPos;

    final speedRatio = (details.delta.dx.abs() / math.max(slotW * 0.32, 1.0))
        .clamp(0.0, 1.0);
    _stretchController.stop();
    _stretchController.value =
        _stretchController.value * 0.55 + speedRatio * 0.45;

    final nearest = nextPos.round().clamp(0, widget.items.length - 1);
    if (nearest != _hoveredIndex) {
      _hoveredIndex = nearest;
      HapticFeedback.selectionClick();
    }
  }

  void _handleDragEnd({double velocityPxPerSec = 0.0}) {
    if (!_dragging) return;
    _dragging = false;
    final slotW = widget.items.isNotEmpty && _dockInnerWidth > 0
        ? _dockInnerWidth / widget.items.length
        : 80.0;
    final idxVelocity =
        (velocityPxPerSec / math.max(slotW, 1.0)).clamp(-12.0, 12.0);
    final projected =
        (_posController.value + idxVelocity * 0.06).clamp(0.0, (widget.items.length - 1).toDouble());
    final targetIndex = projected.round().clamp(0, widget.items.length - 1);

    _hoveredIndex = targetIndex;
    _animatePosTo(targetIndex.toDouble(), velocity: idxVelocity * 0.55);
    _animateLensTo(0.0);
    _animateStretchTo(0.0);

    if (targetIndex != widget.currentIndex) {
      HapticFeedback.lightImpact();
      widget.onSelected(targetIndex);
    }
  }

  void _handleTapItem(int index) {
    _dragging = false;
    _hoveredIndex = index;
    _animatePosTo(index.toDouble());
    _animateLensTo(0.0);
    _animateStretchTo(0.0);
    if (index != widget.currentIndex) {
      HapticFeedback.lightImpact();
      widget.onSelected(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final count = widget.items.length;
    if (count == 0) return const SizedBox.shrink();

    const dockHeight = LiquidGlassMetrics.dockHeight;
    const hPad = 6.0;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          LiquidGlassMetrics.dockHorizontalMargin,
          0,
          LiquidGlassMetrics.dockHorizontalMargin,
          LiquidGlassMetrics.dockBottomMargin,
        ),
        child: SizedBox(
          height: dockHeight,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final totalW = constraints.maxWidth;
              final innerW = math.max(totalW - hPad * 2, 1.0);
              _dockInnerWidth = innerW;
              final slotW = innerW / count;

              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: (d) =>
                    _handlePointerDown(d.localPosition),
                onHorizontalDragUpdate: _handleDragUpdate,
                onHorizontalDragEnd: (d) => _handleDragEnd(
                  velocityPxPerSec: d.velocity.pixelsPerSecond.dx,
                ),
                onHorizontalDragCancel: () => _handleDragEnd(),
                child: AnimatedBuilder(
                  animation: Listenable.merge([
                    _posController,
                    _lensController,
                    _stretchController,
                  ]),
                  builder: (context, _) {
                    final pos = _posController.value
                        .clamp(-0.22, (count - 1) + 0.22);
                    final lensAmt = _lensController.value.clamp(0.0, 1.35);
                    final stretch = _stretchController.value.clamp(0.0, 1.0);

                    // Resting pill: (slotW - 6) x 50 inside the 64px dock.
                    // Active lens: grows to ~1.22x wide & 76px tall (protrudes above/below dock),
                    // stretches along X up to +28% with horizontal velocity.
                    final basePillW = math.max(slotW - 6.0, 48.0);
                    final lensScaleX = 1.0 + lensAmt * 0.18 + stretch * 0.28;
                    final lensScaleY = 1.0 + lensAmt * 0.48 - stretch * 0.14;
                    final pillW = (basePillW * lensScaleX).clamp(48.0, totalW);
                    final pillH = (50.0 * lensScaleY).clamp(42.0, 82.0);
                    final centerX = hPad + (pos + 0.5) * slotW;
                    final pillLeft =
                        (centerX - pillW * 0.5).clamp(-6.0, totalW - pillW + 6.0);
                    final pillTop = (dockHeight - pillH) * 0.5;
                    final activeIdx = _dragging
                        ? _hoveredIndex
                        : widget.currentIndex.clamp(0, count - 1);

                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // Base floating glass capsule
                        Positioned.fill(
                          child: LiquidGlassSurface(
                            preset: LiquidGlassPreset.dock,
                            borderRadius:
                                BorderRadius.circular(dockHeight * 0.5),
                            child: const SizedBox.expand(),
                          ),
                        ),

                        // Resting subtle pill behind active item (fades out as lens emerges)
                        if (lensAmt < 0.85)
                          Positioned(
                            left: pillLeft,
                            top: pillTop,
                            width: pillW,
                            height: pillH,
                            child: IgnorePointer(
                              child: Opacity(
                                opacity: (1.0 - lensAmt * 0.8).clamp(0.0, 1.0),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius:
                                        BorderRadius.circular(pillH * 0.5),
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.11)
                                        : colorScheme.primary
                                            .withValues(alpha: 0.12),
                                    border: Border.all(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.16)
                                          : Colors.white.withValues(alpha: 0.72),
                                      width: 0.8,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),

                        // Tab icons & labels
                        Positioned.fill(
                          child: Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: hPad),
                            child: Row(
                              children: List.generate(count, (i) {
                                final item = widget.items[i];
                                final selected = i == activeIdx;
                                final itemColor = selected
                                    ? colorScheme.primary
                                    : colorScheme.onSurfaceVariant;
                                return Expanded(
                                  child: Semantics(
                                    selected: selected,
                                    button: true,
                                    label: item.label,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => _handleTapItem(i),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          AnimatedScale(
                                            duration: const Duration(
                                                milliseconds: 160),
                                            curve: Curves.easeOutBack,
                                            scale: selected ? 1.08 : 1.0,
                                            child: Icon(
                                              item.icon,
                                              size: 22,
                                              color: itemColor,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            item.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: selected
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                              color: itemColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ),
                        ),

                        // Pop-out optical refracting lens overlay when dragging/pressed
                        if (lensAmt > 0.04)
                          Positioned(
                            left: pillLeft,
                            top: pillTop,
                            width: pillW,
                            height: pillH,
                            child: IgnorePointer(
                              child: Opacity(
                                opacity: lensAmt.clamp(0.0, 1.0),
                                child: LiquidGlassSurface(
                                  preset: LiquidGlassPreset.lens,
                                  borderRadius:
                                      BorderRadius.circular(pillH * 0.5),
                                  magnification: 1.0 + 0.22 * lensAmt.clamp(0.0, 1.0),
                                  refraction: 36.0 * lensAmt.clamp(0.0, 1.0),
                                  chroma: 7.0 * lensAmt.clamp(0.0, 1.0),
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
