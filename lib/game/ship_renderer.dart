import 'dart:math' as math;
import 'dart:ui';

import 'aim_math.dart';
import 'enemy.dart';
import 'model_data.dart';
import 'model_geometry.dart';

class _Face {
  double depth = 0.0;
  double x0 = 0, y0 = 0, x1 = 0, y1 = 0, x2 = 0, y2 = 0, x3 = 0, y3 = 0;
  int color = 0xFFFFFFFF;
  bool solid = true;
}

/// Fast zero-allocation 3D perspective renderer for Tabletop Siege starships.
///
/// Renders the exact same `modelParts` cuboids used by `firstModelHit()`, so
/// visible ship silhouettes match Solo and Squad Defense hitboxes 1:1.
class ShipRenderer {
  ShipRenderer()
      : _faces = List<_Face>.generate(240, (_) => _Face(), growable: false);

  final List<_Face> _faces;
  final Path _quad = Path();
  final Paint _fill = Paint()..style = PaintingStyle.fill;
  final Paint _edge = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.1
    ..color = const Color(0xE00A0F1A);

  static const List<(List<int>, double, double, double)> _boxFaces =
      <(List<int>, double, double, double)>[
    ([0, 1, 2, 3], 0, 0, -1), // front (-Z toward player)
    ([5, 4, 7, 6], 0, 0, 1), // back (+Z)
    ([4, 0, 3, 7], -1, 0, 0), // left (-X)
    ([1, 5, 6, 2], 1, 0, 0), // right (+X)
    ([4, 5, 1, 0], 0, 1, 0), // top (+Y)
    ([3, 2, 6, 7], 0, -1, 0), // bottom (-Y)
  ];

  // Normalized 3D key light direction (top-front-right)
  static const double _lx = 0.45, _ly = 0.72, _lz = -0.53;

  // Scratch corner buffers (8 corners x 3 coords)
  final List<double> _cx = List<double>.filled(8, 0.0);
  final List<double> _cy = List<double>.filled(8, 0.0);
  final List<double> _cz = List<double>.filled(8, 0.0);
  final List<double> _sx = List<double>.filled(8, 0.0);
  final List<double> _sy = List<double>.filled(8, 0.0);

