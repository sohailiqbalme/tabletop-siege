import 'dart:math' as math;
import 'dart:ui';

import 'package:flame/components.dart';
import 'package:flame/flame.dart';
import 'package:flame/game.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../services/aim_service.dart';
import '../services/settings.dart';
import '../services/sound_engine.dart';
import 'blaster.dart';
import 'cover.dart';
import 'enemy.dart';
import 'ship_renderer.dart';
import 'simulation.dart';
import 'wave_manager.dart';
import 'weapon_controller.dart';

/// Immutable outcome emitted when a match ends in victory or defeat.
@immutable
class GameResult {
  const GameResult({
    required this.victory,
    required this.score,
    required this.waveReached,
    required this.enemiesDefeated,
  });

  final bool victory;
  final int score;
  final int waveReached;
  final int enemiesDefeated;
}

/// Snapshot of discrete HUD fields emitted only when values change.
@immutable
class GameHudState {
  const GameHudState({
    required this.score,
    required this.baseHealth,
    required this.wave,
    required this.totalWaves,
    required this.shieldUsed,
    required this.shieldActive,
    required this.shieldSecondsLeft,
  });

  final int score;
  final int baseHealth;
  final int wave;
  final int totalWaves;
  final bool shieldUsed;
  final bool shieldActive;
  final int shieldSecondsLeft;

  static const GameHudState initial = GameHudState(
    score: 0,
    baseHealth: SiegeGame.initialBaseHealth,
    wave: 1,
    totalWaves: WaveManager.totalWaves,
    shieldUsed: false,
    shieldActive: false,
    shieldSecondsLeft: 0,
  );

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is GameHudState &&
            other.score == score &&
            other.baseHealth == baseHealth &&
            other.wave == wave &&
            other.totalWaves == totalWaves &&
            other.shieldUsed == shieldUsed &&
            other.shieldActive == shieldActive &&
            other.shieldSecondsLeft == shieldSecondsLeft);
  }

  @override
  int get hashCode => Object.hash(
        score,
        baseHealth,
        wave,
        totalWaves,
        shieldUsed,
        shieldActive,
        shieldSecondsLeft,
      );
}

class _ExplosionSlot {
  bool active = false;
  double x = 0.0;
  double y = 0.0;
  double age = 0.0;
  double duration = 0.36;
  double baseSize = 96.0;

  void reset({
    required double x,
    required double y,
    required double baseSize,
    double duration = 0.36,
  }) {
    active = true;
    this.x = x;
    this.y = y;
    age = 0.0;
    this.duration = duration;
    this.baseSize = baseSize;
  }

  bool update(double dt) {
    if (!active) return false;
    age += dt;
    if (age >= duration) {
      active = false;
      return false;
    }
    return true;
  }
}

class _TracerSlot {
  bool active = false;
  double x1 = 0.0, y1 = 0.0, x2 = 0.0, y2 = 0.0;
  double age = 0.0, duration = 0.14, width = 2.5;
  Color color = const Color(0xFF34FFA0);

  void reset({
    required double x1,
    required double y1,
    required double x2,
    required double y2,
    required Color color,
    required double width,
    double duration = 0.14,
  }) {
    active = true;
    this.x1 = x1;
    this.y1 = y1;
    this.x2 = x2;
    this.y2 = y2;
    this.color = color;
    this.width = width;
    this.duration = duration;
    age = 0.0;
  }

  void update(double dt) {
    if (!active) return;
    age += dt;
    if (age >= duration) active = false;
  }
}

class _EnemyBoltSlot {
  bool active = false;
  double startX = 0.0, startY = 0.0, endX = 0.0, endY = 0.0;
  double age = 0.0, duration = 0.42, radius = 6.0;
  Color color = const Color(0xFFFF4D2E);

  void reset({
    required double startX,
    required double startY,
    required double endX,
    required double endY,
    required Color color,
    required double radius,
    double duration = 0.42,
  }) {
    active = true;
    this.startX = startX;
    this.startY = startY;
    this.endX = endX;
    this.endY = endY;
    this.color = color;
    this.radius = radius;
    this.duration = duration;
    age = 0.0;
  }

  void update(double dt) {
    if (!active) return;
    age += dt;
    if (age >= duration) active = false;
  }
}

