import 'dart:math' as math;
import 'dart:ui';

import 'package:flame/components.dart';
import 'package:flame/flame.dart';
import 'package:flame/game.dart';
import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/foundation.dart';

import '../services/aim_service.dart';
import 'enemy.dart';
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
    this.age = 0.0;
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
  SiegeGame({
    required this.aimService,
    required this.onGameOver,
    this.onShieldConsumed,
    WaveManager? waveManager,
  }) : _waveManager = waveManager ?? WaveManager();

  static const int initialBaseHealth = 100;
  static const double shieldDurationSeconds = 4.0;
  static const int _explosionPoolSize = 8;

  static const List<String> _imageAssets = <String>[
    'drone.png',
    'tank.png',
    'crosshair.png',
    'explosion.png',
  ];

  static const List<String> _audioAssets = <String>[
    'fire.wav',
    'hit.wav',
    'game_over.wav',
  ];

  final AimService aimService;
  final void Function(GameResult result) onGameOver;
  final VoidCallback? onShieldConsumed;
  final WaveManager _waveManager;

  final ValueNotifier<GameHudState> hudStateNotifier =
      ValueNotifier<GameHudState>(GameHudState.initial);

  // Pre-allocated object pools (zero allocations in update/render).
  final List<Enemy> _enemyPool = List<Enemy>.generate(
    WaveManager.maxActiveEnemies,
    (_) => Enemy(),
    growable: false,
  );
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
  final Paint _enemyPaint = Paint()..filterQuality = FilterQuality.low;
  final Paint _flashPaint = Paint()
    ..colorFilter = const ColorFilter.mode(
      Color(0x99FFFFFF),
      BlendMode.srcATop,
    );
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
  final Path _arrowPath = Path();

  Sprite? _droneSprite;
  Sprite? _tankSprite;
  Sprite? _crosshairSprite;
  Sprite? _explosionSprite;

  bool _audioReady = false;
  bool _assetsLoaded = false;
  bool _gameOverEmitted = false;
  bool _isPaused = false;

  int _score = 0;
  int _baseHealth = initialBaseHealth;
  int _enemiesDefeated = 0;
  bool _shieldUsed = false;
  double _shieldTimer = 0.0;
  double _muzzleFlashTimer = 0.0;
  double _damageFlashTimer = 0.0;
  double _pulseTime = 0.0;

  @override
  Color backgroundColor() => const Color(0x00000000);

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    await Flame.images.loadAll(_imageAssets);
    _droneSprite = Sprite(Flame.images.fromCache('drone.png'));
    _tankSprite = Sprite(Flame.images.fromCache('tank.png'));
    _crosshairSprite = Sprite(Flame.images.fromCache('crosshair.png'));
    _explosionSprite = Sprite(Flame.images.fromCache('explosion.png'));
    _assetsLoaded = true;

    try {
      await FlameAudio.audioCache.loadAll(_audioAssets);
      _audioReady = true;
    } catch (_) {
      _audioReady = false;
    }

    _pushHudState();
  }

  /// Counts currently active pooled enemies without allocating.
  int get activeEnemyCount {
    int count = 0;
    for (int i = 0; i < _enemyPool.length; i++) {
      if (_enemyPool[i].active) count++;
    }
    return count;
  }

  bool get isShieldActive => _shieldTimer > 0.0;
  bool get isGameOver => _gameOverEmitted;

  @override
  void update(double dt) {
    super.update(dt);
    if (_isPaused || _gameOverEmitted || !_assetsLoaded) return;

    // Clamp delta time to prevent large jumps after transient stutters.
    final double clampedDt = dt > 0.05 ? 0.05 : (dt < 0.0 ? 0.0 : dt);
    _pulseTime += clampedDt;

    aimService.update(clampedDt);

    if (_shieldTimer > 0.0) {
      _shieldTimer = math.max(0.0, _shieldTimer - clampedDt);
    }
    if (_muzzleFlashTimer > 0.0) {
      _muzzleFlashTimer = math.max(0.0, _muzzleFlashTimer - clampedDt);
    }
    if (_damageFlashTimer > 0.0) {
      _damageFlashTimer = math.max(0.0, _damageFlashTimer - clampedDt);
    }

    // Spawn incoming enemies respecting max pool size of 6.
    int activeCount = activeEnemyCount;
    if (_waveManager.shouldSpawn(clampedDt, activeCount)) {
      final Enemy? slot = _acquireEnemySlot();
      if (slot != null) {
        final SpawnSpec spec = _waveManager.nextEnemySpec();
        slot.reset(
          type: spec.type,
          angle: spec.angle,
          travelDuration: spec.travelDuration,
        );
        activeCount++;
      }
    }

    // Advance pooled enemies (shield temporarily freezes approaching threats).
    final bool freezeEnemies = _shieldTimer > 0.0;
    for (int i = 0; i < _enemyPool.length; i++) {
      final Enemy enemy = _enemyPool[i];
      if (!enemy.active) continue;

      if (freezeEnemies) {
        if (enemy.hitFlashTimer > 0.0) {
          enemy.hitFlashTimer = math.max(0.0, enemy.hitFlashTimer - clampedDt);
        }
        continue;
      }

      final bool reachedBase = enemy.update(clampedDt);
      if (reachedBase) {
        final int damage = enemy.type.baseDamage;
        enemy.deactivate();
        activeCount--;
        _applyBaseDamage(damage);
        _waveManager.onEnemyResolved(activeCount);
        if (_gameOverEmitted) return;
      }
    }

    // Update pooled explosion bursts.
    for (int i = 0; i < _explosionPool.length; i++) {
      if (_explosionPool[i].active) {
        _explosionPool[i].update(clampedDt);
      }
    }

    // Check victory when Wave 3 clears with health > 0.
    if (_waveManager.allWavesCleared && _baseHealth > 0) {
      _finishGame(victory: true);
      return;
    }

    _pushHudState();
  }

  void _applyBaseDamage(int damage) {
    if (_shieldTimer > 0.0) return;
    _baseHealth = math.max(0, _baseHealth - damage);
    _damageFlashTimer = 0.25;
    _playSfx('hit.wav', volume: 0.9);
    if (_baseHealth <= 0) {
      _finishGame(victory: false);
    }
  }

  void _finishGame({required bool victory}) {
    if (_gameOverEmitted) return;
    _gameOverEmitted = true;
    _pushHudState();
    _playSfx('game_over.wav', volume: 0.85);
    onGameOver(
      GameResult(
        victory: victory,
        score: _score,
        waveReached: _waveManager.currentWave,
        enemiesDefeated: _enemiesDefeated,
      ),
    );
  }

  /// Fires a shot at the center crosshair using `abs(diff) < 6.0` hit check.
  void fire() {
    if (_isPaused || _gameOverEmitted || !_assetsLoaded) return;

    _muzzleFlashTimer = 0.11;
    _playSfx('fire.wav', volume: 0.65);

    final double myAngle = aimService.myAngle;
    int bestIndex = -1;
    double bestAbsDiff = hitAngleThresholdDegrees;
    double bestProgress = -1.0;

    // Pick the nearest-to-center (tie-break: closest-to-base) hit target.
    for (int i = 0; i < _enemyPool.length; i++) {
      final Enemy enemy = _enemyPool[i];
      if (!enemy.active) continue;
      final double absDiff = enemy.angleDiffFrom(myAngle).abs();
      if (isAngleHit(absDiff)) {
        if (bestIndex == -1 ||
            absDiff < bestAbsDiff - 0.5 ||
            ((absDiff - bestAbsDiff).abs() <= 0.5 &&
                enemy.progress > bestProgress)) {
          bestIndex = i;
          bestAbsDiff = absDiff;
          bestProgress = enemy.progress;
        }
      }
    }

    if (bestIndex == -1) return;

    final Enemy target = _enemyPool[bestIndex];
    final double w = size.x;
    final double h = size.y;
    final double ex = target.screenX(myAngle, w);
    final double ey = h * target.type.verticalAnchor;
    final double spriteSize = _computeSpriteSize(target, w);

    final int reward = target.applyHit();
    _playSfx('hit.wav', volume: 0.85);
    _spawnExplosion(ex, ey, reward > 0 ? spriteSize * 1.15 : spriteSize * 0.65);

    if (reward > 0) {
      _score += reward;
      _enemiesDefeated += 1;
      _waveManager.onEnemyResolved(activeEnemyCount);
      if (_waveManager.allWavesCleared && _baseHealth > 0) {
        _finishGame(victory: true);
        return;
      }
    }

    _pushHudState();
  }

  /// Activates the one-time-per-round Noise Shield (manual or clap trigger).
  bool activateShield() {
    if (_isPaused || _gameOverEmitted || _shieldUsed) return false;
    _shieldUsed = true;
    _shieldTimer = shieldDurationSeconds;
    onShieldConsumed?.call();
    _playSfx('hit.wav', volume: 0.55);
    _pushHudState();
    return true;
  }

  /// Resets player heading and drag offset to zero.
  void recenter() {
    aimService.recenter();
  }

  /// Applies horizontal drag-to-aim input.
  void handleHorizontalDrag(double deltaX) {
    if (_isPaused || _gameOverEmitted || size.x <= 0) return;
    aimService.addDragDelta(deltaX, size.x);
  }

  /// Pauses Flame loop immediately when app backgrounds.
  void pauseGameplay() {
    _isPaused = true;
    pauseEngine();
  }

  /// Resumes Flame loop when app returns to foreground.
  void resumeGameplay() {
    if (_gameOverEmitted) return;
    _isPaused = false;
    resumeEngine();
  }

  Enemy? _acquireEnemySlot() {
    for (int i = 0; i < _enemyPool.length; i++) {
      if (!_enemyPool[i].active) return _enemyPool[i];
    }
    return null;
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

  void _playSfx(String fileName, {double volume = 0.7}) {
    if (!_audioReady) return;
    try {
      FlameAudio.play(fileName, volume: volume);
    } catch (_) {
      // Audio glitches must never interrupt gameplay.
    }
  }

  void _pushHudState() {
    final GameHudState next = GameHudState(
      score: _score,
      baseHealth: _baseHealth,
      wave: _waveManager.currentWave,
      totalWaves: WaveManager.totalWaves,
      shieldUsed: _shieldUsed,
      shieldActive: _shieldTimer > 0.0,
      shieldSecondsLeft: _shieldTimer.ceil(),
    );
    if (hudStateNotifier.value != next) {
      hudStateNotifier.value = next;
    }
  }

  double _computeSpriteSize(Enemy enemy, double screenWidth) {
    final double base = screenWidth * 0.24 * enemy.type.baseSizeFactor;
    return base * enemy.screenScale();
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
    if (_shieldTimer > 0.0) {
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

    // 3. Draw enemies and off-screen edge indicators.
    bool targetLocked = false;
    for (int k = 0; k < activeLen; k++) {
      final Enemy enemy = _enemyPool[_drawOrder[k]];
      final double diff = enemy.angleDiffFrom(myAngle);
      if (isAngleHit(diff)) {
        targetLocked = true;
      }

      final double ex = projectAngleToScreenX(diff, w);
      final double spriteSize = _computeSpriteSize(enemy, w);
      final double ey = h * enemy.type.verticalAnchor;

      if (ex < 0.0 || ex > w) {
        _drawEdgeArrow(canvas, w, ey, ex < 0.0, enemy);
        continue;
      }

      final Sprite? sprite =
          enemy.type == EnemyType.tank ? _tankSprite : _droneSprite;
      if (sprite != null) {
        final double half = spriteSize * 0.5;
        final Rect rect = Rect.fromLTWH(ex - half, ey - half, spriteSize, spriteSize);
        sprite.renderRect(
          canvas,
          rect,
          overridePaint: enemy.hitFlashTimer > 0.0 ? _flashPaint : _enemyPaint,
        );
      }

      // Show segmented HP bar above multi-HP enemies (Tanks).
      if (enemy.maxHp > 1) {
        _drawHealthBar(canvas, ex, ey - spriteSize * 0.58, spriteSize * 0.72, enemy);
      }
    }

    // 4. Draw pooled explosion bursts.
    final Sprite? expSprite = _explosionSprite;
    if (expSprite != null) {
      for (int i = 0; i < _explosionPool.length; i++) {
        final _ExplosionSlot slot = _explosionPool[i];
        if (!slot.active) continue;
        final double t = (slot.age / slot.duration).clamp(0.0, 1.0);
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
    final double cy = h * 0.5;
    final double reticleSize = math.min(w, h) * 0.22;
    if (_muzzleFlashTimer > 0.0) {
      final double expand = (1.0 - _muzzleFlashTimer / 0.11) * 18.0;
      canvas.drawCircle(
        Offset(cx, cy),
        reticleSize * 0.34 + expand,
        _muzzlePaint,
      );
    }
    if (targetLocked) {
      canvas.drawCircle(Offset(cx, cy), reticleSize * 0.44, _lockPaint);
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
      final int alpha = ((_damageFlashTimer / 0.25) * 110.0).round().clamp(0, 110);
      _damageVignettePaint.color = Color.fromARGB(alpha, 239, 68, 68);
      canvas.drawRect(Rect.fromLTWH(0, 0, w, h), _damageVignettePaint);
    }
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
    canvas.drawRect(Rect.fromLTWH(left - 1, topY - 1, width + 2, height + 2), _hpBgPaint);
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
    final double pulse = 0.72 + 0.28 * math.sin(_pulseTime * 7.0 + enemy.angle);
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

  @override
  void onRemove() {
    hudStateNotifier.dispose();
    super.onRemove();
  }
}
