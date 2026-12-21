import 'enemy.dart';

List<EnemyType> squadWave(int wave, int n) {
  const scout = EnemyType.drone, tank = EnemyType.tank;
  return [
    if (wave == 3) EnemyType.carrier,
    for (var i = 0; i < (wave == 3 ? 2 * n : 4 + 2 * n); i++) ...[
      scout,
      if (wave == 2 && i < 2 * n) i.isEven ? tank : EnemyType.interceptor,
      if (wave == 3 && i.isEven) tank,
    ]
  ];
}

int durationTicks(EnemyType kind, int wave) => switch (kind) {
      EnemyType.drone => wave == 1 ? 270 : 240,
      EnemyType.interceptor => 180,
      EnemyType.tank => 330,
      EnemyType.carrier => 0
    };

class Stats {
  int shots = 0, hits = 0, kills = 0, assists = 0, breaks = 0;
  int get accuracy => shots == 0 ? 0 : (100 * hits / shots).round();
  List<int> row(int id, bool online) =>
      [id, online ? 1 : 0, kills, assists, breaks, shots, hits];
}
