import 'package:material_ui/material_ui.dart';
import '../services/registration.dart';
import 'arena_calibration_screen.dart';

/// Consenting participant marker registration & printable tag preview screen.
class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key, this.registry, this.playerId = 0});
  final RegistrationRegistry? registry;
  final int playerId;

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  late final RegistrationRegistry _registry =
      widget.registry ?? RegistrationRegistry();
  late final TextEditingController _name =
      TextEditingController(text: 'Player ${widget.playerId + 1}');
  int _selectedTag = 0;
  SquadTeam _team = SquadTeam.alpha;
  String _status = '';
  bool _isError = false;

  static const List<int> _playerTags = <int>[0, 1, 2, 3];

  @override
  void initState() {
    super.initState();
    _selectedTag = widget.playerId.clamp(0, 3);
    _team = widget.playerId.isEven ? SquadTeam.alpha : SquadTeam.bravo;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _confirmRegistration() {
    final err = _registry.register(
      sessionId: RegistrationRegistry.newSessionId(),
      playerId: widget.playerId,
      displayName: _name.text,
      markerId: _selectedTag,
      team: _team,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (err != null) {
      setState(() {
        _isError = true;
        _status = err;
      });
      return;
    }
    _registry.confirm(widget.playerId);
    setState(() {
      _isError = false;
      _status =
          'Registered ${_name.text.trim()} on Tag #$_selectedTag (${_team.label}).';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Player Registration')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Link a consenting participant to a printed tag36h11 marker. No facial recognition or biometric data is ever used.',
              style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              maxLength: 16,
              decoration: const InputDecoration(
                labelText: 'Player call sign',
                border: OutlineInputBorder(),
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            const Text('TEAM',
                style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.0,
                    color: Color(0xFF94A3B8))),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final t in SquadTeam.values)
                  ChoiceChip(
                    label: Text(t.label),
                    selected: _team == t,
                    onSelected: (_) => setState(() => _team = t),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Text('ASSIGN TAG ID (tag36h11)',
                style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.0,
                    color: Color(0xFF94A3B8))),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final id in _playerTags)
                  ChoiceChip(
                    label: Text('Tag #$id'),
                    selected: _selectedTag == id,
                    onSelected: (_) => setState(() => _selectedTag = id),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Card(
              color: Colors.white,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Image.asset(
                      'assets/markers/tag36h11_$_selectedTag.png',
                      width: 180,
                      height: 180,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'tag36h11 ID #$_selectedTag • ${_team.label}',
                      style: const TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Text(
                      'Print at ~16×16 cm matte or display cleanly on a phone screen.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.black54, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            if (_status.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _status,
                  style: TextStyle(
                    color: _isError
                        ? Colors.redAccent
                        : const Color(0xFF34FFA0),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            FilledButton.icon(
              onPressed: _confirmRegistration,
              icon: const Icon(Icons.verified_user),
              label: const Text('Confirm Registration'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const ArenaCalibrationScreen(),
                ),
              ),
              icon: const Icon(Icons.grid_on),
              label: const Text('Arena Calibration & Cover'),
            ),
            const SizedBox(height: 12),
            const Text('REGISTERED SESSION ROSTER',
                style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.0,
                    color: Color(0xFF94A3B8))),
            const Divider(),
            if (_registry.all.isEmpty)
              const Text('No players registered yet.',
                  style: TextStyle(color: Color(0xFF64748B)))
            else
              for (final p in _registry.all)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    p.confirmed ? Icons.check_circle : Icons.hourglass_top,
                    color: const Color(0xFF34FFA0),
                  ),
                  title: Text('${p.displayName} • ${p.team.label}'),
                  subtitle: Text(
                    'Tag #${p.markerId} • Session ${p.sessionId.substring(0, 6)}',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () =>
                        setState(() => _registry.removePlayer(p.playerId)),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
