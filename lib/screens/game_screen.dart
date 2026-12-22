import "dart:ui" show ViewFocusEvent, ViewFocusState;
import 'dart:async';
import 'package:flutter/foundation.dart' show kProfileMode;
import '../services/profile.dart';
import 'dart:math';
import 'package:camera/camera.dart';
import 'package:flame/game.dart';
import 'package:material_ui/material_ui.dart' hide Simulation;
import 'package:permission_handler/permission_handler.dart';
import '../game/blaster.dart';
import '../game/cover.dart';
import '../game/enemy.dart';
import '../game/siege_game.dart';
import '../game/simulation.dart';
import '../game/weapon_controller.dart';
import '../services/aim_service.dart';
import '../services/camera_service.dart';
import '../services/clap_service.dart';
import '../services/settings.dart';
import '../services/sound_engine.dart';
import '../services/tracking_manager.dart';
import 'diagnostics_screen.dart';

class GameScreen extends StatefulWidget {
  const GameScreen(
      {super.key,
      this.practice = false,
      this.calibration = false,
      this.match,
      this.aim});
  final bool practice, calibration;
  final MatchPort? match;
  final AimService? aim;
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  final prefs = Settings.current;
  final profile = kProfileMode ? CombatProfile() : null;
  final camera = CameraService();
  final clap = ClapService();
  final tracking = TrackingManager();
  final timer = Stopwatch()..start();
  late final clock = FixedClock(() => timer.elapsedMicroseconds);
  late final local = Simulation(
      seed: Random().nextInt(1 << 30),
      practice: widget.practice,
      cover: prefs.coverEnabled ? const CoverManager() : null);
  late final world = widget.match?.view ?? local;
  late final aim = widget.aim ??
      AimService(sensitivity: prefs.sensitivity, invert: prefs.invert);
  late final weapon = WeaponController(initial: prefs.blaster);
  late final sound = SoundEngine();
  late final game = SiegeGame(
    aim,
    world,
    interpolate: widget.match?.interpolate,
    weapon: weapon,
    soundEngine: sound,
  );
  final hud = ValueNotifier(GameHudState.initial);
  final held = ValueNotifier(false);
  Timer? driver;
  int? drag;
  bool inactive = false, finished = false, centered = false;
  bool _pauseMenuOpen = false;
  late bool live = widget.match != null;
  String hint = '';
  Timer? cue;
  String details = '';
  int _lastTick = -1;
  String? _connection;
  int _lastAmmoShown = -1;
  bool _lastReloadShown = false;
  BlasterType _lastBlasterShown = BlasterType.pistol;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!live) {
      world.enemies.first
          .reset(type: EnemyType.drone, angle: 0, travelDuration: 30);
      aim.calibrating = true;
      local.effect =
          (name, actor, e) => game.feedback(name, e?.angle ?? 0, e?.pitch ?? 0);
    } else {
      widget.match!.feedback = game.feedback;
    }
    aim.modeNotifier.addListener(_changed);
    aim.select(prefs.mode);
    aim.resume();
    if (!prefs.arena) camera.initialize();
    driver = Timer.periodic(const Duration(milliseconds: 16), (_) => _pump());
  }

  void _changed() {
    if (aim.mode == AimMode.drag && prefs.mode != AimMode.drag) {
      tracking.onReferenceMissing(2.5);
      prefs.mode = AimMode.drag;
      prefs.save();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _cue('Gyro unavailable • Touch enabled');
      });
    } else {
      tracking.reset();
    }
  }

  void _cue(String message) {
    if (!mounted) return;
    cue?.cancel();
    setState(() => hint = message);
    cue = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => hint = '');
    });
  }

  void _center() {
    aim.recenter();
    tracking.reset();
    if (!centered) setState(() => centered = true);
    _cue('Centered');
  }

  Future<void> _openPauseMenu() async {
    if (finished || _pauseMenuOpen) return;
    _pauseMenuOpen = true;
    _cancel();
    inactive = true;
    camera.pause();
    aim.pause();
    game.pauseAudio();
    game.pauseEngine();
    final action = await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        title: const Text('Paused • Safety Check'),
        content: const Text(
          'Take a moment to check your surroundings before continuing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'diagnostics'),
            child: const Text('Diagnostics'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'recenter'),
            child: const Text('Recenter'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'quit'),
            child: const Text('Quit'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'resume'),
            child: const Text('Resume'),
          ),
        ],
      ),
    );
    _pauseMenuOpen = false;
    if (!mounted) return;
    if (action == 'quit') {
      finished = true;
      Navigator.pop(context);
      return;
    }
    if (action == 'diagnostics') {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => const DiagnosticsScreen()),
      );
      if (!mounted) return;
    }
    if (action == 'recenter') {
      _center();
    }
    inactive = false;
    clock.reset();
    if (!prefs.arena) camera.resume();
    aim.resume();
    game.resumeAudio();
    game.resumeEngine();
  }

  void _pump() {
    if (finished || inactive || !live) return;
    if (widget.match?.paused ?? false) {
      profile?.setActive(false);
      _cancel();
      return;
    }
    profile?.setActive(!world.ended && world.nextWave == 0 && world.count > 0);
    if (widget.match == null) clock.pump(local.step);
    if (world.ended) {
      _cancel();
      finished = true;
      if (widget.match != null) return;
      game.feedback('end', 0, 0);
      if (widget.practice) {
        Settings.current.recordMatch(
          won: true,
          kills: world.kills,
          score: world.score,
        );
        showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => AlertDialog(
                    title: const Text('Drill complete'),
                    content: Text('${world.kills} hits in 20 seconds'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Done'))
                    ])).then((_) {
          if (mounted) Navigator.pop(context);
        });
      } else {
        Settings.current.recordMatch(
          won: world.hp > 0,
          kills: world.kills,
          score: world.score,
        );
        Navigator.pushReplacementNamed(context, '/game_over',
            arguments: GameResult(
                victory: world.hp > 0,
                score: world.score,
                waveReached: world.wave,
                enemiesDefeated: world.kills));
      }
      return;
    }
    final nowMs = timer.elapsedMilliseconds;
    if (held.value && weapon.blaster.isAutomatic && !weapon.reloading) {
      _fire();
    } else if (held.value && !weapon.reloading && nowMs > 0) {
      _fire();
    }
    if (_lastAmmoShown != weapon.ammo ||
        _lastReloadShown != weapon.reloading ||
        _lastBlasterShown != weapon.blaster) {
      _lastAmmoShown = weapon.ammo;
      _lastReloadShown = weapon.reloading;
      _lastBlasterShown = weapon.blaster;
      setState(() {});
    }
    final seconds = max(0, world.shieldUntil - world.tick);
    final whole = (seconds / 30).ceil();
    final old = hud.value;
    if (old.score != world.score ||
        old.baseHealth != world.hp ||
        old.wave != world.wave ||
        old.shieldSecondsLeft != whole ||
        old.shieldUsed != (world.shieldUntil > 0)) {
      hud.value = GameHudState(
          score: world.score,
          baseHealth: world.hp,
          wave: world.wave,
          totalWaves: 3,
          shieldUsed: world.shieldUntil > 0,
          shieldActive: seconds > 0,
          shieldSecondsLeft: whole);
    }
    if (_lastTick == world.tick && _connection == widget.match?.connection) {
      return;
    }
    _lastTick = world.tick;
    _connection = widget.match?.connection;
    final boss = world.carrier;
    final warning = boss == null
        ? ''
        : boss.pulse - world.tick <= 60
            ? '◆ PULSE ${((boss.pulse - world.tick) / 30).ceil()}s  •  Break armor!'
            : boss.restore != 0
                ? '◆ Armor returns in ${((boss.restore - world.tick) / 30).ceil()}s'
                : '◆ Pulse in ${((boss.pulse - world.tick) / 30).ceil()}s';
    final tutorial = world.nextWave > 0
        ? 'Next wave in ${((world.nextWave - world.tick) / 30).ceil()}s'
        : world.wave == 1 && world.kills == 1 && widget.match != null
            ? 'Aim and tap MARK'
            : '';
    final line = warning.isNotEmpty
        ? warning
        : tutorial.isNotEmpty
            ? tutorial
            : widget.practice
                ? '${world.left}s • ${world.kills} hits'
                : '${world.left} left  ${widget.match?.connection ?? ''}';
    if (line != details) setState(() => details = line);
  }

  void _reload() {
    if (finished || inactive) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (weapon.startReload(nowMs)) {
      sound.playWeaponReload(weapon.blaster);
      _cue('Reloading ${weapon.blaster.label}…');
      setState(() {});
    }
  }

  void _cycleWeapon() {
    if (finished || inactive) return;
    const values = BlasterType.values;
    final next = values[(weapon.blaster.index + 1) % values.length];
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (weapon.switchWeapon(next, nowMs)) {
      prefs.blaster = next;
      prefs.save();
      sound.playWeaponSwitch();
      _cue('${next.label.toUpperCase()} equipped');
      setState(() {});
    }
  }

  void _fire() {
    if (finished || inactive || (widget.match?.paused ?? false)) {
      return;
    }
    if (!live && !centered) {
      _cue('Tap Set center first');
      return;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final shot = weapon.tryFire(nowMs);
    if (shot.outcome == WeaponFireOutcome.empty) {
      sound.playEmptyClick();
      if (shot.autoReloadStarted) {
        sound.playWeaponReload(shot.blaster);
        _cue('Reloading ${shot.blaster.label}…');
      }
      setState(() {});
      return;
    }
    if (!shot.didFire) return;

    game.muzzle(blaster: shot.blaster);
    if (shot.ammoRemaining == 0 && !weapon.reloading) {
      if (weapon.startReload(nowMs)) {
        sound.playWeaponReload(shot.blaster);
        _cue('Reloading ${shot.blaster.label}…');
      }
    }
    if (!live) {
      if (choose(world.enemies, aim.myAngle, aim.pitch) == null) return;
      game.feedback('kill', 0, 0);
      world.enemies.first.deactivate();
      _cancel();
      if (widget.calibration) {
        finished = true;
        Navigator.pop(context, true);
        return;
      }
      if (!widget.practice && prefs.clap) clap.start(onClap: _shield);
      setState(() => live = true);
      clock.reset();
      return;
    }
    if (widget.match != null) {
      widget.match!.fire(aim.myAngle, aim.pitch);
    } else {
      local.fire(aim.myAngle, aim.pitch, damage: shot.blaster.damage);
    }
  }

  void _shield() {
    if (!live || inactive) return;
    if (widget.match != null) {
      widget.match!.shield();
    } else if (local.shield()) {
      clap.markUsed();
    }
  }

  void _cancel() {
    held.value = false;
    drag = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      profile?.setActive(false);
      inactive = true;
      _cancel();
      camera.pause();
      aim.pause();
      clap.pause();
      game.pauseAudio();
      game.pauseEngine();
    } else if (inactive && !finished && !_pauseMenuOpen) {
      // Do not resume under an open pause menu when the app returns
      // from the background; the menu owns the resume.
      inactive = false;
      clock.reset();
      if (!prefs.arena) camera.resume();
      aim.resume();
      clap.resume();
      game.resumeAudio();
      game.resumeEngine();
    }
  }

  @override
  void didChangeViewFocus(ViewFocusEvent event) {
    if (event.state == ViewFocusState.unfocused) _cancel();
  }

  @override
  void dispose() {
    profile?.finish();
    driver?.cancel();
    cue?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.match?.feedback = null;
    aim.modeNotifier.removeListener(_changed);
    if (widget.aim == null) {
      aim.dispose();
    } else if (!finished || !widget.calibration) {
      aim.pause();
    }
    camera.dispose();
    clap.dispose();
    tracking.dispose();
    game.closeSounds();
    hud.dispose();
    held.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
        body: Stack(fit: StackFit.expand, children: [
      _CameraBackgroundLayer(cameraService: camera),
      Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => drag ??= e.pointer,
          onPointerMove: (e) {
            if (drag == e.pointer) {
              aim.addDragDelta(e.delta.dx, width, e.delta.dy);
            }
          },
          onPointerUp: (e) {
            if (drag == e.pointer) drag = null;
          },
          onPointerCancel: (e) {
            if (drag == e.pointer) drag = null;
          },
          child: GameWidget(game: game)),
      GameHudOverlay(
          hudStateListenable: hud,
          aimModeListenable: aim.modeNotifier,
          onToggleAimMode: () {
            prefs.mode =
                aim.mode == AimMode.drag ? AimMode.hybrid : AimMode.drag;
            aim.select(prefs.mode);
            prefs.save();
          },
          onFire: _fire,
          onShield: _shield,
          onRecenter: _center,
          onReload: _reload,
          onCycleWeapon: _cycleWeapon,
          onToggleSound: () => sound.syncVolumes(ambientActive: !world.ended),
          weaponLabel: weapon.blaster.label,
          ammo: weapon.ammo,
          magazineSize: weapon.magazineSize,
          reloading: weapon.reloading,
          held: held,
          details: details,
          onMark: widget.match == null
              ? null
              : () {
                  final e = choose(world.enemies, aim.myAngle, aim.pitch);
                  if (e != null) widget.match!.mark(e.id);
                }),
      if (!live)
        SafeArea(
            child: Align(
                alignment: const Alignment(0, -.48),
                child: ValueListenableBuilder(
                    valueListenable: camera.statusNotifier,
                    builder: (context, status, _) => Container(
                        margin: const EdgeInsets.symmetric(horizontal: 12),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                            color: const Color(0xf00b1220),
                            borderRadius: BorderRadius.circular(14)),
                        child: ConstrainedBox(
                            constraints: BoxConstraints(
                                maxHeight:
                                    MediaQuery.sizeOf(context).height * .24),
                            child: SingleChildScrollView(
                                child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                  Text(
                                      centered
                                          ? 'Aim at the drone and fire'
                                          : 'Face the same way. Center a bottle on the table.',
                                      textAlign: TextAlign.center),
                                  if (!centered)
                                    FilledButton(
                                        onPressed: _center,
                                        child: const Text('Set center')),
                                  if (!prefs.arena &&
                                      (status == CameraStatus.denied ||
                                          status == CameraStatus.unavailable))
                                    Wrap(children: [
                                      TextButton(
                                          onPressed: camera.initialize,
                                          child: const Text('Retry')),
                                      const TextButton(
                                          onPressed: openAppSettings,
                                          child: Text('Android settings')),
                                      TextButton(
                                          onPressed: () {
                                            setState(() => prefs.arena = true);
                                            camera.pause();
                                          },
                                          child: const Text('Use grid'))
                                    ])
                                ]))))))),
      SafeArea(
          child: Align(
              alignment: const Alignment(0, .52),
              child: IgnorePointer(
                  child: ValueListenableBuilder(
                      valueListenable: camera.statusNotifier,
                      builder: (_, status, child) => ColoredBox(
                          color: const Color(0xd00b1220),
                          child: Text(hint.isNotEmpty
                              ? hint
                              : status == CameraStatus.ready
                                  ? ' LIVE CAMERA • ${prefs.blaster.label.toUpperCase()} '
                                  : ' GRID ARENA • ${prefs.blaster.label.toUpperCase()} ')))))),
      if (widget.match == null)
        SafeArea(
          child: Align(
            alignment: const Alignment(0.96, -0.78),
            child: IconButton.filledTonal(
              onPressed: _openPauseMenu,
              icon: const Icon(Icons.pause, size: 20),
              tooltip: 'Pause & safety check',
            ),
          ),
        ),
      SafeArea(
        child: Align(
          alignment: const Alignment(-0.96, -0.78),
          child: ValueListenableBuilder<TrackingState>(
            valueListenable: tracking.stateNotifier,
            builder: (_, tState, child) => tState == TrackingState.tracking
                ? const SizedBox.shrink()
                : Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xE00B1220),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: tState == TrackingState.lost
                            ? Colors.redAccent
                            : Colors.amber,
                      ),
                    ),
                    child: Text(
                      tState.label,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: tState == TrackingState.lost
                            ? Colors.redAccent
                            : Colors.amber,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ]));
  }
}