  /// Renders a 3D starship in world coordinates viewed from `(camYaw, camPitch)`.
  ///
  /// Returns `(centerScreenX, centerScreenY, approxPixelSize)` or `null` if behind camera.
  (double, double, double)? drawShip(
    Canvas canvas,
    Enemy enemy,
    double camYawDeg,
    double camPitchDeg,
    double screenWidth,
    double screenHeight,
    double timeSec,
  ) {
    final List<Cuboid>? parts = modelParts[enemy.modelName];
    if (parts == null || parts.isEmpty) return null;

    // 1. Compute world origin using the exact same spherical math as raycasting.
    final Vec3 origin = enemyOrigin(enemy.angle, enemy.pitch, enemy.progress);

    // 2. Camera rotation: transform world -> camera view space (+Z forward, +Y up, +X right).
    final double cy = math.cos(-camYawDeg * radians);
    final double sy = math.sin(-camYawDeg * radians);
    final double cp = math.cos(-camPitchDeg * radians);
    final double sp = math.sin(-camPitchDeg * radians);

    final double ox1 = origin.x * cy + origin.z * sy;
    final double oz1 = -origin.x * sy + origin.z * cy;
    final double oy2 = origin.y * cp - oz1 * sp;
    final double oz2 = origin.y * sp + oz1 * cp;

    if (oz2 <= 0.35) return null;

    final double f = focal(screenWidth);
    final double halfW = screenWidth * 0.5;
    final double halfH = screenHeight * 0.5;
    final double centerX = halfW + (ox1 / oz2) * f;
    final double centerY = halfH - (oy2 / oz2) * f;
    final double approxSize = (f * 2.1) / oz2;

    if (centerX < -approxSize ||
        centerX > screenWidth + approxSize ||
        centerY < -approxSize ||
        centerY > screenHeight + approxSize) {
      return null;
    }

    // 3. Subtle lively 3D ship animation (banking, hover bob, turret tracking, spinning deflectors).
    final double hoverY = math.sin(timeSec * 2.8 + enemy.id) * 0.05;
    final double roll = switch (enemy.type) {
      EnemyType.interceptor => math.sin(timeSec * 2.6 + enemy.id) * 0.22,
      EnemyType.drone => math.sin(timeSec * 1.9 + enemy.id) * 0.10,
      EnemyType.tank => math.sin(timeSec * 1.1 + enemy.id) * 0.03,
      EnemyType.carrier => math.sin(timeSec * 0.8 + enemy.id) * 0.025,
    };
    final double shipYaw = switch (enemy.type) {
      EnemyType.drone => math.sin(timeSec * 1.5 + enemy.id) * 0.16,
      EnemyType.interceptor => math.sin(timeSec * 2.2 + enemy.id) * 0.20,
      EnemyType.tank => math.sin(timeSec * 0.7 + enemy.id) * 0.10,
      EnemyType.carrier => math.sin(timeSec * 0.5 + enemy.id) * 0.07,
    };
    final double turretYaw =
        enemy.type == EnemyType.tank ? math.sin(timeSec * 1.4 + enemy.id) * 0.28 : 0.0;
    final double rotorSpin = timeSec * 11.0;

    final double cr = math.cos(roll), sr = math.sin(roll);
    final double csy = math.cos(shipYaw), ssy = math.sin(shipYaw);
    final double cty = math.cos(turretYaw), sty = math.sin(turretYaw);

    final bool flash = enemy.hitFlashTimer > 0.0;
    final double emissivePulse = 0.85 + 0.15 * math.sin(timeSec * 8.0 + enemy.id);
    final bool carrierWarning =
        enemy.type == EnemyType.carrier && (enemy.pulse % 240) > 175;

    int faceCount = 0;

    for (int p = 0; p < parts.length; p++) {
      final Cuboid box = parts[p];
      final double hx = box.size.x * 0.5;
      final double hy = box.size.y * 0.5;
      final double hz = box.size.z * 0.5;

      final int rgb = int.parse(box.color, radix: 16);
      final int br = (rgb >> 16) & 0xFF;
      final int bg = (rgb >> 8) & 0xFF;
      final int bb = rgb & 0xFF;

      final bool isTurret = box.group == 'turret';
      final bool isRotor = box.group == 'rotor-1' || box.group == 'rotor1';
      final double rSpin = box.group == 'rotor-1' ? -rotorSpin : rotorSpin;
      final double crs = isRotor ? math.cos(rSpin) : 1.0;
      final double srs = isRotor ? math.sin(rSpin) : 0.0;

      // 8 local corners around box center
      final double bx = box.center.x;
      final double by = box.center.y;
      final double bz = box.center.z;

      _setCorner(0, -hx, hy, -hz, bx, by, bz);
      _setCorner(1, hx, hy, -hz, bx, by, bz);
      _setCorner(2, hx, -hy, -hz, bx, by, bz);
      _setCorner(3, -hx, -hy, -hz, bx, by, bz);
      _setCorner(4, -hx, hy, hz, bx, by, bz);
      _setCorner(5, hx, hy, hz, bx, by, bz);
      _setCorner(6, hx, -hy, hz, bx, by, bz);
      _setCorner(7, -hx, -hy, hz, bx, by, bz);

      bool behind = false;
      for (int i = 0; i < 8; i++) {
        double x = _cx[i];
        double y = _cy[i];
        double z = _cz[i];

        if (isRotor) {
          final double rx = (x - bx) * crs + (z - bz) * srs;
          final double rz = -(x - bx) * srs + (z - bz) * crs;
          x = bx + rx;
          z = bz + rz;
        }
        if (isTurret) {
          final double tx = x * cty + z * sty;
          final double tz = -x * sty + z * cty;
          x = tx;
          z = tz;
        }
        // Ship banking roll
        final double rx = x * cr - y * sr;
        final double ry = x * sr + y * cr;
        x = rx;
        y = ry + hoverY;
        // Ship subtle yaw
        final double yx = x * csy + z * ssy;
        final double yz = -x * ssy + z * csy;
        x = yx;
        z = yz;

        // Translate to world origin, then camera space
        final double wx = origin.x + x;
        final double wy = origin.y + y;
        final double wz = origin.z + z;
        final double vx1 = wx * cy + wz * sy;
        final double vz1 = -wx * sy + wz * cy;
        final double vy2 = wy * cp - vz1 * sp;
        final double vz2 = wy * sp + vz1 * cp;

        if (vz2 <= 0.15) {
          behind = true;
          break;
        }
        _cx[i] = vx1;
        _cy[i] = vy2;
        _cz[i] = vz2;
        _sx[i] = halfW + (vx1 / vz2) * f;
        _sy[i] = halfH - (vy2 / vz2) * f;
      }
      if (behind) continue;

      for (int fi = 0; fi < _boxFaces.length; fi++) {
        if (faceCount >= _faces.length) break;
        final (idxs, nx0, ny0, nz0) = _boxFaces[fi];

        // Transform normal for backface culling & directional lighting
        double nx = nx0, ny = ny0, nz = nz0;
        if (isRotor) {
          final double rnx = nx * crs + nz * srs;
          final double rnz = -nx * srs + nz * crs;
          nx = rnx;
          nz = rnz;
        }
        if (isTurret) {
          final double tnx = nx * cty + nz * sty;
          final double tnz = -nx * sty + nz * cty;
          nx = tnx;
          nz = tnz;
        }
        final double rnx = nx * cr - ny * sr;
        final double rny = nx * sr + ny * cr;
        nx = rnx;
        ny = rny;
        final double ynx = nx * csy + nz * ssy;
        final double ynz = -nx * ssy + nz * csy;
        nx = ynx;
        nz = ynz;

        final double vnx = nx * cy + nz * sy;
        final double vnz1 = -nx * sy + nz * cy;
        final double vny = ny * cp - vnz1 * sp;
        final double vnz = ny * sp + vnz1 * cp;

        // Cull faces pointing away from camera (allow slight grace for thin glowing fins)
        if (vnz > 0.12 && box.solid) continue;

        final int i0 = idxs[0], i1 = idxs[1], i2 = idxs[2], i3 = idxs[3];
        final double avgZ = (_cz[i0] + _cz[i1] + _cz[i2] + _cz[i3]) * 0.25;

        int r, g, b;
        if (flash) {
          r = 255;
          g = 240;
          b = 220;
        } else if (!box.solid) {
          final double glow = carrierWarning ? 1.28 : emissivePulse * 1.12;
          r = (br * glow).round().clamp(0, 255);
          g = (bg * glow).round().clamp(0, 255);
          b = (bb * glow).round().clamp(0, 255);
        } else {
          final double dot = math.max(0.0, vnx * _lx + vny * _ly + vnz * _lz);
          final double rim = math.max(0.0, -vnz) * 0.12;
          final double shade = 0.40 + 0.66 * dot + rim;
          r = (br * shade).round().clamp(0, 255);
          g = (bg * shade).round().clamp(0, 255);
          b = (bb * shade).round().clamp(0, 255);
        }

        final _Face slot = _faces[faceCount++];
        slot.depth = avgZ;
        slot.x0 = _sx[i0];
        slot.y0 = _sy[i0];
        slot.x1 = _sx[i1];
        slot.y1 = _sy[i1];
        slot.x2 = _sx[i2];
        slot.y2 = _sy[i2];
        slot.x3 = _sx[i3];
        slot.y3 = _sy[i3];
        slot.solid = box.solid;
        slot.color = (box.solid ? 0xFF000000 : 0xEE000000) |
            (r << 16) |
            (g << 8) |
            b;
      }
    }

    // Painter's algorithm insertion sort (back-to-front, zero heap allocations).
    for (int i = 1; i < faceCount; i++) {
      final _Face key = _faces[i];
      int j = i - 1;
      while (j >= 0 && _faces[j].depth < key.depth) {
        _faces[j + 1] = _faces[j];
        j--;
      }
      _faces[j + 1] = key;
    }

    for (int i = 0; i < faceCount; i++) {
      final _Face face = _faces[i];
      _quad
        ..reset()
        ..moveTo(face.x0, face.y0)
        ..lineTo(face.x1, face.y1)
        ..lineTo(face.x2, face.y2)
        ..lineTo(face.x3, face.y3)
        ..close();
      _fill.color = Color(face.color);
      canvas.drawPath(_quad, _fill);
      if (face.solid) {
        canvas.drawPath(_quad, _edge);
      }
    }

    return (centerX, centerY, approxSize);
  }

  void _setCorner(
      int i, double dx, double dy, double dz, double bx, double by, double bz) {
    _cx[i] = bx + dx;
    _cy[i] = by + dy;
    _cz[i] = bz + dz;
  }
}
