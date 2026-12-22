# Tabletop Siege v7 — Polish + QA Loop (Dec 22, 2026)

Built from a copy of v6 (v6/v5/backups untouched). QA audit of the duel
flow first, then lightweight polish from `docs/research-notes.md` P0.
No new packages, no protocol version change (old-shape messages still
valid), v6 heading/calibration targeting and fallbacks unchanged.

## Bugs found + fixed

1. **Podium reconnect loop (host)**: match-over sent no traffic, so
   guests saw 4 s of silence, dropped and reconnect-looped with a
   flickering "Reconnecting…" over the results. Host now heartbeats
   DUEL_STATE every 1 s in every phase.
2. **Host backgrounding on the podium auto-restarted the match**:
   pause/resume armed the countdown and `begin()` created a fresh
   match. A finished duel can no longer be paused or auto-begun.
3. **Pause burned the round clock**: backgrounding the host counted
   toward the 120 s round (instant timeout on return) and the
   next-round break. Duel deadlines now shift by the paused span +
   resume countdown, and duel progression is frozen during countdown.
4. **Ghost players**: a player who left mid-duel stayed alive forever —
   rounds could only end by shooting the ghost or waiting out the
   timer. Explicit LEAVE and reconnect-window expiry (15 s) now
   forfeit: eliminated, never revived, round/match decided at once
   (2v2 continues 1v2 until a whole team is gone). `nextRound()` also
   decides immediately if everyone else left during the break.
5. **Ammo not refilled for an untouched round winner**: refill keyed
   on HP increasing, so a 100 HP winner kept a half-empty magazine.
   Refill now keys on the round number and cancels any carried-over
   reload / held FIRE / AIM.
6. **Gun-switch ammo exploits/overflow**: switching to a smaller
   magazine left ammo above the max (e.g. 30/5, progress > 1), and
   switching mid-reload conjured the bigger magazine. Ammo is clamped
   and reload captures the gun being reloaded.
7. **Impossible shots recorded MISS events**: dead/self/friendly-fire
   claims aimed away recorded a miss and spammed kill feeds before
   rejection. Host now rejects them up front.
8. **Rematch dropped briefly-disconnected guests**: rematch removed
   every offline player, including one in a 1 s Wi-Fi gap. Players
   inside their 15 s reconnect window keep their slot (duel + wave).
9. **Wave results crash**: a player who left after END was missing
   from the roster and `_resultTile` threw on `firstWhere`. Falls back
   to "Player N". Results also sorted by kills.
10. **Team timeout stats**: timeout wins did not credit the winner's
    `roundWins` (elimination wins did) — podium numbers were wrong.
11. **Stale state**: `resetMatch()` kept last-hit/miss events and left
    flags; client kept a stale duel countdown after rematch. Both
    cleared. Mixed/invalid team maps can no longer index
    `teamRoundWins[-1]`.
12. **Room screen**: double-tap Connect could spawn two hosts/clients
    (re-entry guard added); join-dialog text controller leaked
    (disposed); lobby showed ALPHA/BRAVO labels in FFA/squad lobbies
    (now only in a 4-player duel).
13. **Wave pause menu**: returning from background resumed the game
    under the open pause menu; the menu now owns the resume. `_cue`
    setState is mounted-guarded. Reload button now explains itself
    (full magazine / next round) instead of doing nothing silently.

## Polish (research-notes P0, lightweight)

- **Home = 3 mode cards**: ROOM DUEL 2-4 (Room Duel + Join room),
  TABLETOP DEFENSE (PLAY + Create room), MARKER AR + TRAINING —
  staggered fade/rise entrance, PLAY visible without scrolling on
  small screens, all previous labels kept.
- **LOCKED target indicator** in the duel HUD: `◎ LOCKED: name`
  (green, reticle turns green) for marker-tag lock or calibrated
  heading-cone lock; clear amber `MISS ZONE — turn toward name` /
  `aim closer to their body`; honest `TARGET: name • centred aim`
  when uncalibrated. Updates with the camera frame.
- **Podium**: sorted standings with medals, team score, YOU marker,
  big one-tap `REMATCH — back to lobby` for the host, waiting text
  for guests. Calibration card / round banner / podium fade-rise in.
- **Left-handed AIM/FIRE swap**: the existing Settings toggle (was
  wave-only) now swaps the duel rings; relabelled accordingly.
- **Sound check**: fire = fire.wav, hit taken/dealt = hit.wav, kill =
  siege/blast.wav, eliminated = siege/defeat.wav, match win/lose =
  siege/victory.wav / defeat.wav (once, not on reconnect). Wave mode
  sounds were already wired. All respect sound/volume settings.
