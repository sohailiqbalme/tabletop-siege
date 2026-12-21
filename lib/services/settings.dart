import 'package:flutter/services.dart';
import '../game/blaster.dart';
import 'aim_service.dart';

class Settings {
  static const channel = MethodChannel('siege/local');
  static final current = Settings();
  AimMode mode = AimMode.auto;
  BlasterType blaster = BlasterType.m416Pulse;
  bool sound = true,
      low = true,
      mirror = false,
      invert = false,
      clap = false,
      haptic = false,
      arena = false,
      coverEnabled = false;
  double sensitivity = 1;

  Future<void> load() async {
    try {
      final m = await channel.invokeMapMethod<String, Object?>('read');
      if (m == null) return;
      final modeName = m['mode'];
      if (modeName is String) {
        for (final value in AimMode.values) {
          if (value.name == modeName) {
            mode = value;
            break;
          }
        }
      }
      final blasterName = m['blaster'];
      if (blasterName is String) {
        for (final value in BlasterType.values) {
          if (value.name == blasterName) {
            blaster = value;
            break;
          }
        }
      }
      if (m['arena'] is bool) arena = m['arena'] as bool;
      if (m['sound'] is bool) sound = m['sound'] as bool;
      if (m['low'] is bool) low = m['low'] as bool;
      if (m['mirror'] is bool) mirror = m['mirror'] as bool;
      if (m['invert'] is bool) invert = m['invert'] as bool;
      if (m['clap'] is bool) clap = m['clap'] as bool;
      if (m['haptic'] is bool) haptic = m['haptic'] as bool;
      if (m['coverEnabled'] is bool) coverEnabled = m['coverEnabled'] as bool;
      final sens = m['sensitivity'];
      if (sens is num && sens.isFinite) {
        sensitivity = sens.toDouble().clamp(.5, 2.0);
      }
    } on Object {
      return;
    }
  }

  Future<void> save() async {
    try {
      await channel.invokeMethod<void>('save', {
        'mode': mode.name,
        'blaster': blaster.name,
        'arena': arena,
        'sound': sound,
        'low': low,
        'mirror': mirror,
        'invert': invert,
        'clap': clap,
        'haptic': haptic,
        'coverEnabled': coverEnabled,
        'sensitivity': sensitivity
      });
    } on Object {
      return;
    }
  }
}
