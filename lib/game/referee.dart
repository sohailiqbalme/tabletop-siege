import 'aim_math.dart';
import 'enemy.dart';
import 'simulation.dart';

class Position implements Target, DynamicEnemyType {
  Position(Enemy e)
      : id = e.id,
        angle = e.angle,
        pitch = e.pitch,
        progress = e.progress,
        modelName = e.modelName;
  @override
  final int id;
  @override
  final double angle, pitch, progress;
  @override
  final String modelName;
  @override
  bool get active => true;
}

typedef Shot = ({int actor, int seq, int tick, double yaw, double pitch});
typedef Result = ({Shot shot, bool accepted, int hit, int damage, int event});

/// Actions received between ticks refer to the last completed tick.
class Referee {
  Referee(this.world, this.reply, this.broadcast) {
    remember();
    world.effect = _effect;
  }
  final Simulation world;
  final void Function(Result) reply;
  final void Function(int, String, int, Enemy?) broadcast;
  final history = List<List<Position>>.generate(7, (_) => []);
  final accepted = List.filled(4, 0),
      seen = List.filled(4, 0),
      last = List.filled(4, -10);
  int event = 0;
  final _pending = <void Function()>[];
  int get pending => _pending.length;
  void remember() {
    history[world.tick % 7] = world.enemies
        .where((e) => e.active)
        .map(Position.new)
        .toList(growable: false);
  }

  void _effect(String effect, int actor, Enemy? e) =>
      broadcast(++event, effect, actor, e);
  bool enqueue(void Function() action) {
    if (_pending.length >= 64) return false;
    _pending.add(action);
    return true;
  }

  void shot(Shot s) {
    final a = s.actor, t = world.tick;
    final fresh = s.seq > seen[a];
    if (fresh) seen[a] = s.seq;
    final ok = !world.ended &&
        fresh &&
        s.tick <= t &&
        t - s.tick <= 6 &&
        t - last[a] >= 10;
    var damage = 0, hit = 0;
    if (ok) {
      accepted[a] = s.seq;
      last[a] = t;
      final old = choose(history[s.tick % 7], s.yaw, s.pitch);
      final e = old == null ? null : world.find(old.id);
      if (e != null) hit = e.id;
      damage = world.resolve(a, e);
    }
    reply((shot: s, accepted: ok, hit: hit, damage: damage, event: event));
  }

  void cancelPending() => _pending.clear();
  void advance() {
    for (final action in _pending) {
      action();
    }
    _pending.clear();
    world.step();
    remember();
  }
}
