import 'package:material_ui/material_ui.dart';
import '../game/arena_calibration.dart';
import '../game/cover.dart';

/// Shared arena calibration & Level 2 registered stationary cover editor.
class ArenaCalibrationScreen extends StatefulWidget {
  const ArenaCalibrationScreen({super.key, this.config});
  final SharedArenaConfig? config;

  @override
  State<ArenaCalibrationScreen> createState() => _ArenaCalibrationScreenState();
}

class _ArenaCalibrationScreenState extends State<ArenaCalibrationScreen> {
  late final SharedArenaConfig _config = widget.config ??
      SharedArenaConfig(
        obstacles: List<CoverObstacle>.from(CoverManager.defaultBarriers),
      );
  double _yaw = 0.0;
  double _pitch = -4.0;
  double _distance = 3.0;
  double _width = 1.2;
  double _height = 0.9;
  int _nextId = 100;

  void _manualCalibrate() {
    setState(() {
      _config.calibrateFromAnchor(
        anchorYawDeg: 0.0,
        anchorPitchDeg: 0.0,
        anchorDistanceMeters: 2.0,
        detectionMargin: 45.0,
        nowMs: DateTime.now().millisecondsSinceEpoch,
      );
      _config.confirmPlayer(0);
    });
  }

  void _addObstacle() {
    final progress = ((10.0 - _distance) / 7.0).clamp(0.15, 0.92);
    setState(() {
      _config.obstacles.add(CoverObstacle(
        id: _nextId++,
        label: 'Barrier #${_config.obstacles.length + 1}',
        yawDegrees: _yaw,
        pitchDegrees: _pitch,
        progress: progress,
        width: _width,
        height: _height,
        depth: 0.35,
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Arena Calibration & Cover')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              color: const Color(0xFF142238),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Arena ID: ${_config.arenaId}  •  Anchor Tag: #${_config.originTagId}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: _config.quality,
                      minHeight: 8,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _config.isCalibrated
                          ? 'Calibrated (${(_config.quality * 100).round()}% quality, scale ${_config.scale.toStringAsFixed(2)}×)'
                          : 'Not yet calibrated — place anchor tag #10 or set manual origin.',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        FilledButton.icon(
                          onPressed: _manualCalibrate,
                          icon: const Icon(Icons.my_location),
                          label: const Text('Set Origin Here'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => setState(_config.reset),
                          icon: const Icon(Icons.restore),
                          label: const Text('Reset Arena'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text('REGISTER STATIONARY COVER (LEVEL 2)',
                style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.0,
                    color: Color(0xFF34FFA0))),
            const SizedBox(height: 6),
            const Text(
              'Match simple box barriers to real desks, chairs, or cardboard shields. Shots intersecting registered boxes are blocked consistently.',
              style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
            ),
            const SizedBox(height: 8),
            Text('Angle (Yaw): ${_yaw.toStringAsFixed(0)}°'),
            Slider(
              value: _yaw,
              min: -60,
              max: 60,
              onChanged: (v) => setState(() => _yaw = v),
            ),
            Text('Elevation (Pitch): ${_pitch.toStringAsFixed(0)}°'),
            Slider(
              value: _pitch,
              min: -20,
              max: 20,
              onChanged: (v) => setState(() => _pitch = v),
            ),
            Text('Distance: ${_distance.toStringAsFixed(1)} m'),
            Slider(
              value: _distance,
              min: 1.5,
              max: 8.5,
              onChanged: (v) => setState(() => _distance = v),
            ),
            Text(
                'Box Size: ${_width.toStringAsFixed(1)}m × ${_height.toStringAsFixed(1)}m'),
            Row(
              children: [
                Expanded(
                  child: Slider(
                    value: _width,
                    min: 0.4,
                    max: 2.5,
                    onChanged: (v) => setState(() => _width = v),
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: _height,
                    min: 0.4,
                    max: 2.0,
                    onChanged: (v) => setState(() => _height = v),
                  ),
                ),
              ],
            ),
            FilledButton.icon(
              onPressed: _addObstacle,
              icon: const Icon(Icons.add_box),
              label: const Text('Add Cover Barrier'),
            ),
            const SizedBox(height: 12),
            const Text('ACTIVE BARRIERS',
                style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.0,
                    color: Color(0xFF94A3B8))),
            const Divider(),
            if (_config.obstacles.isEmpty)
              const Text('No cover barriers configured.',
                  style: TextStyle(color: Color(0xFF64748B)))
            else
              for (final o in _config.obstacles)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.shield, color: Color(0xFF38BDF8)),
                  title: Text(o.label),
                  subtitle: Text(
                    'Yaw ${o.yawDegrees.toStringAsFixed(0)}° • Pitch ${o.pitchDegrees.toStringAsFixed(0)}° • ${o.width.toStringAsFixed(1)}×${o.height.toStringAsFixed(1)}m',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => setState(
                      () => _config.obstacles.removeWhere((x) => x.id == o.id),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