class _SparkSlot {
  bool active = false;
  double x = 0.0, y = 0.0, vx = 0.0, vy = 0.0;
  double age = 0.0, duration = 0.24;
  Color color = const Color(0xFFFACC15);

  void reset({
    required double x,
    required double y,
    required double vx,
    required double vy,
    required Color color,
    double duration = 0.24,
  }) {
    active = true;
    this.x = x;
    this.y = y;
    this.vx = vx;
    this.vy = vy;
    this.color = color;
    this.duration = duration;
    age = 0.0;
  }

  void update(double dt) {
    if (!active) return;
    age += dt;
    x += vx * dt;
    y += vy * dt;
    if (age >= duration) active = false;
  }
}

/// Core transparent AR-Lite Flame engine for Tabletop Siege.
///
/// Pre-allocates enemy/explosion/tracer/bolt/spark pools and scratch draw
/// objects so `update` and `render` perform zero heap allocations during play.
class SiegeGame extends FlameGame {
  SiegeGame(
    this.aimService,
    this.arena, {
    this.interpolate,
    WeaponController? weapon,
    SoundEngine? soundEngine,
  })  : weapon = weapon ?? WeaponController(initial: Settings.current.blaster),
        sound = soundEngine ?? SoundEngine();

  final Arena arena;
  final void Function()? interpolate;
  final WeaponController weapon;
  final SoundEngine sound;
  static const int initialBaseHealth = 100;
  static const double shieldDurationSeconds = 4.0;
  static const int _explosionPoolSize = 8;
  static const int _tracerPoolSize = 12;
  static const int _boltPoolSize = 8;
  static const int _sparkPoolSize = 24;

  static const List<String> _imageAssets = <String>[
    'crosshair.png',
    'explosion.png',
  ];

  final AimService aimService;
  List<Enemy> get _enemyPool => arena.enemies;
  final List<_ExplosionSlot> _explosionPool = List<_ExplosionSlot>.generate(
    _explosionPoolSize,
    (_) => _ExplosionSlot(),
    growable: false,
  );
  final List<_TracerSlot> _tracerPool = List<_TracerSlot>.generate(
    _tracerPoolSize,
    (_) => _TracerSlot(),
    growable: false,
  );
  final List<_EnemyBoltSlot> _boltPool = List<_EnemyBoltSlot>.generate(
    _boltPoolSize,
    (_) => _EnemyBoltSlot(),
    growable: false,
  );
  final List<_SparkSlot> _sparkPool = List<_SparkSlot>.generate(
    _sparkPoolSize,
    (_) => _SparkSlot(),
    growable: false,
  );
  final List<int> _drawOrder = List<int>.generate(
    WaveManager.maxActiveEnemies,
    (int i) => i,
    growable: false,
  );

  // Pre-allocated scratch paints & geometry.
  final Paint _explosionPaint = Paint()..filterQuality = FilterQuality.low;
  final Paint _crosshairPaint = Paint()..filterQuality = FilterQuality.low;
  final Paint _lockPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.0
    ..color = const Color(0xEEFF5252);
  final Paint _muzzlePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4.0
    ..color = const Color(0xCCFFE066);
  final Paint _tracerPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  final Paint _reloadArcPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4.0
    ..strokeCap = StrokeCap.round
    ..color = const Color(0xFFFACC15);
  final Paint _hpBgPaint = Paint()..color = const Color(0xCC111827);
  final Paint _hpFillPaint = Paint()..color = const Color(0xFF4ADE80);
  final Paint _hpLowPaint = Paint()..color = const Color(0xFFEF4444);
  final Paint _arrowFillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _arrowOutlinePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0
    ..color = const Color(0xE60F172A);
  final Paint _damageVignettePaint = Paint()..style = PaintingStyle.fill;
  final Paint _shieldBorderPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 10.0
    ..color = const Color(0xAA38BDF8);
  final Paint _shieldTintPaint = Paint()..color = const Color(0x2238BDF8);
  final _shape = Path();
  final _icon = Paint();
  static const colors = [
    Color(0xff69f0ae),
    Color(0xffffc107),
    Color(0xff40c4ff),
    Color(0xffff80ab)
  ];
  final Path _arrowPath = Path();

  Sprite? _crosshairSprite;
  Sprite? _explosionSprite;

