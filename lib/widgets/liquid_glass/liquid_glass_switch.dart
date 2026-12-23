import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';

import 'package:adguard_home_manager/widgets/liquid_glass/liquid_glass_surface.dart';

/// Liquid Glass tactile switch inspired by `LiquidGlass-Pack-v2`.
///
/// - Asynchronous X/Y spring damping (`k=250, ζ_x=0.6, ζ_y=0.7`) produces a
///   subtle organic jelly squish when pressed or toggled.
/// - On press, the frosted knob expands and becomes a translucent glass bead
///   with a crisp specular rim.
/// - Automatically falls back to [MiuixSwitch] when Liquid Glass mode is off.
/// - Zero idle CPU/GPU cost when settled.
class LiquidGlassSwitch extends StatefulWidget {
  final bool value;
  final bool enabled;
  final ValueChanged<bool>? onChanged;

  const LiquidGlassSwitch({
    super.key,
    required this.value,
    this.enabled = true,
    required this.onChanged,
  });

  @override
  State<LiquidGlassSwitch> createState() => _LiquidGlassSwitchState();
}

class _LiquidGlassSwitchState extends State<LiquidGlassSwitch>
    with TickerProviderStateMixin {
  static final SpringDescription _posSpring =
      SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 650.0,
    ratio: 0.92,
  );
  static final SpringDescription _jellyXSpring =
      SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 250.0,
    ratio: 0.60,
  );
  static final SpringDescription _jellyYSpring =
      SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 250.0,
    ratio: 0.70,
  );

  late final AnimationController _posController;
  late final AnimationController _scaleXController;
  late final AnimationController _scaleYController;
  late final AnimationController _pressController;

  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _posController = AnimationController.unbounded(
      vsync: this,
      value: widget.value ? 1.0 : 0.0,
    );
    _scaleXController = AnimationController.unbounded(
      vsync: this,
      value: 1.0,
    );
    _scaleYController = AnimationController.unbounded(
      vsync: this,
      value: 1.0,
    );
    _pressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
      value: 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant LiquidGlassSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) {
      _animatePos(widget.value ? 1.0 : 0.0);
      _triggerJellyPulse();
    }
  }

  @override
  void dispose() {
    _posController.dispose();
    _scaleXController.dispose();
    _scaleYController.dispose();
    _pressController.dispose();
    super.dispose();
  }

  void _animatePos(double target) {
    _posController.animateWith(
      SpringSimulation(_posSpring, _posController.value, target, 0.0),
    );
  }

  void _triggerJellyPulse() {
    _scaleXController.animateWith(
      SpringSimulation(_jellyXSpring, 1.18, 1.0, 1.4),
    );
    _scaleYController.animateWith(
      SpringSimulation(_jellyYSpring, 0.88, 1.0, -0.8),
    );
  }

  void _setPressed(bool pressed) {
    if (_pressed == pressed) return;
    _pressed = pressed;
    if (pressed) {
      _pressController.forward();
      _scaleXController.animateWith(
        SpringSimulation(_jellyXSpring, _scaleXController.value, 1.24, 0.0),
      );
      _scaleYController.animateWith(
        SpringSimulation(_jellyYSpring, _scaleYController.value, 1.12, 0.0),
      );
    } else {
      _pressController.reverse();
      _scaleXController.animateWith(
        SpringSimulation(_jellyXSpring, _scaleXController.value, 1.0, 0.0),
      );
      _scaleYController.animateWith(
        SpringSimulation(_jellyYSpring, _scaleYController.value, 1.0, 0.0),
      );
    }
  }

  void _toggle() {
    if (!widget.enabled || widget.onChanged == null) return;
    HapticFeedback.lightImpact();
    widget.onChanged!(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final glassMode = isLiquidGlassEnabled(context);
    if (!glassMode) {
      return MiuixSwitch(
        value: widget.value,
        enabled: widget.enabled,
        onChanged: widget.onChanged,
      );
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final canInteract = widget.enabled && widget.onChanged != null;

    const trackW = 54.0;
    const trackH = 31.0;
    const thumbSize = 25.0;
    const pad = 3.0;

    return Semantics(
      toggled: widget.value,
      enabled: canInteract,
      child: Opacity(
        opacity: canInteract ? 1.0 : 0.48,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: canInteract ? (_) => _setPressed(true) : null,
          onTapUp: canInteract
              ? (_) {
                  _setPressed(false);
                  _toggle();
                }
              : null,
          onTapCancel: () => _setPressed(false),
          onHorizontalDragStart: canInteract ? (_) => _setPressed(true) : null,
          onHorizontalDragUpdate: canInteract
              ? (details) {
                  final next =
                      (_posController.value + details.delta.dx / (trackW - thumbSize - pad * 2))
                          .clamp(0.0, 1.0);
                  _posController.stop();
                  _posController.value = next;
                }
              : null,
          onHorizontalDragEnd: canInteract
              ? (_) {
                  _setPressed(false);
                  final targetVal = _posController.value >= 0.5;
                  if (targetVal != widget.value) {
                    HapticFeedback.lightImpact();
                    widget.onChanged!(targetVal);
                  } else {
                    _animatePos(widget.value ? 1.0 : 0.0);
                  }
                }
              : null,
          onHorizontalDragCancel: () {
            _setPressed(false);
            _animatePos(widget.value ? 1.0 : 0.0);
          },
          child: SizedBox(
            width: trackW,
            height: trackH,
            child: AnimatedBuilder(
              animation: Listenable.merge([
                _posController,
                _scaleXController,
                _scaleYController,
                _pressController,
              ]),
              builder: (context, _) {
                final t = _posController.value.clamp(0.0, 1.0);
                final sx = _scaleXController.value.clamp(0.75, 1.38);
                final sy = _scaleYController.value.clamp(0.75, 1.30);
                final press = _pressController.value.clamp(0.0, 1.0);

                final offColor = isDark
                    ? Colors.white.withValues(alpha: 0.16)
                    : colorScheme.outlineVariant.withValues(alpha: 0.65);
                final onColor = colorScheme.primary;
                final trackColor = Color.lerp(offColor, onColor, t)!;

                final travel = trackW - thumbSize - pad * 2;
                final thumbLeft = pad + travel * t;

                return Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.centerLeft,
                  children: [
                    // Track
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(trackH * 0.5),
                          color: trackColor,
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.14)
                                : Colors.white.withValues(alpha: 0.55),
                            width: 0.8,
                          ),
                        ),
                      ),
                    ),
                    // Translucent / frosted jelly thumb
                    Positioned(
                      left: thumbLeft,
                      top: pad,
                      width: thumbSize,
                      height: thumbSize,
                      child: Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.diagonal3Values(sx, sy, 1.0),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white
                                .withValues(alpha: 0.96 - press * 0.42),
                            border: Border.all(
                              color: Colors.white
                                  .withValues(alpha: 0.85 + press * 0.15),
                              width: 1.0 + press * 0.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black
                                    .withValues(alpha: 0.16 - press * 0.06),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
