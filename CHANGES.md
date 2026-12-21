# Tabletop Siege v4 — Animated Lobby + App Icon (Dec 22, 2026)

User ask: lobby page was not liked — make it cool, animated, good-looking
AND lightweight; also make the app icon (logo) cool.

## Lobby redesign (lib/screens/room_screen.dart, UI only)
- All logic preserved exactly: create/join, 6-digit code, host IP, nearby
  room discovery, roster 2-4, ready-up, aim-mode chips, register tag /
  arena / camera AR links, test aim, host START MATCH, countdown, results,
  rematch, leave. Same texts/labels as v3.
- Animated arena backdrop: dark-navy gradient + tactical grid + breathing
  neon green/red auras (one cheap CustomPainter, ~50 primitives, no blur,
  no images/videos, no new packages).
- Mode banner with shield logo: ROOM DUEL 2-4 (red/gold) or SQUAD DEFENSE
  (green), live player-count chip.
- Glowing room-code card: huge neon code, animated border/shadow, copy
  button (clipboard + confirmation), host IP.
- 2x2 player-slot arena: occupied slots are colour-coded cards (avatar
  ring, name, ALPHA/BRAVO, TAG/HOST/YOU/READY badges, aim mode) that pulse
  with a glow when READY; empty slots are dashed "WAITING FOR PLAYER..."
  cards with a soft shimmer. Join/ready/leave animate via AnimatedSwitcher
  (fade + scale).
- Segmented ready-progress bar, loadout line, status pill with pulsing
  connection dot, styled aim-mode chips and glass action buttons.
- READY button glows until pressed; START MATCH is a big red/orange
  gradient button that breathes/pulses only when everyone is ready, and is
  clearly greyed + locked before that. Countdown pulses in gold.
- Setup (create/join) and results screens restyled in the same language;
  staggered fade/rise entrance animations; setup -> lobby -> results
  cross-fade.
- Performance: two AnimationControllers total (one-shot entrance + one
  shared breathing pulse); every glow repaints only its own small widget
  behind RepaintBoundary; controllers disposed; no heavy assets added.

## App icon (launcher)
- New bold gaming icon: neon-green shield + red crosshair + gold starship
  on dark-navy tactical grid, no text, readable at small size.
- Replaced ic_launcher.png at all densities (mdpi 48, hdpi 72, xhdpi 96,
  xxhdpi 144, xxxhdpi 192).
- Added adaptive icon (mipmap-anydpi-v26/ic_launcher.xml) with transparent
  foreground at 108/162/216/324/432 and navy background colour; manifest
  android:icon reference unchanged (@mipmap/ic_launcher).
- 512x512 preview saved at assets/images/app_icon_512.png (not registered
  in pubspec; launcher icons do not need it).

## Verification
- flutter analyze: No issues found.
- flutter test (excluding network_test.dart, known VM UDP timeout that
  passes in CI): 80 passed, 0 failed.

---

# Tabletop Siege v3 — Room Duel (Dec 22, 2026)

User correction: duel is a ROOM fight, not only Marker AR. All players
enter a room (max 4), fight each other, last alive wins the round, then
the next round starts. Damage must show on screen PUBG-style.

## Room Duel FFA (new)
- Home button renamed "Room Duel 2-4". Host creates a duel room and
  shares the 6-digit code; up to 4 players join on the same Wi-Fi /
  hotspot, ready up in the lobby, host taps START MATCH and everyone
  enters the duel arena (not wave defense). Normal Create/Join room
  squad defense is unchanged.
- Each player wears/holds their marker tag: host #0, others #1, #2, #3
  (tags 2 and 3 now registered in the vision service). Camera on,
  crosshair centre, aim at an enemy player's tag/body and FIRE.
  Body hit = 10 damage, head zone (crosshair above tag centre) = 25.
  Name + HP bar render above each enemy tag; HUD lists every player's
  HP / round wins / kills. Registered cover tags still block shots.
- Network sync: new validated protocol messages DUEL_HIT (guest claim)
  and DUEL_STATE (host broadcast). Host-authoritative: host applies
  damage/rounds and broadcasts state to all phones (120 ms hit rate
  limit per shooter). Room type travels in WELCOME/LOBBY/START so
  joiners enter the duel arena automatically.
- PUBG-style damage feedback on the victim's phone: red blood
  vignette from screen edges, blur pulse, screen shake, heavy haptic,
  hit sound, HP bar drops; persistent red vignette under 30 HP;
  ELIMINATED banner + spectating; kill feed ("X eliminated Y").
- Rounds: last player alive wins the round -> winner banner +
  scoreboard -> 4 s countdown -> next round, everyone respawns at
  100 HP. First to 3 round wins = match winner screen; host can send
  everyone back to the lobby for a rematch.
- New files: lib/screens/duel_arena_screen.dart, DuelMatch rules in
  lib/game/duel.dart, test/duel_match_test.dart (6 tests: damage,
  elimination, round win/reset, match win, wire round-trip, protocol
  bounds).
- Verification: flutter analyze clean; flutter test excluding
  network_test.dart (known VM UDP timeout, passes in CI): 80 passed.
- Honest limits: body targeting is the worn marker tag zone (no ML
  body segmentation); 2-4 phone network play was not physically tested
  here, only unit/protocol tests; no direction-of-damage indicator yet.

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

## v5 — Room Duel damage fix (real-phone test failure)
Root cause: firing only counted if the camera detected the enemy's printed
marker tag, registered as a player, inside a small crosshair radius. In the
real 2-player test no tag was detected, so every shot was a silent no-hit:
sound played, zero damage, HP never moved. Host/protocol/HP logic were fine.
Fix in duel_arena_screen.dart + duel.dart:
- Generous whole-body hit zone (radius 0.48 of screen) for any detected
  enemy marker; registration-role check removed for player tags.
- Light Wars-style fallback: if no marker is detected, firing counts as a
  body hit (-10) on your current opponent (last targeted, else lowest-HP
  alive opponent). A shot can only MISS when an enemy marker is visibly
  detected far from the crosshair. Firing never does nothing.
- Every shot shows HIT -10 / HEADSHOT -25 / MISS / BLOCKED feedback plus a
  red hitmarker on the crosshair; victim red damage screen unchanged.
Tests: test/duel_hit_flow_test.dart (fallback targeting + full
claim->host damage->state HP 100->90->kill->round win flow).
How to test: uninstall old, install v5 on both phones, same Wi-Fi/hotspot,
host Room Duel 2-4, guest joins with code, ready, START, face each other
and FIRE — opponent HP drops 100->90 each hit, victim screen flashes red.
Marker tags optional now; wearing one enables headshots (-25 aim above tag).
