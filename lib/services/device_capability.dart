import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Adaptive quality tiers inspired by LightWars Lite architecture.
enum QualityProfile {
  lite,
  standard,
  advanced;

  String get label => switch (this) {
        QualityProfile.lite => 'LITE',
        QualityProfile.standard => 'STANDARD',
        QualityProfile.advanced => 'ADVANCED',
      };

  String get summary => switch (this) {
        QualityProfile.lite => 'Budget mode • Touch/marker safe • Reduced FX',
        QualityProfile.standard => 'Balanced • Sensor fusion • 3D ships',
        QualityProfile.advanced => 'High spec • Full FX • ARCore ready',
      };

  int get targetFps => switch (this) {
        QualityProfile.lite => 30,
        QualityProfile.standard => 45,
        QualityProfile.advanced => 60,
      };
}

/// Snapshot of device hardware capabilities reported by Android.
@immutable
class DeviceCapabilities {
  const DeviceCapabilities({
    required this.manufacturer,
    required this.model,
    required this.sdkInt,
    required this.cpuCores,
    required this.totalRamMb,
    required this.availRamMb,
    required this.lowRamDevice,
    required this.glesVersion,
    required this.hasBackCamera,
    required this.hasGyroscope,
    required this.hasAccelerometer,
    required this.hasMagnetometer,
    required this.hasMicrophone,
    required this.arCoreInstalled,
  });

  final String manufacturer;
  final String model;
  final int sdkInt;
  final int cpuCores;
  final int totalRamMb;
  final int availRamMb;
  final bool lowRamDevice;
  final String glesVersion;
  final bool hasBackCamera;
  final bool hasGyroscope;
  final bool hasAccelerometer;
  final bool hasMagnetometer;
  final bool hasMicrophone;
  final bool arCoreInstalled;

  static const DeviceCapabilities fallback = DeviceCapabilities(
    manufacturer: 'Unknown',
    model: 'Device',
    sdkInt: 0,
    cpuCores: 2,
    totalRamMb: 2048,
    availRamMb: 1024,
    lowRamDevice: true,
    glesVersion: 'unknown',
    hasBackCamera: false,
    hasGyroscope: false,
    hasAccelerometer: false,
    hasMagnetometer: false,
    hasMicrophone: false,
    arCoreInstalled: false,
  );

  /// Pure classification rule matching LightWars Lite compatibility tiers.
  QualityProfile get recommendedProfile => classifyQualityProfile(
        totalRamMb: totalRamMb,
        lowRamDevice: lowRamDevice,
        hasGyroscope: hasGyroscope,
        arCoreInstalled: arCoreInstalled,
      );

  factory DeviceCapabilities.fromMap(Map<String, Object?> map) {
    int readInt(String key, int def) =>
        map[key] is num ? (map[key] as num).toInt() : def;
    bool readBool(String key, bool def) =>
        map[key] is bool ? map[key] as bool : def;
    String readString(String key, String def) =>
        map[key] is String ? map[key] as String : def;

    return DeviceCapabilities(
      manufacturer: readString('manufacturer', 'Unknown'),
      model: readString('model', 'Device'),
      sdkInt: readInt('sdkInt', 0),
      cpuCores: readInt('cpuCores', 2),
      totalRamMb: readInt('totalRamMb', 2048),
      availRamMb: readInt('availRamMb', 1024),
      lowRamDevice: readBool('lowRamDevice', false),
      glesVersion: readString('glesVersion', 'unknown'),
      hasBackCamera: readBool('hasBackCamera', false),
      hasGyroscope: readBool('hasGyroscope', false),
      hasAccelerometer: readBool('hasAccelerometer', false),
      hasMagnetometer: readBool('hasMagnetometer', false),
      hasMicrophone: readBool('hasMicrophone', false),
      arCoreInstalled: readBool('arCoreInstalled', false),
    );
  }
}

/// Pure function selecting `lite`, `standard`, or `advanced` profile.
QualityProfile classifyQualityProfile({
  required int totalRamMb,
  required bool lowRamDevice,
  required bool hasGyroscope,
  required bool arCoreInstalled,
}) {
  if (lowRamDevice || totalRamMb < 3500 || !hasGyroscope) {
    return QualityProfile.lite;
  }
  if (arCoreInstalled && totalRamMb >= 5500) {
    return QualityProfile.advanced;
  }
  return QualityProfile.standard;
}

/// Probes Android hardware once and caches capabilities for diagnostics & tuning.
class DeviceCapabilityManager {
  DeviceCapabilityManager._();
  static final DeviceCapabilityManager instance = DeviceCapabilityManager._();
  static const MethodChannel _channel = MethodChannel('siege/local');

  DeviceCapabilities _current = DeviceCapabilities.fallback;
  bool _loaded = false;

  DeviceCapabilities get current => _current;
  bool get isLoaded => _loaded;
  QualityProfile get profile => _current.recommendedProfile;

  Future<DeviceCapabilities> probe({bool force = false}) async {
    if (_loaded && !force) return _current;
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('deviceInfo');
      if (raw != null) {
        _current = DeviceCapabilities.fromMap(raw);
      }
    } on Object {
      _current = DeviceCapabilities.fallback;
    }
    _loaded = true;
    return _current;
  }
}
