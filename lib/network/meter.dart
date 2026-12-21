/// Optional development counter. Uses one local monotonic clock throughout.
class PayloadMeter {
  PayloadMeter() {
    watch.start();
  }
  final watch = Stopwatch();
  int incoming = 0,
      outgoing = 0,
      peak = 0,
      second = 0,
      bucket = 0,
      rejected = 0,
      timeouts = 0,
      results = 0;
  final histogram = List.filled(3001, 0);
  final waiting = <(int, int), int>{};
  void bytes(bool sent, int n) {
    final now = watch.elapsed.inSeconds;
    if (second != now) {
      bucket = 0;
      second = now;
    }
    if (sent) {
      outgoing += n;
    } else {
      incoming += n;
    }
    bucket += n;
    if (bucket > peak) peak = bucket;
    expire();
  }

  void expire() {
    final now = watch.elapsedMilliseconds;
    waiting.removeWhere((_, at) {
      if (now - at < 3000) return false;
      timeouts++;
      return true;
    });
  }

  void shot(int match, int seq) {
    expire();
    if (waiting.length >= 32) {
      waiting.remove(waiting.keys.first);
      timeouts++;
    }
    waiting[(match, seq)] = watch.elapsedMilliseconds;
  }

  void confirm(int match, int seq, bool accepted) {
    final at = waiting.remove((match, seq));
    if (at == null) return;
    if (!accepted) {
      rejected++;
      return;
    }
    histogram[(watch.elapsedMilliseconds - at).clamp(0, 3000)]++;
    results++;
  }

  int? get p95 {
    if (results == 0) return null;
    var sum = 0;
    for (var i = 0; i < histogram.length; i++) {
      sum += histogram[i];
      if (sum >= results * .95) return i;
    }
    return null;
  }

  String summary() {
    expire();
    return 'elapsed_ms=${watch.elapsedMilliseconds} in=$incoming out=$outgoing combined_Bps=${((incoming + outgoing) * 1000 / watch.elapsedMilliseconds).toStringAsFixed(1)} peak_Bps=$peak accepted=$results p95_ms=$p95 rejected=$rejected timeouts=$timeouts pending=${waiting.length}';
  }
}