- **Settings**: PLAY SAFE checklist (stand in one spot, stop word,
  offline-LAN privacy) from the research notes.

## Verification

- `flutter analyze`: No issues found.
- `flutter test` excluding `network_test.dart` (known VM UDP timeout,
  passes CI): **116 passed** (104 v6 + 12 new `test/v7_qa_test.dart`:
  forfeit 2P/2v2/never-revive, team-timeout stats, resetMatch stale
  clear, podium heartbeat, podium background no-restart, pause clock
  shift, friendly/dead/self shot rejection, disconnect-expiry
  forfeit, rematch slot keeping, 3-card home, LOCKED/TARGET indicator
  + ammo refill + left-handed swap widget test).
- Not phone-tested. Honest limits: heading is still gyro/drag-relative
  to the calibration tap (drift possible; recalibrate or Skip);
  LOCKED in tagless mode means "inside your heading cone", not camera
  recognition of a person; host still trusts the client's blaster
  choice and 90 ms shot rate limit (no per-gun cooldown / shotSeq
  dedupe enforcement — normal client enforces cooldowns); a departed
  player's slot is only freed at rematch; 2v2 is still automatic at
  4 players.

## Changed files (for GitHub upload)

- `lib/game/duel.dart`
- `lib/network/host.dart`
- `lib/network/client.dart`
- `lib/screens/duel_arena_screen.dart`
- `lib/screens/start_screen.dart`
- `lib/screens/room_screen.dart`
- `lib/screens/settings_screen.dart`
- `lib/screens/game_screen.dart`
- `test/v7_qa_test.dart` (new)
- `CHANGES.md`

---

# Tabletop Siege v6 — Core Gameplay: Heading Targeting, Guns, 2v2 (Dec 22, 2026)

Built from a copy of v5 (v5/v4/backups untouched). Working > fancy:
every new system keeps the v5 fallback so a demo shot never does nothing.

## 1. Heading / calibration targeting (Light Wars-style)
- New pure logic `lib/game/heading_targeting.dart`: cone hit/miss,
  wrap-around angles, relative bearings around the circle, damage
  direction, stale/missing-heading fallback.
- Duel start shows a CALIBRATE card: face your opponent / arena centre,
  tap CALIBRATE = heading 0 (Skip keeps v5 centred aim). Recalibrate
  button stays in the HUD; heading degrees shown live.
- Players broadcast heading ~4x/s (new validated `HEADING` message,
  host rate-limits); shots carry heading/calibrated/blaster. Host is
  authoritative: hit inside a generous 40° cone of the opponent's
  relative direction (shotgun +12°, SMG +2°, sniper -10°, AIM-hold +8°),
  MISS with feedback when aiming away. Uncalibrated / missing / stale
  (>3 s) heading falls back to the v5 centred-aim body hit.
- Marker-tag lock (camera sees enemy tag near crosshair) bypasses the
  cone and still enables headshots; cover blocking unchanged.
- 4 players around a circle: opposite player is straight ahead,
  neighbours are ±45° — you must turn toward a side player to hit them.

## 2. AIM + FIRE rings UI (duel arena)
- Bottom-left AIM ring (hold = crosshair shrinks/steadies, wider cone),
  bottom-right FIRE ring (tap or hold to keep firing), big ammo count
  (e.g. Pistol 9/12) + reload button + auto-reload on empty.
- Round timer HUD (2:00 rounds, host clock; timeout = highest-HP
  player/team wins the round), kill feed (last 3 events), red
  hit-direction arc showing where damage came from, team score badge.

## 3. Guns (selectable on home, in lobby, and in Settings)
- Pistol 10 dmg / head 25, 300 ms, 12 mag. SMG 6 / head 12, 110 ms,
  30 mag. Shotgun spread: 24 close (<=2 m), 16 mid, 10 far, head 24,
  850 ms, 6 mag, widest cone. Sniper 34 / head 100 (only one-shot,
  head only), 1400 ms, 5 mag, narrowest cone.
- Damage applied consistently in room duel (host), marker duel, and
  wave mode (bot-HP scale 1/1/2/3). Old v5 gun names in saved settings
  map to the closest v6 gun.

## 4. Teams 2v2
- Exactly 4 players = ALPHA (slots 0,2) vs BRAVO (slots 1,3), friendly
  fire off (host rejects + fallback targeting skips teammates +
  teammate markers render green). Round ends when a whole team is
  eliminated; first team to 3 round wins takes the match.
- 2-3 players stay free-for-all, unchanged.

## 5. Settings / safety
- Sensitivity slider now applies live to duel aim (gyro + drag).
- Haptics toggle (existing, relabelled) and new Reduced flash /
  damage-effects safety toggle (weaker vignette, no blur/shake),
  both persisted. Diagnostics screen unchanged and working.

