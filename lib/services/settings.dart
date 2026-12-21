import 'package:flutter/services.dart';
import 'aim_service.dart';

class Settings {
  static const channel = MethodChannel('siege/local');
  static final current = Settings();
  AimMode mode = AimMode.auto;
  bool sound = true,
      low = true,
      mirror = false,
      invert = false,
      clap = false,
      haptic = false,
      arena = false;
  double sensitivity = 1;
  Future<void> load() async {
    try {
      final m = await channel.invokeMapMethod<String, Object?>('read');
      if (m == null) return;
      mode = AimMode.values.byName(m['mode'] as String);
      arena = m['arena'] == true;
      sound = m['sound'] as bool;
      low = m['low'] as bool;
      mirror = m['mirror'] as bool;
      invert = m['invert'] as bool;
      clap = m['clap'] as bool;
      haptic = m['haptic'] as bool;
      sensitivity = (m['sensitivity'] as num).toDouble().clamp(.5, 2.0);
    } on Exception {
      return;
    }
  }

  Future<void> save() async {
    try {
      await channel.invokeMethod<void>('save', {
        'mode': mode.name,
        'arena': arena,
        'sound': sound,
        'low': low,
        'mirror': mirror,
        'invert': invert,
        'clap': clap,
        'haptic': haptic,
        'sensitivity': sensitivity
      });
    } on Exception {
      return;
    }
  }
}
