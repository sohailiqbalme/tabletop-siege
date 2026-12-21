import 'dart:ui' show FramePhase;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

class _Distribution {
  // Tenth-millisecond bins through 500 ms. Worst case always retains full precision.
  final bins = List.filled(5001, 0);
  int count = 0, maximum = 0, sum = 0;
  void add(int micros) {
    count++;
    sum += micros;
    if (micros > maximum) maximum = micros;
    bins[((micros + 99) ~/ 100).clamp(0, 5000)]++;
  }

  String report() {
    var n = 0;
    for (var i = 0; i < bins.length; i++) {
      n += bins[i];
      if (n >= count * .95) {
        return 'p95_ms=${i == 5000 ? ">=500" : i / 10} max_ms=${maximum / 1000}';
      }
    }
    return 'empty';
  }
}

/// Only constructed in profile builds. Wall time and background gaps are excluded.
class CombatProfile {
  final interval = _Distribution(),
      build = _Distribution(),
      raster = _Distribution();
  final warmup = Stopwatch();
  int? previous;
  bool active = false;
  void setActive(bool value) {
    if (!kProfileMode || active == value) return;
    active = value;
    previous = null;
    if (value) {
      warmup
        ..reset()
        ..start();
      SchedulerBinding.instance.addTimingsCallback(_collect);
    } else {
      SchedulerBinding.instance.removeTimingsCallback(_collect);
      warmup.stop();
    }
  }

  void _collect(List<FrameTiming> frames) {
    if (!active || warmup.elapsedMilliseconds < 3000) return;
    for (final frame in frames) {
      final t = frame.timestampInMicroseconds(FramePhase.vsyncStart);
      if (previous != null && t > previous!) interval.add(t - previous!);
      previous = t;
      build.add(frame.buildDuration.inMicroseconds);
      raster.add(frame.rasterDuration.inMicroseconds);
    }
  }

  void finish() {
    setActive(false);
    if (!kProfileMode || interval.count == 0) return;
    debugPrint(
        'Siege frames=${interval.count} combat_us=${interval.sum} fps=${(interval.count * 1e6 / interval.sum).toStringAsFixed(2)} interval ${interval.report()} build ${build.report()} raster ${raster.report()}');
  }
}
