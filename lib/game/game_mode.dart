/// Shared game mode definitions reused across Solo, Training, and Camera AR.
enum GameMode {
  soloWave,
  training,
  cameraArDuel,
  cameraArFfa,
  teamBattle,
  squadDefense,
  elimination,
  droneSurvival;

  String get label => switch (this) {
        GameMode.soloWave => 'Solo 3-Wave',
        GameMode.training => 'Training',
        GameMode.cameraArDuel => 'Camera AR Duel',
        GameMode.cameraArFfa => 'Camera AR FFA',
        GameMode.teamBattle => 'Team Battle',
        GameMode.squadDefense => 'Squad Defense',
        GameMode.elimination => 'Elimination',
        GameMode.droneSurvival => 'Drone Survival',
      };

  bool get usesCameraMarkers => switch (this) {
        GameMode.cameraArDuel ||
        GameMode.cameraArFfa ||
        GameMode.teamBattle ||
        GameMode.elimination =>
          true,
        _ => false,
      };

  bool get isTeamBased =>
      this == GameMode.teamBattle || this == GameMode.squadDefense;

  int get minPlayers => switch (this) {
        GameMode.soloWave || GameMode.training || GameMode.droneSurvival => 1,
        _ => 2,
      };

  int get defaultDurationSeconds => switch (this) {
        GameMode.training => 20,
        GameMode.cameraArDuel => 120,
        GameMode.cameraArFfa => 180,
        GameMode.teamBattle => 180,
        GameMode.elimination => 180,
        GameMode.droneSurvival => 180,
        _ => 180,
      };

  int get defaultScoreLimit => switch (this) {
        GameMode.cameraArDuel => 10,
        GameMode.cameraArFfa => 15,
        GameMode.teamBattle => 20,
        GameMode.elimination => 5,
        _ => 0,
      };

  int get defaultLives => this == GameMode.elimination ? 3 : 0;
}
