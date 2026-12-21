import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'host.dart';
import 'protocol.dart';

class Discovery {
  RawDatagramSocket? socket;
  Timer? timer;
  bool stopped = false;
  final rooms = <String, Message>{};
  final watch = Stopwatch()..start();
  String issue = '';
  Future<void> start(void Function() changed,
      {Host? host, int port = udpPort, InternetAddress? destination}) async {
    void blocked() {
      if (stopped) return;
      issue = 'Discovery unavailable. Enter the host IP.';
      changed();
    }

    try {
      final udp = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4, host == null ? 0 : port,
          reuseAddress: false);
      if (stopped) {
        udp.close();
        return;
      }
      socket = udp;
      udp.listen((event) {
        if (stopped || event != RawSocketEvent.read) return;
        final d = udp.receive();
        if (d == null || d.data.length > 768) return;
        try {
          final m = jsonDecode(utf8.decode(d.data)) as Message;
          if (host != null) {
            if (m['type'] == 'SIEGE_QUERY' && !host.closed) {
              udp.send(
                  encode({
                    'type': 'ROOM',
                    'v': version,
                    'roomId': host.room,
                    'displayName': host.players[0]!.name,
                    'port': host.server.port,
                    'slots': host.locked ? 0 : 4 - host.players.length,
                    'echo': m['echo'] is int ? m['echo'] : 0
                  }),
                  d.address,
                  d.port);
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
            if (rooms.length >= 32) rooms.remove(rooms.keys.first);
            rooms[m['roomId'] as String] = {
              ...m,
              'ip': d.address.address,
              'seen': now,
              'delay': now - (m['echo'] as int)
            };
            changed();
          }
        } on Object {
          return;
        }
      }, onError: (Object _) => blocked());
      if (host == null) {
        udp.broadcastEnabled = true;
        void query() {
          final now = watch.elapsedMilliseconds;
          rooms.removeWhere((_, r) => now - (r['seen'] as int) >= 3000);
          changed();
          try {
            udp.send(encode({'type': 'SIEGE_QUERY', 'v': version, 'echo': now}),
                destination ?? InternetAddress('255.255.255.255'), port);
          } on SocketException {
            blocked();
          }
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
    socket?.close();
    rooms.clear();
  }
}
