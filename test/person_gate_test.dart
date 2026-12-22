import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/heading_targeting.dart';
import 'package:tabletop_siege/game/person_gate.dart';
import 'package:tabletop_siege/network/client.dart';
import 'package:tabletop_siege/game/duel.dart';
import 'package:tabletop_siege/screens/duel_arena_screen.dart';
import 'package:tabletop_siege/services/native_vision_service.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const coneHit = HeadingShotResult(HeadingShotOutcome.coneHit);
  const coneMiss = HeadingShotResult(HeadingShotOutcome.coneMiss);
  const fallback = HeadingShotResult(HeadingShotOutcome.fallbackHit);
  // Person centred, head at top.
  const body = PersonBox(
      left: 0.35, top: 0.15, right: 0.65, bottom: 0.95,
      headX: 0.5, headY: 0.22, confidence: 0.9);
  // Person whose torso (not head) is at crosshair: box lower.
  const torso = PersonBox(
      left: 0.3, top: 0.0, right: 0.7, bottom: 0.62,
      headX: 0.5, headY: 0.08, confidence: 0.9);

  group('v8 person gate', () {
    test('person at crosshair + heading locked = hit', () {
      final r = evaluatePersonGate(persons: [torso], heading: coneHit);
      expect(r.outcome, PersonGateOutcome.hit);
      expect(r.isHit, isTrue);
    });

    test('crosshair on head zone = headshot', () {
      // Head landmark far from crosshair but crosshair in top quarter
      // when box is shifted up: use box top 0.42, head at centre.
      const headAtCentre = PersonBox(
          left: 0.35, top: 0.42, right: 0.65, bottom: 1.0,
          headX: 0.5, headY: 0.5, confidence: 0.9);
      final r =
          evaluatePersonGate(persons: [headAtCentre], heading: coneHit);
      expect(r.outcome, PersonGateOutcome.headshot);
      expect(body.isValid, isTrue);
    });

    test('no person = NO TARGET even when heading locked (random objects)',
        () {
      for (final heading in [coneHit, fallback, coneMiss]) {
        final r = evaluatePersonGate(persons: const [], heading: heading);
        expect(r.outcome, PersonGateOutcome.noTarget);
        expect(r.isHit, isFalse);
      }
    });

    test('person far from crosshair = NO TARGET', () {
      const corner = PersonBox(
          left: 0.0, top: 0.0, right: 0.18, bottom: 0.4, confidence: 0.9);
      final r = evaluatePersonGate(persons: [corner], heading: coneHit);
      expect(r.outcome, PersonGateOutcome.noTarget);
    });

    test('person visible but heading away = NOT YOUR OPPONENT', () {
      final r = evaluatePersonGate(persons: [torso], heading: coneMiss);
      expect(r.outcome, PersonGateOutcome.notOpponent);
      expect(r.isHit, isFalse);
    });

    test('uncalibrated centred aim still requires a person', () {
      expect(evaluatePersonGate(persons: [torso], heading: fallback).isHit,
          isTrue);
      expect(evaluatePersonGate(persons: const [], heading: fallback).isHit,
          isFalse);
    });

    test('opponent marker tag lock counts without pose detection', () {
      final r = evaluatePersonGate(
          persons: const [], heading: coneMiss, markerLock: true);
      expect(r.outcome, PersonGateOutcome.markerHit);
      expect(r.isHit, isTrue);
    });
  });

  group('v8 compact HUD', () {
    testWidgets('360x800: FIRE fully on-screen, compact corners, no overflow',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final client = Client('Me', 0, manual: true)
        ..duelMode = true
        ..started = true
        ..joined = true
        ..duel = DuelMatch({0: 'Me', 1: 'Sohail'});
      await tester.pumpWidget(MaterialApp(
          home: DuelArenaScreen(
              client: client, visionService: NativeVisionService())));
      await tester.pump();
      expect(tester.takeException(), isNull);
      // Person gate status is honest with no camera/person.
      expect(find.textContaining('NO TARGET'), findsOneWidget);
      // FIRE button fully inside the 360-wide screen.
      final fire = tester.getRect(find.text('FIRE'));
      expect(fire.right, lessThanOrEqualTo(360));
      expect(fire.left, greaterThan(180)); // thumb corner
      final aim = tester.getRect(find.text('AIM'));
      expect(aim.left, greaterThanOrEqualTo(0));
      expect(aim.right, lessThan(fire.left));
      expect(find.text('Reload'), findsOneWidget);
      expect(find.text('Calibrate'), findsWidgets);
      // Firing at nothing: ammo spent, NO TARGET feedback, no crash.
      await tester.tap(find.text('FIRE'));
      await tester.pump();
      expect(find.textContaining('NO TARGET'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
