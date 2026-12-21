import 'dart:math' as math;
import 'dart:ui';

import 'package:flame/components.dart';
import 'package:flame/flame.dart';
import 'package:flame/game.dart';
import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/foundation.dart';

import '../services/aim_service.dart';
import 'cover.dart';
import 'enemy.dart';
import 'ship_renderer.dart';
import 'simulation.dart';
import '../services/settings.dart';
import 'package:flutter/services.dart';
import 'wave_manager.dart';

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

/// Core transparent AR-Lite Flame engine for Tabletop Siege.
///
/// Pre-allocates enemy/explosion pools and scratch draw objects so `update` and
/// `render` perform zero heap allocations during gameplay.
class SiegeGame extends FlameGame {
  SiegeGame(this.aimService, this.arena, {this.interpolate});
  final Arena arena;
  final void Function()? interpolate;
  static const int initialBaseHealth = 100;
  static const double shieldDurationSeconds = 4.0;
  static const int _explosionPoolSize = 8;

  static const List<String> _imageAssets = <String>[
    'crosshair.png',
    'explosion.png',
  ];

  static const List<String> _audioAssets = <String>[
    'fire.wav',
    'hit.wav',
    'enemy_attack.wav',
    'game_over.wav',
    'siege/armor.wav',
    'siege/blast.wav',
    'siege/impact.wav',
    'siege/shield.wav',
    'siege/victory.wav',
    'siege/defeat.wav',
    'siege/warning.wav',
  ];

  final AimService aimService;
  List<Enemy> get _enemyPool => arena.enemies;
  final List<_ExplosionSlot> _explosionPool = List<_ExplosionSlot>.generate(
    _explosionPoolSize,
    (_) => _ExplosionSlot(),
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
  final _pools = <String, AudioPool>{};
  AudioPlayer? _enginePlayer;
  bool _enginePlaying = false;
  int _lastWarningTick = -1000;
  bool _assetsLoaded = false, _closed = false;
  double _muzzleFlashTimer = 0.0;
  double _damageFlashTimer = 0.0;
  double _pulseTime = 0.0;

  @override
  Color backgroundColor() => const Color(0x00000000);

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    await Flame.images.loadAll(_imageAssets);
    _crosshairSprite = Sprite(Flame.images.fromCache('crosshair.png'));
    _explosionSprite = Sprite(Flame.images.fromCache('explosion.png'));
    _assetsLoaded = true;

    _loadSounds();
  }

  Future<void> _loadSounds() async {
    for (final name in _audioAssets) {
      if (_closed) return;
      try {
        final maxPlayers = name == 'fire.wav' ? 4 : 2;
        final pool = await FlameAudio.createPool(name, maxPlayers: maxPlayers);
        if (_closed) {
          await pool.dispose();
          return;
        }
        _pools[name] = pool;
      } on Object {
        continue;
      }
    }
  }

  Future<void> _updateEngineAudio() async {
    if (_closed) return;
    final bool shouldPlay =
        Settings.current.sound && !arena.ended && arena.count > 0;
    if (shouldPlay == _enginePlaying) return;
    _enginePlaying = shouldPlay;
    try {
      if (shouldPlay) {
        _enginePlayer = await FlameAudio.loop('enemy_move.wav', volume: 0.16);
      } else {
        await _enginePlayer?.stop();
        await _enginePlayer?.dispose();
        _enginePlayer = null;
      }
    } on Object {
      _enginePlaying = false;
    }
  }

  @override
  void update(double dt) {
    super.update(dt);
    interpolate?.call();
    _pulseTime += dt;
    _muzzleFlashTimer = math.max(0, _muzzleFlashTimer - dt);
    _damageFlashTimer = math.max(0, _damageFlashTimer - dt);
    for (final s in _explosionPool) {
      if (s.active) s.update(dt);
    }
    _updateEngineAudio();
    final c = arena.carrier;
    if (c != null &&
        c.pulse - arena.tick <= 60 &&
        c.pulse - arena.tick > 0 &&
        arena.tick - _lastWarningTick >= 90) {
      _lastWarningTick = arena.tick;
      _playSfx('siege/warning.wav', volume: 0.6);
    }
  }

