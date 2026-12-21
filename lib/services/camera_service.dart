import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// Current availability state of the rear AR-Lite camera preview.
enum CameraStatus {
  initializing,
  ready,
  denied,
  unavailable,
}

/// Manages rear camera initialization, permissions, fallback resolution, and
/// lifecycle teardown for low-end Android hardware.
class CameraService {
  CameraService({
    this.check,
    Permission Function()? cameraPermissionProvider,
  }) : _cameraPermissionProvider =
            cameraPermissionProvider ?? (() => Permission.camera);

  final Future<PermissionStatus> Function()? check;
  final Permission Function() _cameraPermissionProvider;

  final ValueNotifier<CameraStatus> statusNotifier =
      ValueNotifier<CameraStatus>(CameraStatus.initializing);

  CameraController? _controller;
  bool _disposed = false;
  bool _paused = false;
  int _initEpoch = 0;

  CameraController? get controller => _controller;
  CameraStatus get status => statusNotifier.value;

  /// Requests permission if needed and initializes the back camera at low
  /// resolution (with medium fallback) and audio disabled.
  Future<void> _pending = Future.value();
  Future<void> initialize() {
    final ticket = ++_initEpoch;
    return _pending = _pending.then((_) async {
      if (ticket == _initEpoch && _controller == null) await _open();
    });
  }

  Future<void> _open() async {
    if (_disposed || _paused) return;
    final int epoch = ++_initEpoch;

    statusNotifier.value = CameraStatus.initializing;

    try {
      final Permission permission = _cameraPermissionProvider();
      PermissionStatus permStatus = await (check?.call() ?? permission.status);
      if (check == null &&
          permStatus.isDenied &&
          !_disposed &&
          epoch == _initEpoch) {
        permStatus = await permission.request();
      }
      if (_disposed || _paused || epoch != _initEpoch) return;

      if (!permStatus.isGranted) {
        statusNotifier.value = CameraStatus.denied;
        return;
      }

      final List<CameraDescription> cameras = await availableCameras();
      if (_disposed || _paused || epoch != _initEpoch) return;

      if (cameras.isEmpty) {
        statusNotifier.value = CameraStatus.unavailable;
        return;
      }

      CameraDescription selected = cameras.first;
      for (final CameraDescription cam in cameras) {
        if (cam.lensDirection == CameraLensDirection.back) {
          selected = cam;
          break;
        }
      }

      final CameraController? initialized = await _tryOpenCamera(
        selected,
        const <ResolutionPreset>[
          ResolutionPreset.low,
          ResolutionPreset.medium,
        ],
        epoch,
      );

      if (_disposed || _paused || epoch != _initEpoch) {
        await initialized?.dispose();
        return;
      }

      if (initialized == null) {
        statusNotifier.value = CameraStatus.unavailable;
        return;
      }

      _controller = initialized;
      statusNotifier.value = CameraStatus.ready;
    } catch (_) {
      if (!_disposed && epoch == _initEpoch) {
        statusNotifier.value = CameraStatus.unavailable;
      }
    }
  }

  Future<CameraController?> _tryOpenCamera(
    CameraDescription description,
    List<ResolutionPreset> presets,
    int epoch,
  ) async {
    for (final ResolutionPreset preset in presets) {
      if (_disposed || _paused || epoch != _initEpoch) return null;
      final CameraController candidate = CameraController(
        description,
        preset,
        enableAudio: false,
      );
      try {
        await candidate.initialize();
        if (_disposed || _paused || epoch != _initEpoch) {
          await candidate.dispose();
          return null;
        }
        return candidate;
      } catch (_) {
        await candidate.dispose();
      }
    }
    return null;
  }

  /// Releases camera hardware immediately when the app backgrounds.
  Future<void> pause() async {
    if (_disposed) return;
    _paused = true;
    statusNotifier.value = CameraStatus.initializing;
    _initEpoch++;
    final CameraController? old = _controller;
    _controller = null;
    if (old != null) {
      await old.dispose();
    }
  }

  /// Re-acquires camera hardware when the app returns to foreground.
  Future<void> resume() async {
    if (_disposed) return;
    _paused = false;
    if (_controller == null) {
      await initialize();
    }
  }

  /// Permanently frees camera resources and status notifier.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _initEpoch++;
    final CameraController? old = _controller;
    _controller = null;
    if (old != null) {
      await old.dispose();
    }
    statusNotifier.dispose();
  }
}
