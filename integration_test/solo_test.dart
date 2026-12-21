import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tabletop_siege/main.dart';
import 'package:tabletop_siege/services/aim_service.dart';
import 'package:tabletop_siege/services/settings.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('offline touch, calibration, shield and exit', (tester) async {
    Settings.current
      ..mode = AimMode.drag
      ..arena = true
      ..clap = false;
    await tester.pumpWidget(const TabletopSiegeApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('PLAY'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Set center'));
    await tester.pump();
    await tester.tap(find.text('FIRE'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Set center'), findsNothing);
    expect(find.text('WAVE 1/3'), findsOneWidget);
    await tester.tap(find.text('SHIELD'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('ON'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('PLAY'), findsOneWidget);
  });
}
