import 'package:flutter/services.dart';
import '../game/blaster.dart';
import '../game/game_mode.dart';
import '../game/loadout_data.dart';
import 'aim_service.dart';

class Settings {
  static const channel = MethodChannel('siege/local');
  static final current = Settings();
  AimMode mode = AimMode.auto;
  BlasterType blaster = BlasterType.pistol;
  GameMode gameMode = GameMode.soloWave;
  String callSign = 'OPERATOR';
  int operatorIndex = 0;
  int skinIndex = 0;
  int arenaMapIndex = 0;
  int matchesPlayed = 0;
  int matchesWon = 0;
  int totalKills = 0;
  int totalScore = 0;
  int bestScore = 0;
  bool fullscreen = true;
  bool sound = true,
      audioMuted = false,
      low = true,
      batterySaver = false,
      mirror = false,
      invert = false,
      clap = false,
      haptic = false,
      arena = false,
      coverEnabled = false,
      reducedFlash = false;
  double sensitivity = 1.0;
  double masterVolume = 1.0;
  double effectsVolume = 0.85;
  double musicVolume = 0.45;
  int detectionFps = 12;
  int cameraResHeight = 480;

  SiegeOperator get operator => SiegeOperator.byIndex(operatorIndex);
  WeaponSkin get skin => WeaponSkin.byIndex(skinIndex);
  ArenaMap get map => ArenaMap.byIndex(arenaMapIndex);

  /// Active tracer/muzzle/HUD weapon color respecting selected finish.
  int get activeWeaponColorArgb =>
      skinIndex == 0 ? blaster.colorArgb : skin.color.toARGB32();

  double get winRate =>
      matchesPlayed <= 0 ? 0.0 : (matchesWon / matchesPlayed).clamp(0.0, 1.0);

  String get rankTitle {
    if (matchesWon >= 20 || totalKills >= 250) return 'COMMANDER';
    if (matchesWon >= 10 || totalKills >= 100) return 'VETERAN';
    if (matchesWon >= 3 || totalKills >= 25) return 'SPECIALIST';
    return 'RECRUIT';
  }

  void recordMatch({
    required bool won,
    required int kills,
    required int score,
  }) {
    matchesPlayed++;
    if (won) matchesWon++;
    totalKills += kills < 0 ? 0 : kills;
    totalScore += score < 0 ? 0 : score;
    if (score > bestScore) bestScore = score;
    save();
  }

  void resetStats() {
    matchesPlayed = 0;
    matchesWon = 0;
    totalKills = 0;
    totalScore = 0;
    bestScore = 0;
    save();
  }

