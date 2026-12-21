import 'package:flutter/foundation.dart' show kProfileMode;
import '../network/meter.dart';
import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../network/client.dart';
import '../network/discovery.dart';
import '../network/protocol.dart';
import '../services/aim_service.dart';
import '../services/settings.dart';
import 'game_screen.dart';

class RoomScreen extends StatefulWidget {
  const RoomScreen({super.key, required this.create});
  final bool create;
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
    try {
      final items = await NetworkInterface.list(type: InternetAddressType.IPv4);
      if (!mounted) return;
      addresses = [
        for (final item in items)
          for (final a in item.addresses) a.address
      ];
      if (addresses.isNotEmpty) ip.text = addresses.first;
      issue =
          addresses.isEmpty ? 'Connect to Wi-Fi or enable your hotspot.' : '';
    } on SocketException {
      issue = 'Local network unavailable.';
    }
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
          return AlertDialog(title: Text('Admit $guest?'), actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Decline')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Admit'))
          ]);
        });
    timeout?.cancel();
    return result ?? false;
  }

  Future<void> connect() async {
    final addr = InternetAddress.tryParse(ip.text.trim());
    if (addr == null ||
        addr.type != InternetAddressType.IPv4 ||
        !nameOk(name.text) ||
        (!widget.create && !RegExp(r'^\d{6}$').hasMatch(code.text))) {
      setState(() => issue = 'Check IPv4, call sign and six-digit code.');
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
        await c.create(addr, _approve);
        if (mounted) await discovery.start(refresh, host: c.host);
      } else {
        await c.join(addr, code.text, roomId: selected, port: port);
      }
    } on SocketException {
      issue = 'Check network access or switch to a private hotspot.';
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
            'Use the same private Wi-Fi, or join the host’s hotspot in Android settings.'),
        field(name, 'Call sign'),
        if (widget.create) ...[
          const Text('Choose the phone’s Wi-Fi or hotspot address.'),
          Wrap(spacing: 8, children: [
            for (final a in addresses)
              ChoiceChip(
                  label: Text(a),
                  selected: ip.text == a,
                  onSelected: (_) => setState(() => ip.text = a))
          ]),
          TextButton(
              onPressed: _interfaces, child: const Text('Refresh addresses'))
        ] else ...[
          for (final room in discovery.rooms.values)
            ListTile(
                title: Text(
                    "${room['displayName']} • ${4 - (room['slots'] as int)}/4"),
                subtitle: Text("${room['ip']} · ${room['delay']} ms"),
                enabled: room['slots'] != 0,
                onTap: () {
                  setState(() {
                    ip.text = room['ip'] as String;
                    port = room['port'] as int;
                    selected = room['roomId'] as String;
                  });
                }),
          Text(discovery.issue.isEmpty
              ? 'No listing? Try the host IP.'
              : discovery.issue),
          field(ip, 'Host IPv4'),
          field(code, 'Six-digit room code', digits: true),
          const Text(
              'If the router isolates devices, manual IP also fails. Try a private hotspot.'),
        ],
        if (busy) const LinearProgressIndicator(),
        if (client?.error.isNotEmpty ?? false) Text(client!.error),
        if (issue.isNotEmpty) Text(issue),
        FilledButton(
            onPressed: busy
                ? null
                : () async {
                    await client?.close();
                    if (mounted) connect();
                  },
            child: Text(busy
                ? 'Connecting…'
                : widget.create
                    ? 'Create room'
                    : 'Join room')),
      ]);
  Widget lobby(Client c) {
    final h = c.host;
    final ready = c.roster.any((p) => p['id'] == c.id && p['ready'] == true);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
          '${c.address!.address}:${c.port}  •  ${c.roster.length}/4  •  ${c.connection}'),
      if (h != null)
        SelectableText('Code  ${h.code}',
            style: Theme.of(context).textTheme.headlineSmall),
      const Text('Four players • experimental'),
      if (discovery.issue.isNotEmpty) Text(discovery.issue),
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
            title: Text(p['name'] as String),
            subtitle: Text(
                "${AimMode.values[p['mode'] as int].label} · ${p['online'] == false ? 'Reconnecting' : p['ready'] == true ? 'Ready' : 'Online'}")),
      if (!c.locked) ...[
        Wrap(spacing: 6, children: [
          for (final mode in AimMode.values)
            ChoiceChip(
                label: Text(mode.label),
                selected: prefs.mode == mode,
                onSelected: (_) {
                  prefs.mode = mode;
                  prefs.save();
                  c.mode = mode.index;
                  calibrated = false;
                  aim.pause();
                  c.ready(false, false);
                  refresh();
                })
        ]),
        OutlinedButton(
            onPressed: () async {
              c.ready(false, false);
              final done = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                      builder: (_) => GameScreen(calibration: true, aim: aim)));
              if (!mounted) return;
              calibrated = done == true;
              c.mode = prefs.mode.index;
              c.ready(calibrated, false);
              refresh();
            },
            child: Text(calibrated ? 'Aim set • Test again' : 'Test aim')),
        FilledButton(
            onPressed: calibrated ? () => c.ready(true, !ready) : null,
            child: Text(ready ? 'Unready' : 'Ready')),
        if (h != null)
          FilledButton(
              onPressed: h.canStart ? h.start : null,
              child: const Text('Start match')),
      ] else
        Center(
            child: Text(
                c.suspended ? 'Host paused' : 'Starting in ${c.countdown}',
                style: Theme.of(context).textTheme.headlineMedium))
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
                ? 'Squad Defense'
                : widget.create
                    ? 'Create room'
                    : 'Join room')),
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