class GameHudOverlay extends StatelessWidget {
  const GameHudOverlay(
      {super.key,
      required this.hudStateListenable,
      required this.aimModeListenable,
      required this.onToggleAimMode,
      required this.onFire,
      required this.onRecenter,
      required this.onShield,
      this.onReload,
      this.onCycleWeapon,
      this.onToggleSound,
      this.weaponLabel,
      this.ammo,
      this.magazineSize,
      this.reloading = false,
      this.held,
      this.onMark,
      this.details = ''});
  final ValueNotifier<GameHudState> hudStateListenable;
  final ValueNotifier<AimMode> aimModeListenable;
  final ValueNotifier<bool>? held;
  final VoidCallback onToggleAimMode, onFire, onRecenter, onShield;
  final VoidCallback? onReload, onCycleWeapon, onToggleSound;
  final String? weaponLabel;
  final int? ammo, magazineSize;
  final bool reloading;
  final VoidCallback? onMark;
  final String details;
  @override
  Widget build(BuildContext context) => SafeArea(
      child: ValueListenableBuilder(
          valueListenable: hudStateListenable,
          builder: (_, h, child) => Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    ColoredBox(
                        color: const Color(0xea0b1220),
                        child: Column(children: [
                          Row(children: [
                            const SizedBox(width: 8),
                            const Icon(Icons.shield,
                                color: Color(0xff34ffa0), size: 18),
                            Expanded(
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text('${h.baseHealth}'))),
                            Expanded(
                                flex: 3,
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Column(children: [
                                      Text('WAVE ${h.wave}/3'),
                                      Text('SCORE ${h.score}')
                                    ]))),
                            ValueListenableBuilder(
                                valueListenable: aimModeListenable,
                                builder: (_, mode, child) => SizedBox(
                                    width: 78,
                                    height: 48,
                                    child: TextButton(
                                        onPressed: onToggleAimMode,
                                        child: FittedBox(
                                            child: Text(
                                                mode.name.toUpperCase()))))),
                            _Sound(onChanged: onToggleSound),
                          ]),
                          LinearProgressIndicator(
                              value: h.baseHealth / 100,
                              color: h.baseHealth > 25
                                  ? const Color(0xff34ffa0)
                                  : Colors.red),
                          if (details.isNotEmpty)
                            FittedBox(
                                fit: BoxFit.scaleDown, child: Text(details)),
                          if (h.shieldActive)
                            FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                    'SHIELD ACTIVE • ${h.shieldSecondsLeft}s'))
                        ])),
                    Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                            textDirection: Settings.current.mirror
                                ? TextDirection.rtl
                                : TextDirection.ltr,
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              Expanded(
                                  child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                    _SecondaryActionButton(
                                        label: 'RECENTER',
                                        icon: Icons.my_location,
                                        enabled: true,
                                        onPressed: onRecenter),
                                    _SecondaryActionButton(
                                        label: h.shieldActive
                                            ? 'ON'
                                            : h.shieldUsed
                                                ? 'USED'
                                                : 'SHIELD',
                                        icon: Icons.shield,
                                        enabled: !h.shieldUsed,
                                        onPressed:
                                            h.shieldUsed ? null : onShield),
                                    if (onReload != null &&
                                        ammo != null &&
                                        magazineSize != null)
                                      _SecondaryActionButton(
                                          label: reloading
                                              ? 'RELOAD…'
                                              : '$ammo/$magazineSize',
                                          icon: Icons.refresh,
                                          enabled: !reloading,
                                          onPressed: reloading ? null : onReload),
                                  ])),
                              if (onCycleWeapon != null && weaponLabel != null)
                                Expanded(
                                  child: Center(
                                    child: SizedBox(
                                      width: 88,
                                      height: 36,
                                      child: OutlinedButton(
                                        onPressed: onCycleWeapon,
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          backgroundColor:
                                              const Color(0xCC0B1220),
                                          side: const BorderSide(
                                              color: Color(0xFF38BDF8)),
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.swap_horiz,
                                                  size: 14),
                                              const SizedBox(width: 3),
                                              Text(
                                                weaponLabel!.toUpperCase(),
                                                maxLines: 1,
                                                style: const TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              else
                                const Spacer(),
                              Expanded(
                                  child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                    if (onMark != null)
                                      _SecondaryActionButton(
                                          label: 'MARK',
                                          icon: Icons.flag,
                                          enabled: true,
                                          onPressed: onMark),
                                    _Fire(onFire, held)
                                  ])),
                            ]))
                  ])));
}

