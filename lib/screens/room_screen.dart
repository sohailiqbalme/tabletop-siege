import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kProfileMode;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import '../game/blaster.dart';
import '../game/loadout_data.dart';
import '../network/client.dart';
import '../network/discovery.dart';
import '../network/meter.dart';
import '../network/protocol.dart';
import '../services/aim_service.dart';
import '../services/settings.dart';
import 'arena_calibration_screen.dart';
import 'diagnostics_screen.dart';
import 'duel_arena_screen.dart';
import 'game_screen.dart';
import 'marker_ar_screen.dart';
import 'registration_screen.dart';

// ---------------------------------------------------------------------------
// Lobby visual language (v4) — shared with the home screen: dark navy arena,
// neon green / red / gold. Everything here is built-in Flutter animation
// (AnimationController + CustomPainter): no new packages, no images or
// videos, no blur filters. Repaints are scoped to small widgets (glow
// borders, ready rings, the start button) behind RepaintBoundary, so the
// lobby stays 60 fps-friendly on low-end phones.
// ---------------------------------------------------------------------------
const _kBg = Color(0xFF0B1220);
const _kPanel = Color(0xFF111E33);
const _kPanelEdge = Color(0xFF24405F);
const _kNeon = Color(0xFF34FFA0);
const _kRed = Color(0xFFFF4D2E);
const _kGold = Color(0xFFFACC15);
const _kSky = Color(0xFF7DD3FC);
const _kMuted = Color(0xFF94A3B8);
const _kPlayerColors = <Color>[
  Colors.greenAccent,
  Colors.amber,
  Colors.lightBlueAccent,
  Colors.pinkAccent,
];
const _kPlayerIcons = <IconData>[
  Icons.circle,
  Icons.square,
  Icons.star,
  Icons.diamond,
];

class RoomScreen extends StatefulWidget {
  const RoomScreen({super.key, required this.create, this.duel = false});
  final bool create;
  final bool duel;
  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  final prefs = Settings.current;
  final name = TextEditingController(text: callSign()),
      ip = TextEditingController(),
      code = TextEditingController();
  final discovery = Discovery();
  late final aim =
      AimService(sensitivity: prefs.sensitivity, invert: prefs.invert);
  Client? client;
  List<String> addresses = [];
  int port = tcpPort;
  String selected = '', issue = '';
  bool busy = false, calibrated = false;
  bool _connecting = false;

  /// One-shot staggered entrance for lobby sections.
  late final AnimationController _entrance = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..forward();

