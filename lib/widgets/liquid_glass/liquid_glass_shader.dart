import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Manages the compiled Liquid Glass [ui.FragmentProgram] singleton.
///
/// Preloads asynchronously at app startup and exposes [isReady]. When running
/// on Skia, headless widget tests, or older GPUs where
/// [ui.ImageFilter.isShaderFilterSupported] is `false`, consumers automatically
/// fall back to lightweight frosted `ImageFilter.blur` + specular border.
class LiquidGlassShader {
  LiquidGlassShader._();

  static const String assetPath = 'shaders/liquid_glass.frag';

  static ui.FragmentProgram? _program;
  static Future<void>? _loading;
  static bool _failed = false;
  static final ValueNotifier<int> readyVersion = ValueNotifier<int>(0);

  /// Whether native Impeller shader `BackdropFilter` is supported and loaded.
  static bool get isReady =>
      ui.ImageFilter.isShaderFilterSupported && _program != null && !_failed;

  /// Triggers one-time async preload of the fragment shader.
  static Future<void> preload() {
    if (_program != null || _failed || !ui.ImageFilter.isShaderFilterSupported) {
      return Future<void>.value();
    }
    return _loading ??= _loadInternal();
  }

  static Future<void> _loadInternal() async {
    try {
      _program = await ui.FragmentProgram.fromAsset(assetPath);
      readyVersion.value++;
    } catch (_) {
      _failed = true;
    }
  }

  /// Creates a new [ui.FragmentShader] instance if ready, or returns `null`.
  static ui.FragmentShader? createShader() {
    if (!isReady) return null;
    try {
      return _program!.fragmentShader();
    } catch (_) {
      return null;
    }
  }
}