class _Sound extends StatefulWidget {
  const _Sound({this.onChanged});
  final VoidCallback? onChanged;
  @override
  State<_Sound> createState() => _SoundState();
}

class _SoundState extends State<_Sound> {
  @override
  Widget build(BuildContext context) => IconButton(
      tooltip: 'Sound',
      onPressed: () {
        setState(() {
          final next = !(Settings.current.sound && !Settings.current.audioMuted);
          Settings.current.sound = next;
          if (next) Settings.current.audioMuted = false;
        });
        Settings.current.save();
        widget.onChanged?.call();
      },
      icon: Icon(Settings.current.sound && !Settings.current.audioMuted
          ? Icons.volume_up
          : Icons.volume_off));
}

class _Fire extends StatefulWidget {
  const _Fire(this.fire, this.held);
  final VoidCallback fire;
  final ValueNotifier<bool>? held;
  @override
  State<_Fire> createState() => _FireState();
}

class _FireState extends State<_Fire> {
  int? pointer;
  void release(PointerEvent e) {
    if (pointer == e.pointer) {
      pointer = null;
      widget.held?.value = false;
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
      button: true,
      onTap: widget.fire,
      child: Listener(
          onPointerDown: (e) {
            if (pointer != null && (widget.held?.value ?? true)) return;
            pointer = e.pointer;
            widget.held?.value = true;
            widget.fire();
          },
          onPointerUp: release,
          onPointerCancel: release,
          child: Container(
              width: 94,
              height: 94,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: const Color(0xffff4d2e),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3)),
              child: const FittedBox(
                  child: Text('FIRE',
                      style: TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 20))))));
}

