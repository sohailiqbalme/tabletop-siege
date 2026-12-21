import 'package:material_ui/material_ui.dart';
import '../network/discovery.dart';
import '../services/device_capability.dart';
import '../services/settings.dart';
import 'marker_ar_screen.dart';

/// Device Compatibility & LAN Diagnostics screen (LightWars Lite Phase 1).
class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key, this.initialCapabilities});
  final DeviceCapabilities? initialCapabilities;

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  late DeviceCapabilities _caps =
      widget.initialCapabilities ?? DeviceCapabilityManager.instance.current;
  List<String> _lanIps = const [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialCapabilities == null) {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final caps = await DeviceCapabilityManager.instance.probe(force: true);
    final ips = await localLanAddresses();
    if (!mounted) return;
    setState(() {
      _caps = caps;
      _lanIps = ips;
      _loading = false;
    });
  }

  void _applyRecommended() {
    final profile = _caps.recommendedProfile;
    Settings.current.low = profile == QualityProfile.lite;
    Settings.current.save();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Applied ${profile.label} profile settings.')),
    );
  }

  Widget _row(String label, String value, {bool? ok}) {
    final Color color = ok == null
        ? Colors.white
        : (ok ? const Color(0xFF4ADE80) : const Color(0xFFFACC15));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Color(0xFF94A3B8))),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = _caps.recommendedProfile;
    final profileColor = switch (profile) {
      QualityProfile.lite => const Color(0xFFFACC15),
      QualityProfile.standard => const Color(0xFF34FFA0),
      QualityProfile.advanced => const Color(0xFF38BDF8),
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Device Diagnostics'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh diagnostics',
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_loading) const LinearProgressIndicator(),
            Card(
              color: const Color(0xFF142238),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'RECOMMENDED PROFILE',
                          style: TextStyle(
                            fontSize: 12,
                            letterSpacing: 1.1,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0B1220),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: profileColor),
                          ),
                          child: Text(
                            profile.label,
                            style: TextStyle(
                              color: profileColor,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(profile.summary),
                    const SizedBox(height: 4),
                    Text(
                      'Target frame rate: ${profile.targetFps} FPS • Offline LAN ready',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _applyRecommended,
                      child: Text('Apply ${profile.label} Profile'),
                    ),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                            builder: (_) => const MarkerArScreen()),
                      ),
                      icon: const Icon(Icons.qr_code_scanner, size: 18),
                      label: const Text('Open Live Marker AR'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Card(
              color: const Color(0xFF121C2E),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('HARDWARE',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            color: Color(0xFF34FFA0))),
                    const Divider(),
                    _row('Device', '${_caps.manufacturer} ${_caps.model}'),
                    _row('Android API', '${_caps.sdkInt}'),
                    _row('CPU Cores', '${_caps.cpuCores}'),
                    _row('RAM (Total / Free)',
                        '${_caps.totalRamMb} / ${_caps.availRamMb} MB',
                        ok: _caps.totalRamMb >= 2000),
                    _row('Low-RAM Flag', _caps.lowRamDevice ? 'Yes' : 'No',
                        ok: !_caps.lowRamDevice),
                    _row('OpenGL ES', _caps.glesVersion),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Card(
              color: const Color(0xFF121C2E),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('SENSORS & AR',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            color: Color(0xFF34FFA0))),
                    const Divider(),
                    _row('Back Camera',
                        _caps.hasBackCamera ? 'Available' : 'Missing (Grid mode)',
                        ok: _caps.hasBackCamera),
                    _row('Gyroscope',
                        _caps.hasGyroscope ? 'Available' : 'Missing (Touch mode)',
                        ok: _caps.hasGyroscope),
                    _row('Accelerometer',
                        _caps.hasAccelerometer ? 'Available' : 'Missing',
                        ok: _caps.hasAccelerometer),
                    _row('Magnetometer',
                        _caps.hasMagnetometer ? 'Available' : 'Missing',
                        ok: _caps.hasMagnetometer),
                    _row('Microphone',
                        _caps.hasMicrophone ? 'Available' : 'Missing',
                        ok: _caps.hasMicrophone),
                    _row('ARCore Services',
                        _caps.arCoreInstalled ? 'Installed (Optional)' : 'Not installed (OK)',
                        ok: _caps.arCoreInstalled),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Card(
              color: const Color(0xFF121C2E),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('LOCAL WI-FI / HOTSPOT',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            color: Color(0xFF34FFA0))),
                    const Divider(),
                    _row(
                      'LAN IPv4',
                      _lanIps.isEmpty
                          ? 'Not connected (offline solo OK)'
                          : _lanIps.join(', '),
                      ok: _lanIps.isNotEmpty,
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'If phones on the same router cannot see each other, enable a mobile hotspot on one phone.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
