# Tabletop Siege v2 — Changes (Dec 21, 2026 night)

Frozen working backup was NOT modified. All work is in this v2 copy.

## 1. Bot hit / HP (done)
- `lib/game/aim_math.dart`: `choose()` now falls back from the precise
  model-mesh hit to a generous whole-body angular zone. Radius grows as
  the bot approaches (progress) and for bigger types (tank/carrier).
  A bullet anywhere on/near the bot body registers damage; wild misses
  still miss. Nearest bot in the zone is hit.
- `lib/game/siege_game.dart`: HP bar now shows above **every** bot
  (previously only multi-HP types), so each hit's damage is visible.
  Existing HP values kept: drone 1, interceptor 2, tank 3, carrier 8.
- New tests: `test/body_hit_test.dart` (off-center body hit + HP loss,
  closer = bigger body, wild miss, nearest bot).
- Demo: PLAY, aim at the edge of a tank/carrier (not the centre) and
  fire — HP bar drops each hit until it dies.

## 2. Pistol sound + logo/home (done)
- `assets/audio/fire.wav`: replaced with a synthesized realistic pistol
  shot (sharp crack transient + low thump + blast decay + slide click +
  short echo, 44.1 kHz, normalized, soft-clipped). Same filename, so
  all existing fire-sound call sites use it automatically.
- `assets/images/logo.png`: new shield + crosshair + starship emblem
  (transparent PNG), registered in `pubspec.yaml`.
- `lib/screens/start_screen.dart`: logo above a bigger gold title with
  red glow, tagline "DEFEND THE TABLE • SURVIVE THE WAVES", red-framed
  hero panel, red PLAY button. Title/controls/Play texts unchanged.
- Demo: open app — new logo/home; fire in any mode — pistol sound.

## 3. Proper 1v1 duel body-target HP (MVP done, marker-based)
- New `lib/game/duel.dart`: `DuelState` — 100 HP per player, body bullet
  = 10 damage, headshot = 25, kill counting, respawn at 100 HP,
  `isHeadshotAim()` head zone (crosshair above opponent marker centre).
- `lib/screens/marker_ar_screen.dart`: firing at a registered opponent
  tag (ID 0/1) now deals body/headshot damage, HUD badge shows
  "OPP #id HP x/100 • KILLS n", feedback shows HIT/HEADSHOT/KILL with
  remaining HP, duel mode ends on the kill, results screen shows
  kills/headshots, rematch resets duel state. Existing cover occlusion
  still blocks shots, so hiding behind cover protects HP.
- New tests: `test/duel_test.dart` (10 body damage, 25 headshot,
  10 shots = kill, headshot zone).
- Demo: Marker AR / duel, opponent wears/prints tag 0 or 1, aim at
  their body and FIRE — HP drops 100→90→…; aim above the tag centre
  for headshot -25; 0 HP = KILL and match ends.
- Limits: body target is the registered marker zone (no ML body
  segmentation tonight); opponent HP is tracked on the shooter's phone
  (not yet synced over the LAN protocol to the opponent's phone);
  3-4 player FFA uses same logic per tag but was not separately tuned.

## Verification
- `flutter analyze`: No issues found.
- `flutter test` (all suites except `network_test.dart`): **74 passed**.
  The excluded UDP network test times out in this VM environment and
  passes in GitHub CI. Registration test passes.
- Not phone-tested. Build via GitHub Actions (manual workflow) or
  `flutter build apk --release` on a machine with Android SDK.
