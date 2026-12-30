import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// User-chosen text size multiplier, on top of the system text scale.
///
/// The system setting (Android font size / browser zoom) is always honoured
/// first; this multiplies it further for users who want bigger text only
/// inside Rent Guru. The combined scale is clamped so layouts stay usable
/// at extremes instead of overflowing. Persisted on this device.
class TextScaleNotifier extends StateNotifier<double> {
  TextScaleNotifier() : super(1.0) {
    _restore();
  }

  static const _key = 'rent_guru_text_scale';

  /// Selectable steps offered in Settings (label key -> multiplier).
  static const steps = <String, double>{
    'Small': 0.9,
    'Normal': 1.0,
    'Large': 1.15,
    'Extra large': 1.3,
  };

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getDouble(_key);
      if (saved != null && saved >= 0.8 && saved <= 1.5) state = saved;
    } catch (_) {}
  }

  Future<void> set(double scale) async {
    state = scale.clamp(0.8, 1.5);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_key, state);
    } catch (_) {}
  }
}

final textScaleProvider = StateNotifierProvider<TextScaleNotifier, double>(
    (_) => TextScaleNotifier());

/// Applies the user's text-size choice to everything below it.
///
/// Installed once in `MaterialApp.builder`. Multiplies the platform text
/// scaler by the saved preference and clamps the result to 0.8x-1.6x:
/// large enough to genuinely help low-vision users, bounded so cards and
/// bottom navigation do not break apart.
class AppTextScaleScope extends ConsumerWidget {
  const AppTextScaleScope({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userScale = ref.watch(textScaleProvider);
    if (userScale == 1.0) return child;
    final media = MediaQuery.of(context);
    final combined = (media.textScaler.scale(1.0) * userScale).clamp(0.8, 1.6);
    return MediaQuery(
      data: media.copyWith(textScaler: TextScaler.linear(combined)),
      child: child,
    );
  }
}
