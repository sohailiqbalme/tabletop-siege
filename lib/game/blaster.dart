/// Fictional lightweight tactical blasters selectable across Solo & Squad modes.
enum BlasterType {
  m416Pulse,
  viperBurst,
  scatterArc;

  String get label => switch (this) {
        BlasterType.m416Pulse => 'M416 Pulse',
        BlasterType.viperBurst => 'Viper Rail',
        BlasterType.scatterArc => 'Scatter Arc',
      };

  String get role => switch (this) {
        BlasterType.m416Pulse => 'Balanced • Rapid',
        BlasterType.viperBurst => '2× Damage • Heavy',
        BlasterType.scatterArc => 'Wide Hit • Lite',
      };

  int get damage => switch (this) {
        BlasterType.m416Pulse => 1,
        BlasterType.viperBurst => 2,
        BlasterType.scatterArc => 1,
      };

  int get cooldownMs => switch (this) {
        BlasterType.m416Pulse => 240,
        BlasterType.viperBurst => 520,
        BlasterType.scatterArc => 360,
      };

  int get maxEnergy => switch (this) {
        BlasterType.m416Pulse => 100,
        BlasterType.viperBurst => 100,
        BlasterType.scatterArc => 100,
      };

  int get energyPerShot => switch (this) {
        BlasterType.m416Pulse => 5, // 20 shots per cell
        BlasterType.viperBurst => 20, // 5 heavy rail shots per cell
        BlasterType.scatterArc => 10, // 10 wide shots per cell
      };

  int get reloadMs => switch (this) {
        BlasterType.m416Pulse => 1200,
        BlasterType.viperBurst => 1600,
        BlasterType.scatterArc => 1350,
      };

  /// Extra aim tolerance (degrees) to help touch / budget-phone players.
  double get hitBonusDegrees => switch (this) {
        BlasterType.m416Pulse => 0.0,
        BlasterType.viperBurst => 0.0,
        BlasterType.scatterArc => 2.5,
      };

  int get colorArgb => switch (this) {
        BlasterType.m416Pulse => 0xFF34FFA0,
        BlasterType.viperBurst => 0xFF38BDF8,
        BlasterType.scatterArc => 0xFFFACC15,
      };
}
