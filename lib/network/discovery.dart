import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'host.dart';
import 'protocol.dart';

/// Lists non-loopback IPv4 addresses sorted with private Wi-Fi/hotspot subnets first.
Future<List<String>> localLanAddresses() async {
  try {
    final items = await NetworkInterface.list(type: InternetAddressType.IPv4);
    final result = <String>[];
    for (final item in items) {
      for (final a in item.addresses) {
        final ip = a.address;
        if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
        if (!result.contains(ip)) result.add(ip);
      }
    }
    int rank(String ip) {
      if (ip.startsWith('192.168.')) return 0;
      if (ip.startsWith('10.')) return 1;
      if (ip.startsWith('172.')) return 2;
      return 3;
    }

    result.sort((a, b) => rank(a).compareTo(rank(b)));
    return result;
  } on SocketException {
    return const [];
  }
}

/// Computes directed /24 broadcast addresses for each local IPv4 subnet plus 255.255.255.255.
Future<List<InternetAddress>> _broadcastTargets() async {
  final targets = <String>{'255.255.255.255'};
  for (final ip in await localLanAddresses()) {
    final parts = ip.split('.');
    if (parts.length == 4) {
      targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
    }
  }
  return [
    for (final t in targets)
      if (InternetAddress.tryParse(t) case final InternetAddress addr) addr
  ];
}

class Discovery {
  static const _channel = MethodChannel('siege/local');
  RawDatagramSocket? socket;
  Timer? timer;
  bool stopped = false;
  bool _lockHeld = false;
  final rooms = <String, Message>{};
  final watch = Stopwatch()..start();
  String issue = '';

  Future<void> _setMulticastLock(bool enable) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('multicast', enable);
      _lockHeld = enable;
    } on Object {
      return;
    }
  }

  Message _roomPacket(Host host, int echo) => {
        'type': 'ROOM',
        'v': version,
        'roomId': host.room,
        'displayName': host.players[0]?.name ?? 'Host',
        'port': host.server.port,
        'slots': host.locked ? 0 : 4 - host.players.length,
        'players': host.players.length,
        'echo': echo,
      };

  Future<void> start(void Function() changed,
      {Host? host, int port = udpPort, InternetAddress? destination}) async {
    void blocked() {
      if (stopped) return;
      issue = 'Discovery unavailable. Enter the host IP.';
      changed();
    }

    try {
      await _setMulticastLock(true);
      final udp = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4, host == null ? 0 : port,
          reuseAddress: false);
      if (stopped) {
        udp.close();
        return;
      }
      socket = udp;
      udp.broadcastEnabled = true;

      final targets = destination != null
          ? <InternetAddress>[destination]
          : await _broadcastTargets();

      void sendToTargets(List<int> bytes) {
        for (final target in targets) {
          try {
            udp.send(bytes, target, port);
          } on SocketException {
            // Keep trying remaining targets (subnet broadcast vs limited broadcast).
          }
        }
      }

      udp.listen((event) {
        if (stopped || event != RawSocketEvent.read) return;
        final d = udp.receive();
        if (d == null || d.data.length > 768) return;
        try {
          final m = jsonDecode(utf8.decode(d.data)) as Message;
          if (host != null) {
            if (m['type'] == 'SIEGE_QUERY' && !host.closed) {
              final echo = m['echo'] is int ? m['echo'] as int : -1;
              udp.send(encode(_roomPacket(host, echo)), d.address, d.port);
            }
          } else if (m['type'] == 'ROOM' &&
              nameOk(m['displayName']) &&
              m['roomId'] is String &&
              number(m['port'], 65535) &&
              number(m['slots'], 4)) {
            if (m['v'] != version) {
              issue = 'Update required';
              changed();
              return;
            }
            final now = watch.elapsedMilliseconds;
            final echo = m['echo'];
            final delay =
                (echo is int && echo >= 0 && now >= echo) ? now - echo : -1;
            if (rooms.length >= 32) rooms.remove(rooms.keys.first);
            rooms[m['roomId'] as String] = {
              ...m,
              'ip': d.address.address,
              'seen': now,
              'delay': delay,
            };
            changed();
          }
        } on Object {
          return;
        }
      }, onError: (Object _) => blocked());

      if (host != null) {
        // Proactively beacon on LAN when running on the standard UDP port so
        // joining phones discover the room even if a router drops queries.
        if (port == udpPort && destination == null) {
          void beacon() {
            if (stopped || host.closed) return;
            sendToTargets(encode(_roomPacket(host, -1)));
          }

          beacon();
          timer = Timer.periodic(
              const Duration(milliseconds: 1200), (_) => beacon());
        }
      } else {
        void query() {
          final now = watch.elapsedMilliseconds;
          rooms.removeWhere((_, r) => now - (r['seen'] as int) >= 5000);
          changed();
          sendToTargets(
              encode({'type': 'SIEGE_QUERY', 'v': version, 'echo': now}));
        }

        query();
        timer = Timer.periodic(const Duration(seconds: 1), (_) => query());
      }
    } on Object {
      blocked();
    }
  }

  void close() {
    stopped = true;
    timer?.cancel();
    timer = null;
    socket?.close();
    socket = null;
    rooms.clear();
    if (_lockHeld) {
      _lockHeld = false;
      _setMulticastLock(false);
    }
  }
}
