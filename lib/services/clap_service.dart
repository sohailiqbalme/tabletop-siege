import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:noise_meter/noise_meter.dart';
import 'package:permission_handler/permission_handler.dart';

/// High decibel threshold prevents ambient noise or SFX from triggering shield.
const double clapThresholdDb = 85.0;

/// Listens for a loud clap to trigger the one-time-per-round Noise Shield.
///
/// Silently disables itself if microphone permission is denied or unavailable.
class ClapService {
  ClapService({
    this.check,
    Permission Function()? microphonePermissionProvider,
    Stream<NoiseReading> Function()? noiseStreamFactory,
    this.thresholdDb = clapThresholdDb,
  })  : _microphonePermissionProvider =
            microphonePermissionProvider ?? (() => Permission.microphone),
        _noiseStreamFactory = noiseStreamFactory;

  final Future<PermissionStatus> Function()? check;
  final Permission Function() _microphonePermissionProvider;
  final Stream<NoiseReading> Function()? _noiseStreamFactory;
  final double thresholdDb;

  final ValueNotifier<bool> listeningNotifier = ValueNotifier<bool>(false);

  StreamSubscription<NoiseReading>? _subscription;
  VoidCallback? _onClap;
  bool _usedThisRound = false;
  bool _permissionDenied = false;
  bool _paused = false;
  bool _disposed = false;

  bool get isUsed => _usedThisRound;
  bool get isListening => listeningNotifier.value;

  /// Pure threshold evaluator exposed for unit tests.
  static bool shouldTriggerForReading(
    double decibel, {
    double threshold = clapThresholdDb,
  }) {
    return decibel.isFinite && decibel >= threshold;
  }

  /// Starts microphone monitoring if permission is granted and shield unused.
  Future<void> start({required VoidCallback onClap}) async {
    _onClap = onClap;
    if (_disposed || _paused || _usedThisRound || _permissionDenied) return;

    try {
      final Permission permission = _microphonePermissionProvider();
      PermissionStatus status = await (check?.call() ?? permission.status);
      if (check == null && status.isDenied && !_disposed && !_paused) {
        status = await permission.request();
      }
      if (_disposed || _paused || _usedThisRound) return;

      if (!status.isGranted) {
        _permissionDenied = true;
        listeningNotifier.value = false;
        return;
      }

      _startStream();
    } catch (_) {
      _permissionDenied = true;
      if (!_disposed) {
        listeningNotifier.value = false;
      }
    }
  }

  void _startStream() {
    _cancelSubscription();
    if (_disposed || _paused || _usedThisRound || _permissionDenied) return;

    try {
      final Stream<NoiseReading> stream =
          _noiseStreamFactory?.call() ?? NoiseMeter().noise;
      _subscription = stream.listen(
        (NoiseReading reading) {
          if (_usedThisRound || _paused || _disposed) return;
          if (shouldTriggerForReading(
            reading.maxDecibel,
            threshold: thresholdDb,
          )) {
            markUsed();
            _onClap?.call();
          }
        },
        onError: (Object _) {
          _cancelSubscription();
        },
        cancelOnError: true,
      );
      listeningNotifier.value = true;
    } catch (_) {
      _permissionDenied = true;
      listeningNotifier.value = false;
    }
  }

  /// Marks the shield used for the current round and stops mic capture.
  void markUsed() {
    _usedThisRound = true;
    _cancelSubscription();
  }

  /// Re-arms clap detection for a newly started round.
  Future<void> resetForNewRound() async {
    _usedThisRound = false;
    final VoidCallback? cb = _onClap;
    if (cb != null && !_paused && !_disposed && !_permissionDenied) {
      await start(onClap: cb);
    }
  }

  /// Stops microphone capture while the app is paused or inactive.
  void pause() {
    _paused = true;
    _cancelSubscription();
  }

  /// Restarts microphone capture on resume if shield is still available.
  void resume() {
    if (_disposed) return;
    _paused = false;
    if (!_usedThisRound && !_permissionDenied && _onClap != null) {
      start(onClap: _onClap!);
    }
  }

  void _cancelSubscription() {
    _subscription?.cancel();
    _subscription = null;
    if (!_disposed) {
      listeningNotifier.value = false;
    }
  }

  /// Releases microphone subscription and notifier.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _onClap = null;
    _cancelSubscription();
    listeningNotifier.dispose();
  }
}
