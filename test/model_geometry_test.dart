import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/model_geometry.dart';

void main() {
  final models =
      SiegeModels.parse(File('assets/models/siege.json').readAsStringSync());
  test('all supplied models parse with valid solid dimensions', () {
    expect(models.models.keys,
        containsAll(['scout', 'tank', 'carrier', 'rover', 'interceptor']));
    for (final parts in models.models.values) {
      expect(parts, isNotEmpty);
      expect(parts.where((part) => part.solid), isNotEmpty);
      for (final part in parts) {
        expect(part.size.x, greaterThan(0));
        expect(part.size.y, greaterThan(0));
        expect(part.size.z, greaterThan(0));
      }
    }
  });
  test('empty rotor gap and transparent light do not take hits', () {
    final scout = models.models['scout']!;
    const gap = Ray3(Vec3(-0.88, 0.255, -3), Vec3(0, 0, 1));
    expect(firstSolid(gap, scout), isNull);
    const body = Ray3(Vec3(0, 0, -3), Vec3(0, 0, 1));
    expect(firstSolid(body, scout), isNotNull);
  });
  test('nearest solid wins, behind and parallel misses', () {
    const a = Cuboid('body', 'ffffff', Vec3(0, 0, 3), Vec3(1, 1, 1), true);
    const b = Cuboid('body', 'ffffff', Vec3(0, 0, 6), Vec3(1, 1, 1), true);
    expect(firstSolid(const Ray3(Vec3(0, 0, 0), Vec3(0, 0, 1)), [b, a])?.$1, 1);
    expect(
        intersectCuboid(const Ray3(Vec3(0, 0, 0), Vec3(0, 0, -1)), a), isNull);
    expect(
        intersectCuboid(const Ray3(Vec3(2, 0, 0), Vec3(0, 0, 1)), a), isNull);
  });
}
