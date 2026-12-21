import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show kProfileMode;
import 'package:material_ui/material_ui.dart';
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

class RoomScreen extends StatefulWidget {
  const RoomScreen({super.key, required this.create, this.duel = false});
  final bool create;
  final bool duel;
  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> with WidgetsBindingObserver {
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
    final entered = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final ctrl = TextEditingController(text: code.text);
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

  Widget field(TextEditingController control, String label,
          {bool digits = false}) =>
      Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: TextField(
              controller: control,
              maxLength: digits ? 6 : 16,
              keyboardType: digits ? TextInputType.number : TextInputType.text,
              decoration: InputDecoration(
                  labelText: label,
                  border: const OutlineInputBorder(),
                  counterText: ''),
              onChanged: (_) {
                if (control == ip) {
                  selected = '';
                  port = tcpPort;
                }
              }));

  Widget setup() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text(
            '2–4 players on the same Wi-Fi router (or host mobile hotspot).'),
        const SizedBox(height: 6),
        field(name, 'Call sign'),
        if (widget.create) ...[
          const SizedBox(height: 6),
          const Text('Host Wi-Fi / hotspot IP (shared automatically):'),
          Wrap(spacing: 8, children: [
            for (final a in addresses)
              ChoiceChip(
                  label: Text(a),
                  selected: ip.text == a,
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
              const Text('NEARBY ROOMS',
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                      color: Color(0xFF34FFA0))),
              const Spacer(),
              if (discovery.rooms.isEmpty)
                const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          const SizedBox(height: 6),
          if (discovery.rooms.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                  'Searching Wi-Fi… Ask the host to tap Create room first, or enter IP below.'),
            )
          else
            for (final room in discovery.rooms.values)
              Card(
                color: selected == room['roomId']
                    ? const Color(0xFF1A3248)
                    : const Color(0xFF121C2E),
                child: ListTile(
                  title: Text(
                      "${room['displayName']} • ${4 - (room['slots'] as int)}/4 players"),
                  subtitle: Text((room['delay'] as int) >= 0
                      ? "${room['ip']} · ${room['delay']} ms"
                      : "${room['ip']} · nearby"),
                  trailing: FilledButton(
                    onPressed: room['slots'] == 0
                        ? null
                        : () => _enterRoomDialog(room),
                    child: const Text('ENTER'),
                  ),
                  onTap: room['slots'] == 0
                      ? null
                      : () => _enterRoomDialog(room),
                ),
              ),
          const Divider(height: 24),
          const Text('Or enter host IP & code manually:',
              style: TextStyle(color: Color(0xFF94A3B8))),
          if (discovery.issue.isNotEmpty) Text(discovery.issue),
          field(ip, 'Host IPv4'),
          field(code, 'Six-digit room code', digits: true),
        ],
        const SizedBox(height: 8),
        if (busy) const LinearProgressIndicator(),
        if (client?.error.isNotEmpty ?? false)
          Text(client!.error, style: const TextStyle(color: Colors.redAccent)),
        if (issue.isNotEmpty)
          Text(issue, style: const TextStyle(color: Colors.amber)),
        const SizedBox(height: 8),
        FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF34FFA0),
                foregroundColor: const Color(0xFF07131A),
                minimumSize: const Size(48, 52)),
            onPressed: busy
                ? null
                : () async {
                    await client?.close();
                    if (mounted) connect();
                  },
            child: Text(
                busy
                    ? 'Connecting…'
                    : widget.create
                        ? 'Create room'
                        : 'Join room',
                style: const TextStyle(
                    fontWeight: FontWeight.w900, letterSpacing: 1.0))),
      ]);

  Widget lobby(Client c) {
    final h = c.host;
    final myEntry = c.roster.where((p) => p['id'] == c.id);
    final isReady = myEntry.isNotEmpty && myEntry.first['ready'] == true;
    final readyCount =
        c.roster.where((p) => p['online'] == true && p['ready'] == true).length;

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
      Text(
          '${c.address!.address}:${c.port}  •  ${c.roster.length}/4  •  ${c.connection}'),
      if (h != null)
        Card(
          color: const Color(0xFF16243A),
          margin: const EdgeInsets.symmetric(vertical: 10),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('SHARE THIS CODE',
                    style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1.2,
                        color: Color(0xFF94A3B8))),
                const SizedBox(height: 4),
                SelectableText(h.code,
                    style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 4,
                        color: Color(0xFF34FFA0))),
                Text('Host IP: ${c.address!.address}'),
              ],
            ),
          ),
        ),
      const Text('2–4 players • Play together on Wi-Fi (2 players minimum)',
          style: TextStyle(color: Color(0xFFCBD5E1))),
      if (widget.duel || c.duelMode)
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('ROOM DUEL: 2-4 players fight, last alive wins the round. Wear/hold your tag (host #0, others #1 #2 #3), ready up, host starts!',
              style: TextStyle(
                  color: Color(0xFFFACC15),
                  fontWeight: FontWeight.w700,
                  fontSize: 12)),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text('Loadout: ${prefs.blaster.label} (${prefs.blaster.role})',
            style: const TextStyle(color: Color(0xFF7DD3FC), fontSize: 12)),
      ),
      if (discovery.issue.isNotEmpty) Text(discovery.issue),
      const SizedBox(height: 6),
      for (final p in c.roster)
        ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
                const [
                  Icons.circle,
                  Icons.square,
                  Icons.star,
                  Icons.diamond
                ][p['id'] as int],
                color: const [
                  Colors.greenAccent,
                  Colors.amber,
                  Colors.lightBlueAccent,
                  Colors.pinkAccent
                ][p['id'] as int]),
            title: Text(
                "${p['name']}  •  ${(p['id'] as int).isEven ? 'ALPHA' : 'BRAVO'}"),
            subtitle: Text(
                "${AimMode.values[p['mode'] as int].label} · ${p['online'] == false ? 'Reconnecting' : p['ready'] == true ? 'READY' : 'Not ready'}")),
      if (!c.locked) ...[
        const SizedBox(height: 6),
        Wrap(spacing: 6, children: [
          for (final mode in AimMode.values)
            ChoiceChip(
                label: Text(mode.label),
                selected: prefs.mode == mode,
                onSelected: (_) {
                  prefs.mode = mode;
                  prefs.save();
                  c.mode = mode.index;
                  aim.pause();
                  c.ready(calibrated, isReady);
                  refresh();
                })
        ]),
        const SizedBox(height: 10),
        Text(startHint,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF93C5FD))),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            OutlinedButton.icon(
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
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 50)),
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
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: isReady
                        ? const Color(0xFFFACC15)
                        : const Color(0xFF34FFA0),
                    foregroundColor: const Color(0xFF07131A),
                    minimumSize: const Size(48, 50)),
                onPressed: () {
                  calibrated = true;
                  c.mode = prefs.mode.index;
                  c.ready(true, !isReady);
                },
                child: Text(isReady ? 'UNREADY' : 'READY',
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, letterSpacing: 1.0)),
              ),
            ),
          ],
        ),
        if (h != null) ...[
          const SizedBox(height: 10),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFF4D2E),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 54)),
              onPressed: h.canStart ? h.start : null,
              child: const Text('START MATCH',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2))),
        ]
      ] else
        Center(
            child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
              c.suspended ? 'Host paused' : 'Starting in ${c.countdown}',
              style: Theme.of(context).textTheme.headlineMedium),
        ))
    ]);
  }

  Widget results(Client c) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(c.result!['reason'] as String,
            style: Theme.of(context).textTheme.headlineLarge),
        Text('Team score ${c.view.score}   •   Base ${c.view.hp} HP'),
        for (final data
            in (c.result!['players'] as List<dynamic>).cast<List<dynamic>>())
          _resultTile(c, data.cast<int>()),
        if (c.host != null)
          FilledButton(onPressed: c.host!.rematch, child: const Text('Rematch'))
        else
          const Text('Rematch when the host reopens the lobby.'),
      ]);

  Widget _resultTile(Client c, List<int> row) {
    final name = c.roster.firstWhere((p) => p['id'] == row.first)['name'];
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
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(14),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$name  $badge',
                  style: Theme.of(context).textTheme.titleMedium),
              Text(
                  '${row[2]} kills  •  ${row[3]} assists  •  ${row[4]} breaks'),
              Text('$accuracy% accuracy  (${row[6]}/${row[5]})'),
            ])));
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
    return Scaffold(
        appBar: AppBar(
            title: Text(c?.joined == true
                ? ((widget.duel || c?.duelMode == true) ? 'Room Duel' : 'Squad Defense')
                : widget.create
                    ? (widget.duel ? 'Host Room Duel' : 'Create room')
                    : 'Join room'),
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
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(18), children: [
          if (c == null || !c.joined)
            setup()
          else if (c.error.isNotEmpty)
            Text(c.error)
          else if (c.result != null)
            results(c)
          else
            lobby(c),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Leave'))
        ])));
  }
}