  Future<void> applyFullscreen() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(
        fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
    } on Object {
      // Ignore on unsupported/headless hosts.
    }
  }

  double get effectiveEffectsVolume =>
      (sound && !audioMuted) ? (masterVolume * effectsVolume).clamp(0.0, 1.0) : 0.0;

  double get effectiveMusicVolume =>
      (sound && !audioMuted) ? (masterVolume * musicVolume).clamp(0.0, 1.0) : 0.0;

  void resetToDefaults() {
    mode = AimMode.auto;
    blaster = BlasterType.pistol;
    gameMode = GameMode.soloWave;
    operatorIndex = 0;
    skinIndex = 0;
    arenaMapIndex = 0;
    fullscreen = true;
    sound = true;
    audioMuted = false;
    low = true;
    batterySaver = false;
    mirror = false;
    invert = false;
    clap = false;
    haptic = false;
    arena = false;
    coverEnabled = false;
    reducedFlash = false;
    sensitivity = 1.0;
    masterVolume = 1.0;
    effectsVolume = 0.85;
    musicVolume = 0.45;
    detectionFps = 12;
    cameraResHeight = 480;
  }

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
      // fromName also maps v5 gun names to v6 equivalents.
      blaster = BlasterType.fromName(m['blaster'] as String?);
      final gmName = m['gameMode'];
      if (gmName is String) {
        for (final value in GameMode.values) {
          if (value.name == gmName) {
            gameMode = value;
            break;
          }
        }
      }
      if (m['callSign'] is String && (m['callSign'] as String).trim().isNotEmpty) {
        callSign = (m['callSign'] as String).trim().toUpperCase();
      }
      if (m['operatorIndex'] is num) {
        operatorIndex = (m['operatorIndex'] as num).toInt().clamp(0, SiegeOperator.all.length - 1);
      }
      if (m['skinIndex'] is num) {
        skinIndex = (m['skinIndex'] as num).toInt().clamp(0, WeaponSkin.all.length - 1);
      }
      if (m['arenaMapIndex'] is num) {
        arenaMapIndex = (m['arenaMapIndex'] as num).toInt().clamp(0, ArenaMap.all.length - 1);
      }
      if (m['matchesPlayed'] is num) matchesPlayed = (m['matchesPlayed'] as num).toInt();
      if (m['matchesWon'] is num) matchesWon = (m['matchesWon'] as num).toInt();
      if (m['totalKills'] is num) totalKills = (m['totalKills'] as num).toInt();
      if (m['totalScore'] is num) totalScore = (m['totalScore'] as num).toInt();
      if (m['bestScore'] is num) bestScore = (m['bestScore'] as num).toInt();
      if (m['fullscreen'] is bool) fullscreen = m['fullscreen'] as bool;
      if (m['arena'] is bool) arena = m['arena'] as bool;
      if (m['sound'] is bool) sound = m['sound'] as bool;
      if (m['audioMuted'] is bool) audioMuted = m['audioMuted'] as bool;
      if (m['low'] is bool) low = m['low'] as bool;
      if (m['batterySaver'] is bool) batterySaver = m['batterySaver'] as bool;
      if (m['mirror'] is bool) mirror = m['mirror'] as bool;
      if (m['invert'] is bool) invert = m['invert'] as bool;
      if (m['clap'] is bool) clap = m['clap'] as bool;
      if (m['haptic'] is bool) haptic = m['haptic'] as bool;
      if (m['coverEnabled'] is bool) coverEnabled = m['coverEnabled'] as bool;
      if (m['reducedFlash'] is bool) reducedFlash = m['reducedFlash'] as bool;
      if (m['sensitivity'] is num && (m['sensitivity'] as num).isFinite) {
        sensitivity = (m['sensitivity'] as num).toDouble().clamp(.5, 2.0);
      }
      if (m['masterVolume'] is num && (m['masterVolume'] as num).isFinite) {
        masterVolume = (m['masterVolume'] as num).toDouble().clamp(0.0, 1.0);
      }
      if (m['effectsVolume'] is num && (m['effectsVolume'] as num).isFinite) {
        effectsVolume = (m['effectsVolume'] as num).toDouble().clamp(0.0, 1.0);
      }
      if (m['musicVolume'] is num && (m['musicVolume'] as num).isFinite) {
        musicVolume = (m['musicVolume'] as num).toDouble().clamp(0.0, 1.0);
      }
      if (m['detectionFps'] is num) {
        detectionFps = (m['detectionFps'] as num).toInt().clamp(4, 24);
      }
      if (m['cameraResHeight'] is num) {
        cameraResHeight = (m['cameraResHeight'] as num).toInt().clamp(360, 720);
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
        'gameMode': gameMode.name,
        'callSign': callSign,
        'operatorIndex': operatorIndex,
        'skinIndex': skinIndex,
        'arenaMapIndex': arenaMapIndex,
        'matchesPlayed': matchesPlayed,
        'matchesWon': matchesWon,
        'totalKills': totalKills,
        'totalScore': totalScore,
        'bestScore': bestScore,
        'fullscreen': fullscreen,
        'arena': arena,
        'sound': sound,
        'audioMuted': audioMuted,
        'low': low,
        'batterySaver': batterySaver,
        'mirror': mirror,
        'invert': invert,
        'clap': clap,
        'haptic': haptic,
        'coverEnabled': coverEnabled,
        'reducedFlash': reducedFlash,
        'sensitivity': sensitivity,
        'masterVolume': masterVolume,
        'effectsVolume': effectsVolume,
        'musicVolume': musicVolume,
        'detectionFps': detectionFps,
        'cameraResHeight': cameraResHeight,
      });
    } on Object {
      return;
    }
  }
}