  /// Slow breathing pulse for glows (ready rings, code border, start button,
  /// waiting slots, background aura). One controller drives every glow, and
  /// each glow repaints only its own small widget.
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500))
    ..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.create) {
      _interfaces();
    } else {
      discovery.start(refresh);
    }
  }

  Future<void> _interfaces() async {
    final lan = await localLanAddresses();
    if (!mounted) return;
    addresses = lan;
    if (addresses.isNotEmpty && !addresses.contains(ip.text)) {
      ip.text = addresses.first;
    }
    issue = addresses.isEmpty
        ? 'Connect both phones to the same Wi-Fi or turn on a hotspot.'
        : '';
    refresh();
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  Future<bool> _approve(String guest) async {
    if (!mounted || client?.locked == true) return false;
    Timer? timeout;
    final result = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          timeout ??= Timer(const Duration(seconds: 18), () {
            if (ctx.mounted && ModalRoute.of(ctx)!.isCurrent) {
              Navigator.pop(ctx, false);
            }
          });
          return AlertDialog(
            title: Text('Allow $guest to join?'),
            content: const Text('Tap Admit to let them into your squad.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Decline')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Admit'))
            ],
          );
        });
    timeout?.cancel();
    return result ?? false;
  }

  Future<void> _enterRoomDialog(Map<String, dynamic> room) async {
    final roomIp = room['ip'] as String;
    final roomPort = room['port'] as int;
    final roomId = room['roomId'] as String;
    final hostName = room['displayName'] as String;
    final ctrl = TextEditingController(text: code.text);
    final entered = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text('Join $hostName'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Enter the 6-digit code shown on $hostName’s phone.'),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                maxLength: 6,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '6-digit room code',
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
                onSubmitted: (v) {
                  if (RegExp(r'^\d{6}$').hasMatch(v.trim())) {
                    Navigator.pop(ctx, v.trim());
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                child: const Text('Enter')),
          ],
        );
      },
    );
    ctrl.dispose();
    if (!mounted || entered == null) return;
    setState(() {
      ip.text = roomIp;
      port = roomPort;
      selected = roomId;
      code.text = entered;
    });
    await client?.close();
    if (mounted) connect();
  }

  Future<void> connect() async {
    if (_connecting) return; // double-tap must not spawn two hosts/clients
    _connecting = true;
    try {
      await _connect();
    } finally {
      _connecting = false;
    }
  }

  Future<void> _connect() async {
    final addr = InternetAddress.tryParse(ip.text.trim());
    if (addr == null ||
        addr.type != InternetAddressType.IPv4 ||
        !nameOk(name.text) ||
        (!widget.create && !RegExp(r'^\d{6}$').hasMatch(code.text.trim()))) {
      setState(() => issue = 'Check IPv4, call sign and 6-digit code.');
      return;
    }
    busy = true;
    issue = '';
    refresh();
    final c = Client(name.text.trim(), prefs.mode.index,
        meter: kProfileMode && !widget.create ? PayloadMeter() : null);
    client = c;
    c.changed = () {
      if (!mounted) return;
      if (c.joined && !widget.create) discovery.close();
      if (c.result != null || c.error.isNotEmpty) {
        aim.pause();
        calibrated = false;
      }
      if (c.error.isNotEmpty || c.joined) busy = false;
      refresh();
    };
    try {
      if (widget.create) {
        // Bind to all IPv4 interfaces so Wi-Fi & hotspot clients always reach the host.
        await c.create(addr, _approve,
            bindAddress: InternetAddress.anyIPv4, duel: widget.duel);
        if (mounted) await discovery.start(refresh, host: c.host);
      } else {
        await c.join(addr, code.text.trim(), roomId: selected, port: port);
      }
    } on SocketException {
      issue = 'Check Wi-Fi access or switch to a mobile hotspot.';
      busy = false;
      refresh();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    client?.host?.pause(state != AppLifecycleState.resumed);
    if (state != AppLifecycleState.resumed) {
      aim.pause();
    } else if (calibrated) {
      aim.resume();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _entrance.dispose();
    _pulse.dispose();
    discovery.close();
    if (kProfileMode && client?.meter != null) {
      debugPrint('Siege guest ${client!.meter!.summary()}');
    }
    client?.close();
    aim.dispose();
    ip.dispose();
    code.dispose();
    name.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------- UI helpers

  /// Staggered fade + rise entrance. [index] orders the sections; the
  /// controller runs once, so roster refreshes never replay it.
  Widget _enter(int index, Widget child) {
    final start = (index * 0.09).clamp(0.0, 0.65);
    final anim = CurvedAnimation(
        parent: _entrance,
        curve: Interval(start, math.min(1.0, start + 0.45),
            curve: Curves.easeOutCubic));
    return AnimatedBuilder(
      animation: anim,
      builder: (_, inner) => Opacity(
        opacity: anim.value,
        child: Transform.translate(
            offset: Offset(0, 18 * (1 - anim.value)), child: inner),
      ),
      child: child,
    );
  }

  Widget _panel({required Widget child, EdgeInsets? padding}) => Container(
        padding: padding ?? const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _kPanel.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _kPanelEdge),
          boxShadow: const [
            BoxShadow(
                color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 8))
          ],
        ),
        child: child,
      );

  /// Mode banner: ROOM DUEL 2-4 (red/gold) or SQUAD DEFENSE (green/sky),
  /// with the shield logo and a live player-count chip.
  Widget _modeBanner({required bool duel, String? trailing}) {
    final accent = duel ? _kRed : _kNeon;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.30),
            const Color(0xFF142238),
            _kPanel,
          ],
        ),
        border: Border.all(color: accent.withValues(alpha: 0.65), width: 1.2),
        boxShadow: [
          BoxShadow(
              color: accent.withValues(alpha: 0.25),
              blurRadius: 22,
              offset: const Offset(0, 6))
        ],
      ),
      child: Row(children: [
        Image.asset('assets/images/logo.png',
            height: 52,
            errorBuilder: (_, __, ___) =>
                Icon(Icons.shield, size: 44, color: accent)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(duel ? 'ROOM DUEL 2-4' : 'SQUAD DEFENSE',
                    style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.6,
                        color: Colors.white)),
                const SizedBox(height: 2),
                Text(
                    duel
                        ? 'Last alive wins the round'
                        : 'Defend the table together',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: _kGold)),
              ]),
        ),
        Icon(duel ? Icons.bolt : Icons.shield, color: accent, size: 26),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF0B1220),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: accent.withValues(alpha: 0.7)),
            ),
            child: Text(trailing,
                style: TextStyle(
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                    color: accent)),
          ),
        ],
      ]),
    );
  }

  /// Big gradient action button. When [glow] is true it breathes with the
  /// shared pulse (used for START MATCH once everyone is ready).
  Widget _glowButton({
    required String label,
    required VoidCallback? onPressed,
    required List<Color> colors,
    Color foreground = Colors.white,
    double height = 54,
    double fontSize = 16,
    IconData? icon,
    bool glow = false,
  }) {
    final enabled = onPressed != null;
    Widget button(double t) => Container(
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: enabled
                    ? colors
                    : const [Color(0xFF263449), Color(0xFF1A2739)]),
            boxShadow: enabled
                ? [
                    BoxShadow(
                        color: colors.last
                            .withValues(alpha: glow ? 0.35 + 0.35 * t : 0.35),
                        blurRadius: glow ? 16 + 14 * t : 16,
                        offset: const Offset(0, 5))
                  ]
                : null,
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onPressed,
              child: Center(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (icon != null) ...[
                    Icon(icon,
                        size: fontSize + 3,
                        color: enabled ? foreground : _kMuted),
                    const SizedBox(width: 8),
                  ],
                  Text(label,
                      style: TextStyle(
                          fontSize: fontSize,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.3,
                          color: enabled ? foreground : _kMuted)),
                ]),
              ),
            ),
          ),
        );
    if (!glow || !enabled) return button(0);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (_, __) => Transform.scale(
            scale: 1 + 0.015 * _pulse.value, child: button(_pulse.value)),
      ),
    );
  }

  Widget field(TextEditingController control, String label,
          {bool digits = false, IconData? icon}) =>
      Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: TextField(
              controller: control,
              maxLength: digits ? 6 : 16,
              keyboardType: digits ? TextInputType.number : TextInputType.text,
              style: const TextStyle(
                  fontWeight: FontWeight.w700, letterSpacing: 0.4),
              decoration: InputDecoration(
                  labelText: label,
                  labelStyle: const TextStyle(color: _kMuted),
                  prefixIcon:
                      icon == null ? null : Icon(icon, color: _kSky, size: 20),
                  filled: true,
                  fillColor: const Color(0xFF0D1930),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: _kPanelEdge)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: _kPanelEdge)),
                  focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: _kNeon, width: 1.6)),
                  counterText: ''),
              onChanged: (_) {
                if (control == ip) {
                  selected = '';
                  port = tcpPort;
                }
              }));

  Widget setup() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _enter(0, _modeBanner(duel: widget.duel)),
        const SizedBox(height: 14),
        _enter(
            1,
            _panel(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  const Row(children: [
                    Icon(Icons.wifi, color: _kNeon, size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                          '2–4 players on the same Wi-Fi router (or host mobile hotspot).',
                          style: TextStyle(color: Color(0xFFCBD5E1))),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  field(name, 'Call sign', icon: Icons.person),
                  if (widget.create) ...[
                    const SizedBox(height: 6),
                    const Text('Host Wi-Fi / hotspot IP (shared automatically):',
                        style: TextStyle(color: _kMuted)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      for (final a in addresses)
                        ChoiceChip(
                            label: Text(a),
                            selected: ip.text == a,
                            selectedColor: _kNeon.withValues(alpha: 0.25),
                            backgroundColor: const Color(0xFF0D1930),
                            side: BorderSide(
                                color: ip.text == a ? _kNeon : _kPanelEdge),
                            labelStyle: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: ip.text == a ? _kNeon : _kMuted),
                            onSelected: (_) => setState(() => ip.text = a))
                    ]),
                    TextButton.icon(
                        onPressed: _interfaces,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Refresh Wi-Fi IP')),
                  ] else ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(Icons.radar, color: _kNeon, size: 18),
                        const SizedBox(width: 8),
                        const Text('NEARBY ROOMS',
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.1,
                                color: _kNeon)),
                        const Spacer(),
                        if (discovery.rooms.isEmpty)
                          const SizedBox(
                              width: 14,
                              height: 14,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (discovery.rooms.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                            'Searching Wi-Fi… Ask the host to tap Create room first, or enter IP below.',
                            style: TextStyle(color: _kMuted)),
                      )
                    else
                      for (final room in discovery.rooms.values)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Container(
                            decoration: BoxDecoration(
                              color: selected == room['roomId']
                                  ? const Color(0xFF1A3248)
                                  : const Color(0xFF0D1930),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: selected == room['roomId']
                                      ? _kNeon
                                      : _kPanelEdge),
                            ),
                            child: ListTile(
                              leading: const CircleAvatar(
                                backgroundColor: Color(0xFF142238),
                                child:
                                    Icon(Icons.sports_esports, color: _kGold),
                              ),
                              title: Text(
                                  "${room['displayName']} • ${4 - (room['slots'] as int)}/4 players",
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800)),
                              subtitle: Text(
                                  (room['delay'] as int) >= 0
                                      ? "${room['ip']} · ${room['delay']} ms"
                                      : "${room['ip']} · nearby",
                                  style: const TextStyle(color: _kMuted)),
                              trailing: FilledButton(
                                style: FilledButton.styleFrom(
                                    backgroundColor: _kNeon,
                                    foregroundColor: const Color(0xFF07131A)),
                                onPressed: room['slots'] == 0
                                    ? null
                                    : () => _enterRoomDialog(room),
                                child: const Text('ENTER',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w900)),
                              ),
                              onTap: room['slots'] == 0
                                  ? null
                                  : () => _enterRoomDialog(room),
                            ),
                          ),
                        ),
                    const Divider(height: 24, color: _kPanelEdge),
                    const Text('Or enter host IP & code manually:',
                        style: TextStyle(color: _kMuted)),
                    if (discovery.issue.isNotEmpty) Text(discovery.issue),
                    field(ip, 'Host IPv4', icon: Icons.router),
                    field(code, 'Six-digit room code',
                        digits: true, icon: Icons.pin),
                  ],
                ]))),
        const SizedBox(height: 14),
        if (busy)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: LinearProgressIndicator(color: _kNeon),
          ),
        if (client?.error.isNotEmpty ?? false)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(client!.error,
                style: const TextStyle(color: Colors.redAccent)),
          ),
        if (issue.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child:
                Text(issue, style: const TextStyle(color: Colors.amber)),
          ),
        _enter(
            2,
            _glowButton(
              label: busy
                  ? 'Connecting…'
                  : widget.create
                      ? 'Create room'
                      : 'Join room',
              icon: widget.create ? Icons.add_circle : Icons.login,
              colors: const [Color(0xFF1ED67E), _kNeon],
              foreground: const Color(0xFF07131A),
              height: 56,
              glow: !busy,
              onPressed: busy
                  ? null
                  : () async {
                      await client?.close();
                      if (mounted) connect();
                    },
            )),
      ]);

  /// One player slot (0-3). Occupied slots glow in the player's colour and
  /// pulse when READY; empty slots are dashed "WAITING FOR PLAYER..." cards.
  /// AnimatedSwitcher animates join / ready / leave transitions.
  Widget _playerSlot(Client c, int slot, {bool showTeam = false}) {
    final matches = c.roster.where((p) => p['id'] == slot);
    final p = matches.isEmpty ? null : matches.first;
    final color = _kPlayerColors[slot];
    final Widget card;
    if (p == null) {
      card = RepaintBoundary(
        key: ValueKey('empty-$slot'),
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (_, __) => CustomPaint(
            painter: _DashedBorderPainter(
                color: _kMuted.withValues(alpha: 0.35 + 0.3 * _pulse.value)),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF0D1930).withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(18),
              ),
              padding: const EdgeInsets.all(12),
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.person_add_alt,
                        color: _kMuted.withValues(
                            alpha: 0.5 + 0.4 * _pulse.value),
                        size: 26),
                    const SizedBox(height: 6),
                    const Text('WAITING FOR PLAYER...',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.0,
                            color: _kMuted)),
                    const SizedBox(height: 2),
                    Text('SLOT ${slot + 1} · TAG #$slot',
                        style: const TextStyle(
                            fontSize: 9,
                            letterSpacing: 0.8,
                            color: Color(0xFF64748B))),
                  ]),
            ),
          ),
        ),
      );
    } else {
      final ready = p['ready'] == true;
      final online = p['online'] != false;
      card = RepaintBoundary(
        key: ValueKey('player-$slot-${p['name']}-$ready-$online'),
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (_, inner) => Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  color.withValues(alpha: ready ? 0.30 : 0.14),
                  const Color(0xFF101E33),
                ],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                  color: ready
                      ? color.withValues(alpha: 0.65 + 0.35 * _pulse.value)
                      : _kPanelEdge,
                  width: ready ? 1.8 : 1.0),
              boxShadow: ready
                  ? [
                      BoxShadow(
                          color: color.withValues(
                              alpha: 0.20 + 0.25 * _pulse.value),
                          blurRadius: 14 + 8 * _pulse.value,
                          offset: const Offset(0, 4))
                    ]
                  : null,
            ),
            padding: const EdgeInsets.all(12),
            child: inner,
          ),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF0B1220),
                      border: Border.all(color: color, width: 2.2),
                      boxShadow: [
                        BoxShadow(
                            color: color.withValues(alpha: 0.45),
                            blurRadius: 10)
                      ],
                    ),
                    child: Icon(_kPlayerIcons[slot], color: color, size: 20),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                        showTeam
                            ? "${p['name']}  •  ${slot.isEven ? 'ALPHA' : 'BRAVO'}"
                            : "${p['name']}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 13.5)),
                  ),
                ]),
                const SizedBox(height: 7),
                Wrap(spacing: 5, runSpacing: 4, children: [
                  _miniBadge('TAG #$slot', color),
                  if (slot == 0) _miniBadge('HOST', _kGold),
                  if (p['id'] == c.id) _miniBadge('YOU', _kSky),
                  _miniBadge(
                      !online
                          ? 'RECONNECTING'
                          : ready
                              ? 'READY'
                              : 'NOT READY',
                      !online
                          ? Colors.redAccent
                          : ready
                              ? _kNeon
                              : _kMuted),
                ]),
                const SizedBox(height: 5),
                Text(
                    "${AimMode.values[p['mode'] as int].label} · ${p['online'] == false ? 'Reconnecting' : p['ready'] == true ? 'READY' : 'Not ready'}",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 11, color: _kMuted)),
              ]),
        ),
      );
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1).animate(anim),
            child: child),
      ),
      child: card,
    );
  }

  Widget _miniBadge(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.65)),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.7,
                color: color)),
      );

  /// Glowing room-code card with copy button (host only).
  Widget _codeCard(Client c) {
    final h = c.host!;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (_, inner) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF16243A), Color(0xFF0D1930)],
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: _kNeon.withValues(alpha: 0.45 + 0.45 * _pulse.value),
                width: 1.4),
            boxShadow: [
              BoxShadow(
                  color: _kNeon.withValues(alpha: 0.12 + 0.16 * _pulse.value),
                  blurRadius: 18 + 10 * _pulse.value,
                  offset: const Offset(0, 5))
            ],
          ),
          child: inner,
        ),
        child: Row(children: [
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('SHARE THIS CODE',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.6,
                      color: _kMuted)),
              const SizedBox(height: 2),
              SelectableText(h.code,
                  style: const TextStyle(
                      fontSize: 38,
                      height: 1.05,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 6,
                      color: _kNeon,
                      shadows: [
                        Shadow(color: Color(0x8834FFA0), blurRadius: 16)
                      ])),
              Text('Host IP: ${c.address!.address}',
                  style: const TextStyle(color: _kSky, fontSize: 12.5)),
            ]),
          ),
          IconButton(
            tooltip: 'Copy room code',
            icon: const Icon(Icons.copy, color: _kNeon),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: h.code));
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Room code copied')));
            },
          ),
        ]),
      ),
    );
  }

  Widget lobby(Client c) {
    final h = c.host;
    final duel = widget.duel || c.duelMode;
    final myEntry = c.roster.where((p) => p['id'] == c.id);
    final isReady = myEntry.isNotEmpty && myEntry.first['ready'] == true;
    final readyCount =
        c.roster.where((p) => p['online'] == true && p['ready'] == true).length;
    final allReady = c.roster.length >= 2 && readyCount == c.roster.length;

    final String startHint;
    if (c.roster.length < 2) {
      startHint = 'Waiting for at least 1 more player (2–4 players can play).';
    } else if (readyCount < c.roster.length) {
      startHint =
          'Tap READY on every phone ($readyCount/${c.roster.length} ready).';
    } else {
      startHint = 'All players ready! Host can tap START MATCH.';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _enter(0, _modeBanner(duel: duel, trailing: '${c.roster.length}/4')),
      const SizedBox(height: 12),
      _enter(
          1,
          Row(children: [
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _pulse,
                builder: (_, __) => Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _kNeon,
                    boxShadow: [
                      BoxShadow(
                          color: _kNeon.withValues(
                              alpha: 0.35 + 0.45 * _pulse.value),
                          blurRadius: 8 + 6 * _pulse.value)
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                  '${c.address!.address}:${c.port}  •  ${c.roster.length}/4  •  ${c.connection}',
                  style: const TextStyle(color: _kSky, fontSize: 12.5)),
            ),
          ])),
      if (h != null) ...[
        const SizedBox(height: 12),
        _enter(2, _codeCard(c)),
      ],
      const SizedBox(height: 14),
      _enter(
          3,
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('2–4 players • Play together on Wi-Fi (2 players minimum)',
                style: TextStyle(color: Color(0xFFCBD5E1))),
            if (duel)
              const Padding(
                padding: EdgeInsets.only(top: 5),
                child: Text('ROOM DUEL: 2-3 players free-for-all, 4 players = 2v2 ALPHA vs BRAVO (friendly fire off). First team/player to 3 rounds. Face your opponent and CALIBRATE in the arena, then aim + FIRE!',
                    style: TextStyle(
                        color: _kGold,
                        fontWeight: FontWeight.w700,
                        fontSize: 12)),
              ),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final b in BlasterType.values)
                ChoiceChip(
                  label: Text('${b.label} • ${b.role}',
                      style: const TextStyle(fontSize: 11)),
                  selected: prefs.blaster == b,
                  selectedColor: _kNeon.withValues(alpha: 0.25),
                  backgroundColor: const Color(0xFF0D1930),
                  side: BorderSide(
                      color: prefs.blaster == b ? _kNeon : _kPanelEdge),
                  labelStyle: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: prefs.blaster == b ? _kNeon : _kMuted),
                  onSelected: (_) {
                    prefs.blaster = b;
                    prefs.save();
                    refresh();
                  },
                ),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final m in ArenaMap.all)
                ChoiceChip(
                  avatar: Icon(m.icon, size: 14, color: m.accent),
                  label: Text(m.name, style: const TextStyle(fontSize: 10.5)),
                  selected: prefs.arenaMapIndex == m.index,
                  selectedColor: m.accent.withValues(alpha: 0.22),
                  backgroundColor: const Color(0xFF0D1930),
                  side: BorderSide(
                      color: prefs.arenaMapIndex == m.index
                          ? m.accent
                          : _kPanelEdge),
                  onSelected: (_) {
                    prefs.arenaMapIndex = m.index;
                    prefs.save();
                    refresh();
                  },
                ),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              const Icon(Icons.sports_esports, color: _kSky, size: 17),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                    'Loadout: ${prefs.blaster.label} (${prefs.blaster.role})',
                    style: const TextStyle(color: _kSky, fontSize: 12.5)),
              ),
              _miniBadge('$readyCount/${c.roster.length} READY',
                  allReady ? _kNeon : _kGold),
            ]),
            if (discovery.issue.isNotEmpty) Text(discovery.issue),
          ])),
      const SizedBox(height: 12),
      // 2x2 player-slot arena.
      _enter(
          4,
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.42,
            children: [
              for (var slot = 0; slot < 4; slot++)
                _playerSlot(c, slot, showTeam: duel && c.roster.length == 4)
            ],
          )),
      const SizedBox(height: 12),
      // Segmented ready progress.
      _enter(
          5,
          Row(children: [
            for (var i = 0; i < 4; i++) ...[
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 450),
                  curve: Curves.easeOut,
                  height: 7,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: i < readyCount
                        ? _kNeon
                        : i < c.roster.length
                            ? _kGold.withValues(alpha: 0.55)
                            : const Color(0xFF1E2F47),
                    boxShadow: i < readyCount
                        ? const [
                            BoxShadow(color: Color(0x6634FFA0), blurRadius: 8)
                          ]
                        : null,
                  ),
                ),
              ),
              if (i < 3) const SizedBox(width: 6),
            ],
          ])),
      if (!c.locked) ...[
        const SizedBox(height: 16),
        _enter(
            6,
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('AIM MODE',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.6,
                      color: _kMuted)),
              const SizedBox(height: 7),
              Wrap(spacing: 7, runSpacing: 7, children: [
                for (final mode in AimMode.values)
                  ChoiceChip(
                      label: Text(mode.label),
                      selected: prefs.mode == mode,
                      selectedColor: _kSky.withValues(alpha: 0.28),
                      backgroundColor: const Color(0xFF0D1930),
                      side: BorderSide(
                          color: prefs.mode == mode ? _kSky : _kPanelEdge),
                      labelStyle: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: prefs.mode == mode ? _kSky : _kMuted),
                      onSelected: (_) {
                        prefs.mode = mode;
                        prefs.save();
                        c.mode = mode.index;
                        aim.pause();
                        c.ready(calibrated, isReady);
                        refresh();
                      })
              ]),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: (allReady ? _kNeon : _kSky).withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color:
                          (allReady ? _kNeon : _kSky).withValues(alpha: 0.45)),
                ),
                child: Row(children: [
                  Icon(allReady ? Icons.emoji_events : Icons.hourglass_top,
                      size: 18, color: allReady ? _kNeon : _kSky),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(startHint,
                        style: TextStyle(
                            color: allReady ? _kNeon : const Color(0xFF93C5FD),
                            fontWeight: FontWeight.w700)),
                  ),
                ]),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    style: _glassButtonStyle(),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => RegistrationScreen(playerId: c.id),
                      ),
                    ),
                    icon: const Icon(Icons.qr_code_2, size: 16),
                    label: const Text('Register tag'),
                  ),
                  OutlinedButton.icon(
                    style: _glassButtonStyle(),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const ArenaCalibrationScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.grid_on, size: 16),
                    label: const Text('Arena & cover'),
                  ),
                  OutlinedButton.icon(
                    style: _glassButtonStyle(),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const MarkerArScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.qr_code_scanner, size: 16),
                    label: const Text('Camera AR'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: _glassButtonStyle(height: 52),
                      onPressed: () async {
                        c.ready(false, false);
                        final done = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    GameScreen(calibration: true, aim: aim)));
                        if (!mounted) return;
                        calibrated = done == true;
                        c.mode = prefs.mode.index;
                        c.ready(calibrated, calibrated);
                        refresh();
                      },
                      child: Text(calibrated ? 'Test aim ✓' : 'Test aim'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _glowButton(
                      label: isReady ? 'UNREADY' : 'READY',
                      icon: isReady ? Icons.close : Icons.check_circle,
                      height: 52,
                      colors: isReady
                          ? const [Color(0xFFB45309), _kGold]
                          : const [Color(0xFF1ED67E), _kNeon],
                      foreground: const Color(0xFF07131A),
                      glow: !isReady,
                      onPressed: () {
                        calibrated = true;
                        c.mode = prefs.mode.index;
                        c.ready(true, !isReady);
                      },
                    ),
                  ),
                ],
              ),
              if (h != null) ...[
                const SizedBox(height: 12),
                _glowButton(
                  label: 'START MATCH',
                  icon: h.canStart ? Icons.play_arrow : Icons.lock,
                  height: 60,
                  fontSize: 18,
                  colors: const [Color(0xFFFF7A1A), _kRed],
                  glow: h.canStart,
                  onPressed: h.canStart ? h.start : null,
                ),
              ],
            ])),
      ] else
        Center(
            child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (_, __) => Transform.scale(
                scale: 1 + 0.04 * _pulse.value,
                child: Text(
                    c.suspended ? 'Host paused' : 'Starting in ${c.countdown}',
                    style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                        color: _kGold,
                        shadows: [
                          Shadow(color: Color(0x88FACC15), blurRadius: 18)
                        ])),
              ),
            ),
          ),
        ))
    ]);
  }

  ButtonStyle _glassButtonStyle({double height = 44}) =>
      OutlinedButton.styleFrom(
        foregroundColor: _kSky,
        backgroundColor: const Color(0xFF0D1930).withValues(alpha: 0.8),
        side: const BorderSide(color: _kPanelEdge),
        minimumSize: Size(48, height),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
      );

  Widget results(Client c) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _enter(0, _modeBanner(duel: widget.duel || c.duelMode)),
        const SizedBox(height: 16),
        _enter(
            1,
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(c.result!['reason'] as String,
                  style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      color: _kGold,
                      shadows: [
                        Shadow(color: Color(0x66FACC15), blurRadius: 16)
                      ])),
              const SizedBox(height: 4),
              Text('Team score ${c.view.score}   •   Base ${c.view.hp} HP',
                  style: const TextStyle(color: _kSky, fontSize: 15)),
            ])),
        const SizedBox(height: 12),
        for (final data in ((c.result!['players'] as List<dynamic>)
                .cast<List<dynamic>>()
              ..sort((a, b) => (b[2] as int).compareTo(a[2] as int))))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _resultTile(c, data.cast<int>()),
          ),
        if (c.host != null)
          _glowButton(
              label: 'Rematch',
              icon: Icons.replay,
              colors: const [Color(0xFFFF7A1A), _kRed],
              glow: true,
              onPressed: c.host!.rematch)
        else
          const Text('Rematch when the host reopens the lobby.',
              style: TextStyle(color: _kMuted)),
      ]);

  Widget _resultTile(Client c, List<int> row) {
    // A player who left after END is gone from the roster; never crash.
    final matches = c.roster.where((p) => p['id'] == row.first);
    final name = matches.isEmpty ? 'Player ${row.first}' : matches.first['name'];
    final accuracy = row[5] == 0 ? 0 : (100 * row[6] / row[5]).round();
    final badge = row[4] > 0
        ? 'Armor breaker'
        : row[3] > 0
            ? 'Wingmate'
            : row[2] > 0
                ? 'Defender'
                : row[6] > 0
                    ? 'On target'
                    : '';
    final color = _kPlayerColors[row.first.clamp(0, 3)];
    return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            color.withValues(alpha: 0.18),
            const Color(0xFF101E33),
          ]),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        padding: const EdgeInsets.all(14),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(_kPlayerIcons[row.first.clamp(0, 3)], color: color, size: 19),
            const SizedBox(width: 8),
            Expanded(
              child: Text('$name  $badge',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w900)),
            ),
            _miniBadge('$accuracy%', color),
          ]),
          const SizedBox(height: 6),
          Text('${row[2]} kills  •  ${row[3]} assists  •  ${row[4]} breaks',
              style: const TextStyle(color: Color(0xFFCBD5E1))),
          Text('$accuracy% accuracy  (${row[6]}/${row[5]})',
              style: const TextStyle(color: _kMuted)),
        ]));
  }

  @override
  Widget build(BuildContext context) {
    final c = client;
    if (c != null &&
        c.joined &&
        c.error.isEmpty &&
        c.started &&
        c.result == null) {
      return Stack(fit: StackFit.expand, children: [
        if (widget.duel || c.duelMode)
          DuelArenaScreen(key: ValueKey('duel-${c.match}'), client: c)
        else
          GameScreen(key: ValueKey(c.match), aim: aim, match: c),
        if (c.paused)
          ColoredBox(
              color: const Color(0xaa0b1220),
              child: Center(
                  child: Text(
                      c.suspended
                          ? 'Host paused'
                          : c.countdown > 0
                              ? 'Resuming in ${c.countdown}'
                              : 'Reconnecting…',
                      style: Theme.of(context).textTheme.headlineSmall)))
      ]);
    }
    final phase = (c == null || !c.joined)
        ? 'setup'
        : c.error.isNotEmpty
            ? 'error'
            : c.result != null
                ? 'results'
                : 'lobby';
    return Scaffold(
        backgroundColor: _kBg,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
                c?.joined == true
                    ? ((widget.duel || c?.duelMode == true)
                        ? 'Room Duel'
                        : 'Squad Defense')
                    : widget.create
                        ? (widget.duel ? 'Host Room Duel' : 'Create room')
                        : 'Join room',
                style: const TextStyle(
                    fontWeight: FontWeight.w900, letterSpacing: 1.0)),
            actions: [
              IconButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                      builder: (_) => const DiagnosticsScreen()),
                ),
                icon: const Icon(Icons.memory),
                tooltip: 'Device & Wi-Fi diagnostics',
              ),
            ]),
        body: Stack(fit: StackFit.expand, children: [
          // Animated arena backdrop: one cheap CustomPainter (~50 line/circle
          // primitives, no blur, no images), isolated in a RepaintBoundary.
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (_, __) => CustomPaint(
                  painter: _LobbyBackgroundPainter(t: _pulse.value)),
            ),
          ),
          SafeArea(
              child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 64, 18, 18),
                  children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 450),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                              begin: const Offset(0, 0.03), end: Offset.zero)
                          .animate(anim),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(phase),
                    child: phase == 'setup'
                        ? setup()
                        : phase == 'error'
                            ? _panel(
                                child: Text(c!.error,
                                    style: const TextStyle(
                                        color: Colors.redAccent)))
                            : phase == 'results'
                                ? results(c!)
                                : lobby(c!),
                  ),
                ),
                const SizedBox(height: 10),
                TextButton.icon(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.exit_to_app, size: 17),
                    label: const Text('Leave'),
                    style: TextButton.styleFrom(foregroundColor: _kMuted)),
              ])),
        ]));
  }
}

