import 'dart:math';

/// Participant team for 1v1 Duel / Team Battle / Squad Defense.
enum SquadTeam {
  alpha,
  bravo;

  String get label => this == SquadTeam.alpha ? 'ALPHA' : 'BRAVO';
}

/// Consenting participant bound to a unique session ID and AprilTag marker ID.
class PlayerRegistration {
  PlayerRegistration({
    required this.sessionId,
    required this.playerId,
    required this.displayName,
    required this.markerId,
    required this.team,
    required this.registeredAtMs,
    this.connected = true,
    this.confirmed = false,
  });

  final String sessionId;
  final int playerId;
  final String displayName;
  int markerId;
  SquadTeam team;
  int registeredAtMs;
  bool connected;
  bool confirmed;

  Map<String, Object?> toMap() => <String, Object?>{
        'sessionId': sessionId,
        'playerId': playerId,
        'displayName': displayName,
        'markerId': markerId,
        'team': team.name,
        'connected': connected,
        'confirmed': confirmed,
      };
}

/// Authoritative session-linked registration registry (no biometrics/face ID).
///
/// Enforces unique session IDs, unique visual marker ownership, expiry checks,
/// unknown-marker rejection, and clean rematch reassignment.
class RegistrationRegistry {
  static final Random _rng = Random.secure();
  static const int maxSessionAgeMs = 15 * 60 * 1000;

  final Map<int, PlayerRegistration> _byPlayer = <int, PlayerRegistration>{};
  final Map<int, int> _markerToPlayer = <int, int>{};
  final Set<String> _sessions = <String>{};

  Iterable<PlayerRegistration> get all => _byPlayer.values;

  static String newSessionId() => List<String>.generate(
        12,
        (_) => _rng.nextInt(16).toRadixString(16),
      ).join();

  /// Registers a player with a unique marker ID. Returns error message or `null`.
  String? register({
    required String sessionId,
    required int playerId,
    required String displayName,
    required int markerId,
    required SquadTeam team,
    required int nowMs,
  }) {
    if (sessionId.isEmpty || _sessions.contains(sessionId)) {
      return 'Duplicate or empty session ID';
    }
    if (displayName.trim().isEmpty) {
      return 'Display name required';
    }
    if (markerId < 0 || markerId > 586) {
      return 'Marker ID out of tag36h11 range (0..586)';
    }
    final existingOwner = _markerToPlayer[markerId];
    if (existingOwner != null && existingOwner != playerId) {
      return 'Marker #$markerId is already assigned to player $existingOwner';
    }
    final old = _byPlayer[playerId];
    if (old != null) {
      _markerToPlayer.remove(old.markerId);
      _sessions.remove(old.sessionId);
    }
    _sessions.add(sessionId);
    _markerToPlayer[markerId] = playerId;
    _byPlayer[playerId] = PlayerRegistration(
      sessionId: sessionId,
      playerId: playerId,
      displayName: displayName.trim(),
      markerId: markerId,
      team: team,
      registeredAtMs: nowMs,
    );
    return null;
  }

  /// Reassigns a player's marker cleanly between matches.
  String? reassignMarker(int playerId, int newMarkerId) {
    final p = _byPlayer[playerId];
    if (p == null) return 'Player not registered';
    final owner = _markerToPlayer[newMarkerId];
    if (owner != null && owner != playerId) {
      return 'Marker #$newMarkerId is already in use';
    }
    _markerToPlayer.remove(p.markerId);
    p.markerId = newMarkerId;
    _markerToPlayer[newMarkerId] = playerId;
    return null;
  }

  void setConnected(int playerId, bool value) {
    _byPlayer[playerId]?.connected = value;
  }

  void confirm(int playerId) {
    _byPlayer[playerId]?.confirmed = true;
  }

  /// Looks up owning player for a detected marker, rejecting unknown/expired tags.
  PlayerRegistration? resolveMarker(int markerId, int nowMs) {
    final pid = _markerToPlayer[markerId];
    if (pid == null) return null;
    final p = _byPlayer[pid];
    if (p == null || !p.connected) return null;
    if (nowMs - p.registeredAtMs > maxSessionAgeMs) return null;
    return p;
  }

  void removePlayer(int playerId) {
    final removed = _byPlayer.remove(playerId);
    if (removed != null) {
      _markerToPlayer.remove(removed.markerId);
      _sessions.remove(removed.sessionId);
    }
  }

  void clear() {
    _byPlayer.clear();
    _markerToPlayer.clear();
    _sessions.clear();
  }
}