  void muzzle() {
    _muzzleFlashTimer = .11;
    _playSfx('fire.wav', volume: 0.85);
  }

  void feedback(String effect, double angle, double pitch) {
    if (_closed) return;
    if (effect == 'impact') _damageFlashTimer = .25;
    if (effect == 'kill') {
      final x = projectAngleToScreenX(
          normalizeAngleDiff(angle, aimService.myAngle), size.x);
      final y = projectY(pitch - aimService.pitch, size.x, size.y);
      if (x.isFinite && y.isFinite) _spawnExplosion(x, y, size.x * .30);
    }
    if (Settings.current.haptic && (effect == 'kill' || effect == 'impact')) {
      HapticFeedback.lightImpact();
    }
    switch (effect) {
      case 'armor':
        _playSfx('siege/armor.wav', volume: 0.72);
      case 'break':
        _playSfx('siege/blast.wav', volume: 0.82);
        _playSfx('hit.wav', volume: 0.65);
      case 'kill':
        _playSfx('siege/blast.wav', volume: 0.80);
        _playSfx('hit.wav', volume: 0.55);
      case 'impact':
        _playSfx('enemy_attack.wav', volume: 0.85);
        _playSfx('siege/impact.wav', volume: 0.60);
      case 'shield':
        _playSfx('siege/shield.wav', volume: 0.78);
      case 'end':
        _playSfx(arena.hp > 0 ? 'siege/victory.wav' : 'siege/defeat.wav',
            volume: 0.85);
        _playSfx('game_over.wav', volume: arena.hp > 0 ? 0.0 : 0.45);
      default:
        _playSfx('hit.wav', volume: 0.75);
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

  Future<void> _playSfx(String fileName, {double volume = 0.7}) async {
    final double scaled = Settings.current.effectiveEffectsVolume * volume;
    if (_closed || scaled <= 0) return;
    final pool = _pools[fileName];
    if (pool == null) return;
    try {
      await pool.start(volume: scaled.clamp(0.0, 1.0));
    } on Object {
      return;
    }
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
      // Show segmented HP bar above multi-HP enemies (Tanks, Interceptors, Carriers).
      if (enemy.maxHp > 1) {
        _drawHealthBar(
            canvas, ex, sy - spriteSize * 0.46, spriteSize * 0.68, enemy);
      }
    }

    // 4. Draw pooled explosion bursts.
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

    // 5. Center crosshair & lock/muzzle indicators.
    final double cx = w * 0.5;
    final double cy =
        h * .5 + (_muzzleFlashTimer > 0 ? 3 * _muzzleFlashTimer / .11 : 0);
    if (locked != null && locked.armored) {
      _armor(canvas, cx, cy + 42, locked.segments);
    }
    final double reticleSize = math.min(w, h) * (locked == null ? .22 : .17);
    if (_muzzleFlashTimer > 0.0) {
      final double expand = (1.0 - _muzzleFlashTimer / 0.11) * 18.0;
      canvas.drawCircle(
        Offset(cx, cy),
        reticleSize * 0.34 + expand,
        _muzzlePaint,
      );
    }
    if (locked != null) {
      _lockPaint.color = Color(Settings.current.blaster.colorArgb);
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

  void closeSounds() {
    _closed = true;
    _enginePlaying = false;
    try {
      _enginePlayer?.stop();
      _enginePlayer?.dispose();
    } on Object {
      // Ignore audio teardown failures on background/exit.
    }
    _enginePlayer = null;
    for (final pool in _pools.values) {
      pool.dispose();
    }
    _pools.clear();
  }

  @override
  void onRemove() {
    closeSounds();
    super.onRemove();
  }
}