class _CameraBackgroundLayer extends StatelessWidget {
  const _CameraBackgroundLayer({required this.cameraService});

  final CameraService cameraService;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CameraStatus>(
      valueListenable: cameraService.statusNotifier,
      builder: (BuildContext context, CameraStatus status, Widget? child) {
        final CameraController? controller = cameraService.controller;
        if (status == CameraStatus.ready &&
            controller != null &&
            controller.value.isInitialized) {
          final Size? previewSize = controller.value.previewSize;
          final double width = previewSize?.height ?? 720;
          final double height = previewSize?.width ?? 1280;
          return ClipRect(
            child: SizedBox.expand(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: width,
                  height: height,
                  child: CameraPreview(controller),
                ),
              ),
            ),
          );
        }

        return const _FallbackArenaBackground();
      },
    );
  }
}

class _FallbackArenaBackground extends StatelessWidget {
  const _FallbackArenaBackground();

  @override
  Widget build(BuildContext context) {
    final map = Settings.current.map;
    return ColoredBox(
      color: map.background,
      child: CustomPaint(
        painter: _ArenaGridPainter(map.gridColor),
      ),
    );
  }
}

class _ArenaGridPainter extends CustomPainter {
  const _ArenaGridPainter(this.gridColor);
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;

    final double horizonY = size.height * 0.48;
    canvas.drawLine(
        Offset(0, horizonY), Offset(size.width, horizonY), gridPaint);

    const double step = 40.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ArenaGridPainter oldDelegate) =>
      oldDelegate.gridColor != gridColor;
}

class _SecondaryActionButton extends StatelessWidget {
  const _SecondaryActionButton({
    required this.label,
    required this.icon,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool enabled;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 96,
      height: 64,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor:
              enabled ? const Color(0xD6162238) : const Color(0x80162238),
          foregroundColor: enabled ? Colors.white : const Color(0xFF64748B),
          disabledBackgroundColor: const Color(0x80162238),
          disabledForegroundColor: const Color(0xFF64748B),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color:
                  enabled ? const Color(0xFF34FFA0) : const Color(0xFF334155),
              width: 1.4,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          elevation: 0,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 20),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