  final ShipRenderer _shipRenderer = ShipRenderer();
  static const CoverManager _coverManager = CoverManager();
  int _lastWarningTick = -1000;
  int _lastEnemyAudioSyncMs = 0;
  double _prevAimAngle = 0.0;
  bool _assetsLoaded = false, _closed = false;
  double _muzzleFlashTimer = 0.0;
  double _damageFlashTimer = 0.0;
  double _pulseTime = 0.0;
  double _enemyMuzzleFlashTimer = 0.0;
  double _enemyMuzzleX = 0.0, _enemyMuzzleY = 0.0;
  final math.Random _fxRng = math.Random(1337);

  @override
  Color backgroundColor() => const Color(0x00000000);

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    await Flame.images.loadAll(_imageAssets);
    _crosshairSprite = Sprite(Flame.images.fromCache('crosshair.png'));
    _explosionSprite = Sprite(Flame.images.fromCache('explosion.png'));
    _prevAimAngle = aimService.myAngle;
    _assetsLoaded = true;
    sound.preload();
  }

  void _syncContinuousAudio(int nowMs) {
    if (_closed || nowMs - _lastEnemyAudioSyncMs < 180) return;
    _lastEnemyAudioSyncMs = nowMs;
    bool hasAir = false;
    bool hasTank = false;
    double airMax = 0.0;
    double tankMax = 0.0;
    for (final e in _enemyPool) {
      if (!e.active) continue;
      if (e.type == EnemyType.tank) {
        hasTank = true;
        if (e.progress > tankMax) tankMax = e.progress;
      } else {
        hasAir = true;
        if (e.progress > airMax) airMax = e.progress;
      }
    }
    sound.updateAmbient(active: !arena.ended);
    sound.updateEnemyMovementLoops(
      hasAirShips: !arena.ended && hasAir,
      hasTanks: !arena.ended && hasTank,
      closestAirProgress: airMax,
      closestTankProgress: tankMax,
    );
  }

  @override
  void update(double dt) {
    super.update(dt);
    interpolate?.call();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _pulseTime += dt;
    _muzzleFlashTimer = math.max(0, _muzzleFlashTimer - dt);
    _damageFlashTimer = math.max(0, _damageFlashTimer - dt);
    _enemyMuzzleFlashTimer = math.max(0, _enemyMuzzleFlashTimer - dt);

    // Track brisk aiming turns for subtle tactical footsteps.
    final aimDelta = normalizeAngleDiff(aimService.myAngle, _prevAimAngle);
    _prevAimAngle = aimService.myAngle;
    if (!arena.ended) {
      sound.accumulateAimMovement(aimDelta, nowMs);
    }

    // Complete reloads & decay weapon recoil smoothly.
    if (weapon.tick(dt, nowMs)) {
      sound.playSfx('siege/select.wav', volume: 0.65);
    }

    for (final s in _explosionPool) {
      if (s.active) s.update(dt);
    }
    for (final t in _tracerPool) {
      if (t.active) t.update(dt);
    }
    for (final b in _boltPool) {
      if (b.active) b.update(dt);
    }
    for (final sp in _sparkPool) {
      if (sp.active) sp.update(dt);
    }

    _syncContinuousAudio(nowMs);
    final c = arena.carrier;
    if (c != null &&
        c.pulse - arena.tick <= 60 &&
        c.pulse - arena.tick > 0 &&
        arena.tick - _lastWarningTick >= 90) {
      _lastWarningTick = arena.tick;
      sound.playSfx('siege/warning.wav', volume: 0.6);
    }
  }

  void muzzle({BlasterType? blaster}) {
    final gun = blaster ?? weapon.blaster;
    _muzzleFlashTimer = gun.muzzleDuration;
    sound.playWeaponFire(gun);
    if (Settings.current.haptic) {
      HapticFeedback.selectionClick();
    }
    // Spawn gun-specific bullet tracer streaks from bottom weapon origin -> crosshair.
    final double w = size.x;
    final double h = size.y;
    if (w > 0 && h > 0) {
      final startX = w * 0.56;
      final startY = h * 0.92;
      final baseEndX = w * 0.5;
      final baseEndY = h * 0.5;
      final gunColor = Color(gun.colorArgb);
      final count = gun.pelletCount;
      final spreadPx = gun.spreadDegrees * 4.5;
      for (int i = 0; i < count; i++) {
        final offsetX = count == 1
            ? (_fxRng.nextDouble() - 0.5) * spreadPx
            : ((i / (count - 1)) - 0.5) * spreadPx * 1.8 +
                (_fxRng.nextDouble() - 0.5) * 10.0;
        final offsetY = count == 1
            ? (_fxRng.nextDouble() - 0.5) * spreadPx
            : (_fxRng.nextDouble() - 0.5) * spreadPx * 0.8;
        _spawnTracer(
          x1: startX,
          y1: startY,
          x2: baseEndX + offsetX,
          y2: baseEndY + offsetY,
          color: gunColor,
          width: gun.tracerWidth,
          duration: gun == BlasterType.sniper ? 0.24 : 0.12,
        );
      }
    }
  }

  void feedback(String effect, double angle, double pitch) {
    if (_closed) return;
    final x = projectAngleToScreenX(
        normalizeAngleDiff(angle, aimService.myAngle), size.x);
    final y = projectY(pitch - aimService.pitch, size.x, size.y);
    final visible = x.isFinite && y.isFinite;

    if (effect == 'impact') _damageFlashTimer = .25;
    if (effect == 'kill' && visible) {
      _spawnExplosion(x, y, size.x * .30);
      _spawnSparks(x, y, const Color(0xFFFFA329), count: 8);
    } else if ((effect == 'hit' || effect == 'armor' || effect == 'break') &&
        visible) {
      _spawnSparks(
        x,
        y,
        effect == 'armor' ? const Color(0xFF38BDF8) : const Color(0xFFFACC15),
        count: effect == 'break' ? 10 : 5,
      );
    }

    if (Settings.current.haptic &&
        (effect == 'kill' || effect == 'impact' || effect == 'break')) {
      HapticFeedback.lightImpact();
    }

    switch (effect) {
      case 'wave_start':
        sound.playWaveStart();
      case 'enemy_fire_drone':
        sound.playEnemyFire(EnemyType.drone);
        _spawnEnemyShot(x, y, const Color(0xFFFF5252), 5.0);
      case 'enemy_fire_tank':
        sound.playEnemyFire(EnemyType.tank);
        _spawnEnemyShot(x, y, const Color(0xFFFACC15), 8.5);
      case 'enemy_fire_carrier':
        sound.playEnemyFire(EnemyType.carrier);
        _spawnEnemyShot(x, y, const Color(0xFFE879F9), 11.0);
      case 'armor':
        sound.playImpact(armor: true);
      case 'break':
        sound.playSfx('siege/blast.wav', volume: 0.85);
        sound.playImpact(armor: false);
      case 'kill':
        sound.playEnemyDeath();
      case 'impact':
        sound.playPlayerHurt();
        sound.playSfx('enemy_attack.wav', volume: 0.70);
      case 'shield':
        sound.playShield();
      case 'end':
        if (arena.hp > 0) {
          sound.playVictory();
        } else {
          sound.playPlayerDeath();
          sound.playDefeat();
        }
      default:
        sound.playImpact(armor: false);
    }
  }

  void _spawnEnemyShot(double x, double y, Color color, double radius) {
    if (size.x <= 0 || size.y <= 0) return;
    final sx = x.isFinite ? x.clamp(-20.0, size.x + 20.0) : size.x * 0.5;
    final sy = y.isFinite ? y.clamp(-20.0, size.y + 20.0) : size.y * 0.35;
    _enemyMuzzleX = sx;
    _enemyMuzzleY = sy;
    _enemyMuzzleFlashTimer = 0.16;
    for (int i = 0; i < _boltPool.length; i++) {
      if (!_boltPool[i].active) {
        _boltPool[i].reset(
          startX: sx,
          startY: sy,
          endX: size.x * 0.5 + (_fxRng.nextDouble() - 0.5) * 80.0,
          endY: size.y * 0.96,
          color: color,
          radius: radius,
        );
        return;
      }
    }
    _boltPool[0].reset(
      startX: sx,
      startY: sy,
      endX: size.x * 0.5,
      endY: size.y * 0.96,
      color: color,
      radius: radius,
    );
  }

  void _spawnTracer({
    required double x1,
    required double y1,
    required double x2,
    required double y2,
    required Color color,
    required double width,
    required double duration,
  }) {
    for (int i = 0; i < _tracerPool.length; i++) {
      if (!_tracerPool[i].active) {
        _tracerPool[i].reset(
          x1: x1,
          y1: y1,
          x2: x2,
          y2: y2,
          color: color,
          width: width,
          duration: duration,
        );
        return;
      }
    }
    _tracerPool[0].reset(
      x1: x1,
      y1: y1,
      x2: x2,
      y2: y2,
      color: color,
      width: width,
      duration: duration,
    );
  }

  void _spawnSparks(double x, double y, Color color, {int count = 6}) {
    int spawned = 0;
    for (int i = 0; i < _sparkPool.length && spawned < count; i++) {
      if (!_sparkPool[i].active) {
        final ang = _fxRng.nextDouble() * math.pi * 2;
        final spd = 90.0 + _fxRng.nextDouble() * 190.0;
        _sparkPool[i].reset(
          x: x,
          y: y,
          vx: math.cos(ang) * spd,
          vy: math.sin(ang) * spd,
          color: color,
        );
        spawned++;
      }
    }
  }

  void _spawnExplosion(double x, double y, double baseSize) {
    for (int i = 0; i < _explosionPool.length; i++) {
      if (!_explosionPool[i].active) {
        _explosionPool[i].reset(x: x, y: y, baseSize: baseSize);
        return;
      }
    }
    // Reuse oldest slot when pool is full.
    int oldest = 0;
    for (int i = 1; i < _explosionPool.length; i++) {
      if (_explosionPool[i].age > _explosionPool[oldest].age) {
        oldest = i;
      }
    }
    _explosionPool[oldest].reset(x: x, y: y, baseSize: baseSize);
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    if (!_assetsLoaded) return;

    final double w = size.x;
    final double h = size.y;
    if (w <= 0 || h <= 0) return;

    final double myAngle = aimService.myAngle;

    // 1. Active shield overlay (lightweight flat tint + border, zero blur).
    if (arena.protected) {
      canvas.drawRect(Rect.fromLTWH(0, 0, w, h), _shieldTintPaint);
      canvas.drawRect(Rect.fromLTWH(5, 5, w - 10, h - 10), _shieldBorderPaint);
    }

    // 2. Sort active indices far-to-near (insertion sort, zero allocations).
    int activeLen = 0;
    for (int i = 0; i < _enemyPool.length; i++) {
      if (_enemyPool[i].active) {
        _drawOrder[activeLen++] = i;
      }
    }
    for (int i = 1; i < activeLen; i++) {
      final int key = _drawOrder[i];
      final double keyProgress = _enemyPool[key].progress;
      int j = i - 1;
      while (j >= 0 && _enemyPool[_drawOrder[j]].progress > keyProgress) {
        _drawOrder[j + 1] = _drawOrder[j];
        j--;
      }
      _drawOrder[j + 1] = key;
    }

    Enemy? urgent;
    var soonest = double.infinity;
    final stripY = math.min(h * .27, 128.0);
    canvas.drawRect(Rect.fromLTWH(16, stripY - 2, w - 32, 4), _hpBgPaint);
    for (final e in _enemyPool) {
      if (!e.active) continue;
      final d = normalizeAngleDiff(e.angle, myAngle);
      final visible = d.abs() <= 30 &&
          (e.pitch - aimService.pitch).abs() <= verticalFov(w, h) / 2;
      final eta = e.type == EnemyType.carrier
          ? (e.pulse - arena.tick).toDouble()
          : (1 - e.progress) *
              (e.flight > 0 ? e.flight : e.travelDuration * 30);
      if (!visible && eta < soonest) {
        soonest = eta;
        urgent = e;
      }
      final x = w / 2 + d / 360 * (w - 36);
      _symbol(canvas, e, x, stripY, visible ? 4 : 7);
      for (var i = 0; i < 4; i++) {
        if (arena.marks[i] == e.id) {
          _icon.color = colors[i];
          canvas.drawCircle(Offset(x, stripY + 12), 4, _icon);
        }
      }
    }
    // 2.5. Draw registered physical cover barriers when enabled (Level 2 occlusion).
    if (Settings.current.coverEnabled) {
      for (final obstacle in _coverManager.obstacles) {
        final double diff = normalizeAngleDiff(obstacle.yawDegrees, myAngle);
        final double cx = projectAngleToScreenX(diff, w);
        final double cy =
            projectY(obstacle.pitchDegrees - aimService.pitch, w, h);
        if (!cx.isFinite || !cy.isFinite) continue;
        final double scale = focal(w) / (10.0 - 7.0 * obstacle.progress);
        final double bw = obstacle.width * scale;
        final double bh = obstacle.height * scale;
        final Rect r = Rect.fromCenter(
            center: Offset(cx, cy), width: bw, height: bh);
        canvas.drawRect(r, _shieldTintPaint);
        _lockPaint.color = const Color(0xAA38BDF8);
        canvas.drawRect(r, _lockPaint);
      }
      _lockPaint.color = const Color(0xEEFF5252);
    }

    // 3. Draw 3D starships (exact model geometry matching raycast hitboxes) and edge indicators.
    final locked = choose(_enemyPool, myAngle, aimService.pitch);
    for (int k = 0; k < activeLen; k++) {
      final Enemy enemy = _enemyPool[_drawOrder[k]];
      final double diff = enemy.angleDiffFrom(myAngle);
      final double ey = projectY(enemy.pitch - aimService.pitch, w, h);

      final (double, double, double)? projected = _shipRenderer.drawShip(
          canvas, enemy, myAngle, aimService.pitch, w, h, _pulseTime);
      final bool centerVisible = projected != null &&
          projected.$1 >= 0 &&
          projected.$1 <= w &&
          projected.$2 >= 0 &&
          projected.$2 <= h;

      if (!centerVisible) {
        if (identical(enemy, urgent)) {
          if (diff.abs() <= 30) {
            canvas.save();
            canvas.translate(w / 2, ey < 0 ? h * .32 : h * .67);
            canvas.rotate(ey < 0 ? math.pi / 2 : -math.pi / 2);
            canvas.translate(-12, 0);
            _drawEdgeArrow(canvas, w, 0, true, enemy);
            canvas.restore();
          } else {
            _drawEdgeArrow(
                canvas, w, ey.clamp(h * .29, h * .67), diff < 0, enemy);
          }
        }
        if (projected == null) continue;
      }

      final (double ex, double sy, double spriteSize) = projected;
      _symbol(canvas, enemy, ex, sy - spriteSize * .52 - 12, 7);
      for (var i = 0; i < 4; i++) {
        if (arena.marks[i] == enemy.id || enemy.first == i) {
          _icon.color = colors[i];
          final center = Offset(ex + (i - 1.5) * 12, sy + spriteSize * .52);
          canvas.drawCircle(center, 6, _icon);
          canvas.drawCircle(center, 6, _arrowOutlinePaint);
        }
      }
      if (enemy.armored) {
        _armor(canvas, ex, sy + spriteSize * .40, enemy.segments);
      }
      // Show HP bar above every bot so each hit's damage is visible.
      _drawHealthBar(canvas, ex, sy - spriteSize * 0.46,
          (spriteSize * 0.68).clamp(34.0, 120.0), enemy);
    }

    // 4. Draw pooled explosion bursts, tracers, enemy bolts, and impact sparks.
    for (int i = 0; i < _tracerPool.length; i++) {
      final t = _tracerPool[i];
      if (!t.active) continue;
      final p = (t.age / t.duration).clamp(0.0, 1.0);
      final alpha = ((1.0 - p) * 235).round().clamp(0, 255);
      _tracerPaint
        ..strokeWidth = t.width * (1.0 - p * 0.45)
        ..color = t.color.withAlpha(alpha);
      canvas.drawLine(Offset(t.x1, t.y1), Offset(t.x2, t.y2), _tracerPaint);
    }

    if (_enemyMuzzleFlashTimer > 0.0 && !Settings.current.reducedFlash) {
      final p = (_enemyMuzzleFlashTimer / 0.16).clamp(0.0, 1.0);
      _icon.color = Color.fromARGB((p * 200).round().clamp(0, 200), 255, 82, 82);
      canvas.drawCircle(Offset(_enemyMuzzleX, _enemyMuzzleY), 10 + (1 - p) * 18, _icon);
    }

    for (int i = 0; i < _boltPool.length; i++) {
      final b = _boltPool[i];
      if (!b.active) continue;
      final t = (b.age / b.duration).clamp(0.0, 1.0);
      final bx = b.startX + (b.endX - b.startX) * t;
      final by = b.startY + (b.endY - b.startY) * t;
      final prevT = math.max(0.0, t - 0.14);
      final px = b.startX + (b.endX - b.startX) * prevT;
      final py = b.startY + (b.endY - b.startY) * prevT;
      _tracerPaint
        ..strokeWidth = b.radius * (0.7 + t * 0.9)
        ..color = b.color;
      canvas.drawLine(Offset(px, py), Offset(bx, by), _tracerPaint);
      _icon.color = const Color(0xFFFFFFFF);
      canvas.drawCircle(Offset(bx, by), b.radius * 0.45, _icon);
    }

    for (int i = 0; i < _sparkPool.length; i++) {
      final sp = _sparkPool[i];
      if (!sp.active) continue;
      final p = (sp.age / sp.duration).clamp(0.0, 1.0);
      _icon.color = sp.color.withAlpha(((1.0 - p) * 255).round().clamp(0, 255));
      canvas.drawCircle(Offset(sp.x, sp.y), 2.5 + (1.0 - p) * 2.5, _icon);
    }

    final Sprite? expSprite = _explosionSprite;
    if (expSprite != null) {
      for (int i = 0; i < _explosionPool.length; i++) {
        final _ExplosionSlot slot = _explosionPool[i];
        if (!slot.active) continue;
        final double t = Settings.current.low
            ? (slot.age / slot.duration * 5).floor() / 5
            : slot.age / slot.duration;
        final double drawSize = slot.baseSize * (0.55 + t * 0.85);
        final double half = drawSize * 0.5;
        final int alpha = ((1.0 - t) * 255.0).round().clamp(0, 255);
        _explosionPaint.color = Color.fromARGB(alpha, 255, 255, 255);
        expSprite.renderRect(
          canvas,
          Rect.fromLTWH(slot.x - half, slot.y - half, drawSize, drawSize),
          overridePaint: _explosionPaint,
        );
      }
    }

    // 5. Center crosshair, recoil kick, gun-colored muzzle flash, and reload arc.
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final double cx = w * 0.5;
    final double cy = h * .5 - weapon.recoilPixels * 0.55;
    if (locked != null && locked.armored) {
      _armor(canvas, cx, cy + 42, locked.segments);
    }
    final double reticleSize = math.min(w, h) * (locked == null ? .22 : .17);
    if (_muzzleFlashTimer > 0.0 && !Settings.current.reducedFlash) {
      final frac = (_muzzleFlashTimer / math.max(0.01, weapon.blaster.muzzleDuration))
          .clamp(0.0, 1.0);
      final double expand = (1.0 - frac) * (14.0 + weapon.blaster.recoilKick);
      _muzzlePaint.color = Color(weapon.blaster.colorArgb)
          .withAlpha((frac * 215).round().clamp(0, 215));
      canvas.drawCircle(
        Offset(cx, cy),
        reticleSize * 0.30 + expand,
        _muzzlePaint,
      );
    }
    if (weapon.reloading) {
      final prog = weapon.reloadProgress(nowMs);
      final rect = Rect.fromCircle(
        center: Offset(cx, cy),
        radius: reticleSize * 0.48,
      );
      canvas.drawArc(
          rect, -math.pi / 2, prog * math.pi * 2, false, _reloadArcPaint);
    }
    if (locked != null) {
      _lockPaint.color = Color(weapon.blaster.colorArgb);
      canvas.drawCircle(Offset(cx, cy), reticleSize * 0.44, _lockPaint);
      _lockPaint.color = const Color(0xEEFF5252);
    }
    final Sprite? ch = _crosshairSprite;
    if (ch != null) {
      final double half = reticleSize * 0.5;
      ch.renderRect(
        canvas,
        Rect.fromLTWH(cx - half, cy - half, reticleSize, reticleSize),
        overridePaint: _crosshairPaint,
      );
    }

    // 6. Brief red edge flash when base takes damage.
    if (_damageFlashTimer > 0.0) {
      final int alpha =
          ((_damageFlashTimer / 0.25) * 110.0).round().clamp(0, 110);
      _damageVignettePaint.color = Color.fromARGB(alpha, 239, 68, 68);
      canvas.drawRect(Rect.fromLTWH(0, 0, w, h), _damageVignettePaint);
    }
  }

  void _armor(Canvas c, double x, double y, int count) {
    for (var i = 0; i < 4; i++) {
      final r = Rect.fromLTWH(x - 21 + i * 11, y, 9, 5);
      _icon.color =
          i < count ? const Color(0xff82e5ff) : const Color(0xff334155);
      c.drawRect(r, _icon);
      c.drawRect(r, _arrowOutlinePaint);
    }
  }

  void _symbol(Canvas c, Enemy e, double x, double y, double r) {
    _shape.reset();
    switch (e.type) {
      case EnemyType.carrier:
        _icon.color = e.pulse - arena.tick <= 60
            ? const Color(0xffff293a)
            : const Color(0xffff83ff);
        _shape
          ..moveTo(x, y - r)
          ..lineTo(x + r, y)
          ..lineTo(x, y + r)
          ..lineTo(x - r, y)
          ..close();
      case EnemyType.tank:
        _icon.color = const Color(0xffbafa58);
        _shape.addRect(
            Rect.fromCenter(center: Offset(x, y), width: r * 2, height: r * 2));
      case EnemyType.drone:
      case EnemyType.interceptor:
        _icon.color = e.type == EnemyType.drone
            ? const Color(0xffffa329)
            : e.progress >= 5 / 6 && (_pulseTime * 8).floor().isEven
                ? const Color(0xffffffff)
                : const Color(0xffff4f5a);
        _shape
          ..moveTo(x, y - r)
          ..lineTo(x + r, y + r)
          ..lineTo(x - r, y + r)
          ..close();
    }
    c.drawPath(_shape, _icon);
    c.drawPath(_shape, _arrowOutlinePaint);
  }

  void _drawHealthBar(
    Canvas canvas,
    double cx,
    double topY,
    double width,
    Enemy enemy,
  ) {
    const double height = 7.0;
    final double left = cx - width * 0.5;
    canvas.drawRect(
        Rect.fromLTWH(left - 1, topY - 1, width + 2, height + 2), _hpBgPaint);
    final double ratio = (enemy.hp / enemy.maxHp).clamp(0.0, 1.0);
    canvas.drawRect(
      Rect.fromLTWH(left, topY, width * ratio, height),
      ratio <= 0.35 ? _hpLowPaint : _hpFillPaint,
    );
  }

  void _drawEdgeArrow(
    Canvas canvas,
    double screenWidth,
    double y,
    bool isLeft,
    Enemy enemy,
  ) {
    final double pulse = Settings.current.low
        ? 1
        : 0.72 + 0.28 * math.sin(_pulseTime * 7.0 + enemy.angle);
    final int alpha = (pulse * 240.0).round().clamp(120, 255);
    _arrowFillPaint.color = enemy.type == EnemyType.tank
        ? Color.fromARGB(alpha, 132, 204, 22)
        : Color.fromARGB(alpha, 255, 115, 22);

    const double pad = 12.0;
    const double sizeHalf = 14.0;
    const double depth = 22.0;

    _arrowPath.reset();
    if (isLeft) {
      _arrowPath
        ..moveTo(pad, y)
        ..lineTo(pad + depth, y - sizeHalf)
        ..lineTo(pad + depth, y + sizeHalf)
        ..close();
    } else {
      final double edge = screenWidth - pad;
      _arrowPath
        ..moveTo(edge, y)
        ..lineTo(edge - depth, y - sizeHalf)
        ..lineTo(edge - depth, y + sizeHalf)
        ..close();
    }

    canvas.drawPath(_arrowPath, _arrowFillPaint);
    canvas.drawPath(_arrowPath, _arrowOutlinePaint);
  }

  void pauseAudio() {
    sound.pauseLoops();
  }

  void resumeAudio() {
    sound.resumeLoops();
  }

  void closeSounds() {
    _closed = true;
    sound.dispose();
  }

  @override
  void onRemove() {
    closeSounds();
    super.onRemove();
  }
}