/// Animated lobby backdrop: deep-navy gradient, tactical grid, and two slow
/// neon auras that breathe with the shared pulse. Deliberately cheap: plain
/// lines/circles with gradient fills, no MaskFilter blur, no assets.
class _LobbyBackgroundPainter extends CustomPainter {
  const _LobbyBackgroundPainter({required this.t});

  /// Breathing phase 0..1 from the shared pulse controller.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0E1B30), _kBg, Color(0xFF070D18)],
          ).createShader(rect));

    final r1 = 225 + 30 * t;
    final aura = Paint()
      ..shader = RadialGradient(colors: [
        _kNeon.withValues(alpha: 0.10 + 0.07 * t),
        _kNeon.withValues(alpha: 0),
      ]).createShader(
          Rect.fromCircle(center: Offset(size.width * 0.85, 90), radius: r1));
    canvas.drawCircle(Offset(size.width * 0.85, 90), r1, aura);
    final r2 = 245 + 30 * (1 - t);
    final aura2 = Paint()
      ..shader = RadialGradient(colors: [
        _kRed.withValues(alpha: 0.09 + 0.06 * (1 - t)),
        _kRed.withValues(alpha: 0),
      ]).createShader(Rect.fromCircle(
          center: Offset(size.width * 0.08, size.height * 0.82), radius: r2));
    canvas.drawCircle(Offset(size.width * 0.08, size.height * 0.82), r2, aura2);

    final grid = Paint()
      ..color = const Color(0xFF1D3552).withValues(alpha: 0.45)
      ..strokeWidth = 1;
    const step = 34.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    // Diagonal accent sweep.
    final sweep = Paint()
      ..color = _kNeon.withValues(alpha: 0.05)
      ..strokeWidth = 46;
    canvas.drawLine(Offset(-60, size.height * 0.72),
        Offset(size.width * 0.7, -40), sweep);
  }

  @override
  bool shouldRepaint(covariant _LobbyBackgroundPainter oldDelegate) =>
      oldDelegate.t != t;
}

/// Dashed rounded-rect border for empty player slots.
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final rrect = RRect.fromRectAndRadius(
        Offset.zero & size, const Radius.circular(18));
    final path = Path()..addRRect(rrect);
    const dash = 7.0;
    const gap = 5.0;
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final end = math.min(dist + dash, metric.length);
        canvas.drawPath(metric.extractPath(dist, end), paint);
        dist = end + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color;
}
