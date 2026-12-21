import 'model_geometry.dart';

final modelParts = <String, List<Cuboid>>{
  'scout': <Cuboid>[
    const Cuboid('body', 'ink', Vec3(0, 0, 0), Vec3(0.75, 0.42, 0.8), true),
    const Cuboid(
        'body', 'shell', Vec3(0, 0.14, 0), Vec3(0.86, 0.26, 0.71), true),
    const Cuboid(
        'body', 'glass', Vec3(0, 0, -0.425), Vec3(0.59, 0.2, 0.09), true),
    const Cuboid(
        'body', 'hot', Vec3(0, 0, -0.48), Vec3(0.32, 0.071, 0.028), false),
    const Cuboid(
        'body', 'metal', Vec3(-0.62, 0.03, 0), Vec3(0.58, 0.105, 0.19), true),
    const Cuboid(
        'body', 'amber', Vec3(-0.88, 0.08, 0), Vec3(0.26, 0.24, 0.29), true),
    const Cuboid('rotor-1', 'ink', Vec3(-0.88, 0.255, 0),
        Vec3(0.96, 0.036, 0.091), false),
    const Cuboid('rotor-1', 'ink', Vec3(-0.88, 0.255, 0),
        Vec3(0.091, 0.036, 0.96), false),
    const Cuboid('body', 'cyan', Vec3(-0.88, 0.08, -0.153),
        Vec3(0.16, 0.046, 0.028), false),
    const Cuboid(
        'body', 'metal', Vec3(0.62, 0.03, 0), Vec3(0.58, 0.105, 0.19), true),
    const Cuboid(
        'body', 'amber', Vec3(0.88, 0.08, 0), Vec3(0.26, 0.24, 0.29), true),
    const Cuboid(
        'rotor1', 'ink', Vec3(0.88, 0.255, 0), Vec3(0.96, 0.036, 0.091), false),
    const Cuboid(
        'rotor1', 'ink', Vec3(0.88, 0.255, 0), Vec3(0.091, 0.036, 0.96), false),
    const Cuboid('body', 'cyan', Vec3(0.88, 0.08, -0.153),
        Vec3(0.16, 0.046, 0.028), false),
  ],
  'interceptor': <Cuboid>[
    const Cuboid('body', 'ink', Vec3(0, 0, 0), Vec3(0.75, 0.42, 0.8), true),
    const Cuboid(
        'body', 'shell', Vec3(0, 0.14, 0), Vec3(0.86, 0.26, 0.71), true),
    const Cuboid(
        'body', 'glass', Vec3(0, 0, -0.425), Vec3(0.59, 0.2, 0.09), true),
    const Cuboid(
        'body', 'hot', Vec3(0, 0, -0.48), Vec3(0.32, 0.071, 0.028), false),
    const Cuboid(
        'body', 'metal', Vec3(-0.54, 0.03, 0.07), Vec3(0.28, 0.16, 0.78), true),
    const Cuboid(
        'body', 'amber', Vec3(-0.81, 0.09, 0.28), Vec3(0.28, 0.16, 0.67), true),
    const Cuboid(
        'body', 'ink', Vec3(-1.08, 0.15, 0.49), Vec3(0.28, 0.16, 0.56), true),
    const Cuboid(
        'body', 'hot', Vec3(-0.55, 0.03, -0.35), Vec3(0.17, 0.08, 0.06), false),
    const Cuboid(
        'body', 'cyan', Vec3(-0.22, 0, 0.45), Vec3(0.17, 0.16, 0.13), false),
    const Cuboid(
        'body', 'metal', Vec3(0.54, 0.03, 0.07), Vec3(0.28, 0.16, 0.78), true),
    const Cuboid(
        'body', 'amber', Vec3(0.81, 0.09, 0.28), Vec3(0.28, 0.16, 0.67), true),
    const Cuboid(
        'body', 'ink', Vec3(1.08, 0.15, 0.49), Vec3(0.28, 0.16, 0.56), true),
    const Cuboid(
        'body', 'hot', Vec3(0.55, 0.03, -0.35), Vec3(0.17, 0.08, 0.06), false),
    const Cuboid(
        'body', 'cyan', Vec3(0.22, 0, 0.45), Vec3(0.17, 0.16, 0.13), false),
  ],
  'tank': <Cuboid>[
    const Cuboid('body', 'metal', Vec3(0, 0, 0), Vec3(1.23, 0.42, 1.63), true),
    const Cuboid(
        'body', 'shell', Vec3(0, 0.21, -0.05), Vec3(1.39, 0.2, 1.5), true),
    const Cuboid(
        'turret', 'ink', Vec3(0, 0.44, 0), Vec3(0.94, 0.31, 0.92), true),
    const Cuboid(
        'turret', 'amber', Vec3(0, 0.6, 0), Vec3(0.8, 0.11, 0.73), true),
    const Cuboid(
        'turret', 'metal', Vec3(0, 0.45, -0.91), Vec3(0.17, 0.17, 0.98), true),
    const Cuboid(
        'turret', 'ink', Vec3(0, 0.45, -1.39), Vec3(0.26, 0.24, 0.23), true),
    const Cuboid(
        'turret', 'hot', Vec3(0, 0.45, -1.513), Vec3(0.16, 0.13, 0.021), false),
    const Cuboid(
        'body', 'ink', Vec3(-0.74, -0.12, 0), Vec3(0.38, 0.5, 1.81), true),
    const Cuboid(
        'body', 'amber', Vec3(-0.74, 0.14, 0), Vec3(0.42, 0.12, 1.86), true),
    const Cuboid('body', 'cyan', Vec3(-0.74, 0.13, -0.94),
        Vec3(0.25, 0.066, 0.03), false),
    const Cuboid('body', 'metal', Vec3(-0.933, -0.12, -0.65),
        Vec3(0.035, 0.24, 0.23), false),
    const Cuboid('body', 'metal', Vec3(-0.933, -0.12, -0.22000000000000003),
        Vec3(0.035, 0.24, 0.23), false),
    const Cuboid('body', 'metal', Vec3(-0.933, -0.12, 0.20999999999999996),
        Vec3(0.035, 0.24, 0.23), false),
    const Cuboid('body', 'metal', Vec3(-0.933, -0.12, 0.64),
        Vec3(0.035, 0.24, 0.23), false),
    const Cuboid(
        'body', 'ink', Vec3(0.74, -0.12, 0), Vec3(0.38, 0.5, 1.81), true),
    const Cuboid(
        'body', 'amber', Vec3(0.74, 0.14, 0), Vec3(0.42, 0.12, 1.86), true),
    const Cuboid('body', 'cyan', Vec3(0.74, 0.13, -0.94),
        Vec3(0.25, 0.066, 0.03), false),
    const Cuboid('body', 'metal', Vec3(0.933, -0.12, -0.65),
        Vec3(0.035, 0.24, 0.23), false),
    const Cuboid('body', 'metal', Vec3(0.933, -0.12, -0.22000000000000003),
        Vec3(0.035, 0.24, 0.23), false),
    const Cuboid('body', 'metal', Vec3(0.933, -0.12, 0.20999999999999996),
        Vec3(0.035, 0.24, 0.23), false),
    const Cuboid('body', 'metal', Vec3(0.933, -0.12, 0.64),
        Vec3(0.035, 0.24, 0.23), false),
  ],
  'carrier': <Cuboid>[
    const Cuboid('body', 'ink', Vec3(0, 0, 0), Vec3(1.74, 0.8, 1.65), true),
    const Cuboid(
        'body', 'shell', Vec3(0, 0.42, 0.12), Vec3(1.52, 0.23, 1.43), true),
    const Cuboid(
        'body', 'glass', Vec3(0, 0.63, 0.22), Vec3(0.99, 0.25, 0.6), true),
    const Cuboid('body', 'hot', Vec3(0, 0, -0.85), Vec3(0.72, 0.3, 0.08), true),
    const Cuboid(
        'body', 'metal', Vec3(-1.3, 0, 0.13), Vec3(1, 0.27, 0.84), true),
    const Cuboid(
        'pod-1', 'amber', Vec3(-1.91, 0, 0.13), Vec3(0.56, 0.79, 1.43), true),
    const Cuboid(
        'pod-1', 'ink', Vec3(-1.91, 0, -0.61), Vec3(0.49, 0.62, 0.17), true),
    const Cuboid('pod-1', 'cyan', Vec3(-1.91, -0.18, -0.71),
        Vec3(0.32, 0.069, 0.04), false),
    const Cuboid('pod-1', 'cyan', Vec3(-1.91, 0.0, -0.71),
        Vec3(0.32, 0.069, 0.04), false),
    const Cuboid('pod-1', 'cyan', Vec3(-1.91, 0.18, -0.71),
        Vec3(0.32, 0.069, 0.04), false),
    const Cuboid(
        'body', 'shell', Vec3(-0.69, -0.46, 0), Vec3(0.31, 0.23, 1.52), true),
    const Cuboid('body', 'amber', Vec3(-0.65, 0.07, -0.88),
        Vec3(0.28, 0.61, 0.22), true),
    const Cuboid(
        'body', 'metal', Vec3(1.3, 0, 0.13), Vec3(1, 0.27, 0.84), true),
    const Cuboid(
        'pod1', 'amber', Vec3(1.91, 0, 0.13), Vec3(0.56, 0.79, 1.43), true),
    const Cuboid(
        'pod1', 'ink', Vec3(1.91, 0, -0.61), Vec3(0.49, 0.62, 0.17), true),
    const Cuboid('pod1', 'cyan', Vec3(1.91, -0.18, -0.71),
        Vec3(0.32, 0.069, 0.04), false),
    const Cuboid(
        'pod1', 'cyan', Vec3(1.91, 0.0, -0.71), Vec3(0.32, 0.069, 0.04), false),
    const Cuboid('pod1', 'cyan', Vec3(1.91, 0.18, -0.71),
        Vec3(0.32, 0.069, 0.04), false),
    const Cuboid(
        'body', 'shell', Vec3(0.69, -0.46, 0), Vec3(0.31, 0.23, 1.52), true),
    const Cuboid(
        'body', 'amber', Vec3(0.65, 0.07, -0.88), Vec3(0.28, 0.61, 0.22), true),
  ],
  'rover': <Cuboid>[
    const Cuboid('body', 'ink', Vec3(0, 0, 0), Vec3(1.2, 0.46, 1.46), true),
    const Cuboid(
        'body', 'shell', Vec3(0, 0.22, 0), Vec3(1.36, 0.24, 1.42), true),
    const Cuboid(
        'turret', 'metal', Vec3(0, 0.48, 0), Vec3(0.88, 0.32, 0.83), true),
    const Cuboid(
        'turret', 'team', Vec3(0, 0.67, 0), Vec3(0.73, 0.11, 0.68), true),
    const Cuboid(
        'turret', 'ink', Vec3(0, 0.5, -0.76), Vec3(0.16, 0.16, 0.86), true),
    const Cuboid(
        'turret', 'cyan', Vec3(0, 0.5, -1.2), Vec3(0.13, 0.13, 0.02), false),
    const Cuboid(
        'body', 'ink', Vec3(-0.78, -0.09, 0), Vec3(0.39, 0.56, 1.79), true),
    const Cuboid(
        'body', 'team', Vec3(-0.78, 0.2, 0), Vec3(0.4, 0.12, 1.82), true),
    const Cuboid(
        'body', 'cyan', Vec3(-0.78, 0.12, -0.91), Vec3(0.23, 0.1, 0.04), false),
    const Cuboid('track-1', 'metal', Vec3(-0.98, -0.09, -0.66),
        Vec3(0.03, 0.32, 0.19), false),
    const Cuboid('track-1', 'metal', Vec3(-0.98, -0.09, -0.33),
        Vec3(0.03, 0.32, 0.19), false),
    const Cuboid('track-1', 'metal', Vec3(-0.98, -0.09, 0.0),
        Vec3(0.03, 0.32, 0.19), false),
    const Cuboid('track-1', 'metal', Vec3(-0.98, -0.09, 0.32999999999999996),
        Vec3(0.03, 0.32, 0.19), false),
    const Cuboid('track-1', 'metal', Vec3(-0.98, -0.09, 0.66),
        Vec3(0.03, 0.32, 0.19), false),
    const Cuboid(
        'body', 'ink', Vec3(0.78, -0.09, 0), Vec3(0.39, 0.56, 1.79), true),
    const Cuboid(
        'body', 'team', Vec3(0.78, 0.2, 0), Vec3(0.4, 0.12, 1.82), true),
    const Cuboid(
        'body', 'cyan', Vec3(0.78, 0.12, -0.91), Vec3(0.23, 0.1, 0.04), false),
    const Cuboid('track1', 'metal', Vec3(0.98, -0.09, -0.66),
        Vec3(0.03, 0.32, 0.19), false),
    const Cuboid('track1', 'metal', Vec3(0.98, -0.09, -0.33),
        Vec3(0.03, 0.32, 0.19), false),
    const Cuboid('track1', 'metal', Vec3(0.98, -0.09, 0.0),
        Vec3(0.03, 0.32, 0.19), false),
    const Cuboid('track1', 'metal', Vec3(0.98, -0.09, 0.32999999999999996),
        Vec3(0.03, 0.32, 0.19), false),
    const Cuboid('track1', 'metal', Vec3(0.98, -0.09, 0.66),
        Vec3(0.03, 0.32, 0.19), false),
  ],
};