## Verification
- `flutter analyze`: No issues found.
- `flutter test` excluding `network_test.dart` (known VM UDP timeout,
  passes CI): all passed, including new `test/v6_core_test.dart`
  (22 tests: cone hit/miss, wrap-around, fallback, bearings, gun stats
  + shotgun falloff, friendly fire, team round/match win, timer +
  timeout, protocol bounds for new fields, simulated 2/3/4-player
  duels, and host-authoritative cone/gun/team/timer integration).
- Not phone-tested. Honest limits: heading is gyro/drag-relative to
  the calibration tap (no compass/ARCore), so drift or a sloppy
  calibration skews the cone — recalibrate or Skip for centred aim.
  Relative bearings assume players stand around a circle facing the
  centre. 2v2 is automatic at 4 players (no FFA choice at 4 yet).

---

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

## v8 — Compact duel HUD + person-gated hits (Dec 22, 2026)
User real-phone test found: (1) HUD overlay scattered/huge, FIRE cut off
screen edge; (2) firing anywhere damaged the opponent.

### HUD redesign (duel_arena_screen.dart)
- Corner HUD only: player list compact top-left, round/timer pill
  top-centre, own HP + heading top-right, lock/person pill small under
  top-centre, kill feed tiny top-right. Camera view mostly clear.
- One big FIRE button (92) fully on-screen at thumb corner, AIM (64)
  opposite, Reload/Calibrate small stacked beside FIRE, ammo compact.
  Left-handed mirror setting still swaps sides. SafeArea, no clipping;
  widget test at 360x800 verifies FIRE bounds + no overflow.

### Person-gated hits (ML Kit pose detection)
- Native: com.google.mlkit:pose-detection:18.0.0-beta5 (bundled model,
  on-device, offline) in NativeVisionController — pose landmarks ->
  display-normalized person box + head point over existing event channel.
- Dart: lib/game/person_gate.dart pure logic. Damage only if a person
  is at the crosshair AND calibrated heading agrees it is the opponent
  (or opponent marker tag locked). No person = "NO TARGET — aim at the
  player"; person but heading away = "NOT YOUR OPPONENT". Head zone =
  head landmark / top quarter of person box = headshot damage.
- 500ms detection smoothing, green PERSON box outline + status pill so
  players see why a shot hit/missed. No always-hit fallback anymore.
- Limits: ML Kit pose detects one prominent person, needs face/body
  reasonably visible; identity ("is the player") is heading+room logic,
  not face recognition; if pose detection unavailable on a device,
  marker-tag lock still works and HUD says detection unavailable.

### Tests
- test/person_gate_test.dart: gate logic (hit/headshot/no-target/
  not-opponent/marker) + 360x800 HUD layout. 124 tests pass excl.
  network_test.dart (VM UDP), analyze clean.

## v9 — launch crash fix (v8 crashed on tap-to-open)
- Root-cause hypothesis: ML Kit/Firebase auto-init ContentProviders run
  before MainActivity; with R8 minify+shrink on and no keep rules,
  reflection-loaded ML Kit registrars break -> launch crash. Pose code
  itself was already lazy/guarded, so crash was at provider init.
- Fix: removed MlKitInitProvider + FirebaseInitProvider from manifest
  (tools:node="remove"); ML Kit initialized manually via
  MlKit.initialize() in try/catch only when duel camera starts.
- Release minify/shrink disabled; proguard-rules.pro added with ML Kit/
  Firebase keep rules for future re-enable.
- MainActivity vision controller creation + dispose guarded try/catch;
  NativeVisionController.onMethodCall fully guarded.
- Added com.google.mlkit.vision.DEPENDENCIES=pose meta-data.
- App must launch even if ML Kit totally fails; person gate degrades
  to marker/heading with HUD notice. v8 HUD + person gate kept.

## v9.1 — CI APK size budget fix (no app code change)
- GitHub run #18: tests passed, split APKs built, then failed only at
  "APK over budget" — arm64 APK 41,543,598 bytes (~41.5MB) vs old
  40,000,000-byte budget in .github/workflows/android-apk.yml.
- Cause: ML Kit pose detection bundled model (~10MB) + v9 release
  minify/shrink disabled for launch-crash safety.
- Fix: per-ABI budget raised 40MB -> 60MB in android-apk.yml (single
  budget covering arm64-v8a/armeabi-v7a/x86_64), with explanatory
  comment; error now prints ABI, size, and budget.
- Deliberately NOT done: minify/shrink stay OFF (crash safety),
  split-per-ABI kept, no abiFilters narrowing. No Dart/Kotlin change.
