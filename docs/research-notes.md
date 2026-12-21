# Tabletop Siege — Research Notes: Light Wars AR + AR Laser Tag / Mobile FPS UI

Date: 2026-12-22 (overnight research). No code changes.
Scope: Light Wars AR: Laser Tag Party (Sunbird Creative Labs LLC, Season 1 v8.0.x, Dec 2026) + competitors / mobile-FPS HUD patterns, mapped to our Flutter offline-LAN Android game **Tabletop Siege**: room duel 2–4 tagless, rounds, PUBG-style damage feedback, tabletop wave defense, low-end phones, professor demo.

> Source caution: much detail comes from independent fan wikis/guides (lightwarsar.wiki, lightwarsar.org) summarising official lightwarsar.com + store listings, checked 18–21 Dec 2026. Treat exact numbers as reported, not guaranteed. Contradictions exist (e.g. “no crosshair by design” vs screenshots/reviews showing a crosshair/reticle; older “Cooldown Device” now stated removed). Prefer official pages for safety/terms/monetisation.

## 1. Light Wars AR — what it is

- Phone-as-blaster AR laser tag: rear camera shows real private room/yard, motion sensors aim, gun/HUD drawn on screen, nothing fired, no vests/sensors/projectiles. Everyone stands in one spot and turns left/right; walking/running/jumping is against safety rules.
- 18+ only (Terms effective 17 Dec 2026), private indoor space / enclosed private yard only, never public. Needs internet for multiplayer (private online room), same app version, camera + motion + nearby/local-network permissions. iOS/iPadOS 18+; Android needs AR services / supported device — a real friction point on low-end/budget Android (Infinix/Poco/Xiaomi/Realme/Tecno complaints in social comments).
- Core loop: Home → pick mode → squad lobby (4-letter code / nearby join) → pick gun → host sets Armory Rules → Start Match → AIM/FIRE → hit feedback / Tag Card → podium top 3 → Supply Drop / progression → rematch.

## 2. Modes

| Mode | Players | Goal / pacing | Notes |
|---|---|---|---|
| Free For All (FFA) | 2–4 | Last player standing | Simplest, fastest rematch, no team assignment. Best first session. |
| Teams | Up to 6 (3v3) | Out-tag opposing team, shared scoreboard | For 5–6 phones; host Armory Rules decide if upgrades count. Win condition/minimum not clearly published in some guides. |
| Solo | 1 | Drone waves + bosses in your room | 5 drone types (Scout, Assault, Striker, Bulwark, Hunter); 11 named bosses, each once between waves 5–50, then Overcharge waves. Boss cores drop power-ups (PATCH, SHOCK, EYE, HELPER, PIERCE, SHRAPNEL, SUPPLY DROP in reports). Kills drop L-Bucks (reported up to wave 100 in 7.0.15 notes). No lobby/code — ideal permission/aim test. |
| Practice | 1 | Low-pressure warm-up | Test permissions, aiming, controls before inviting anyone. |
| Even Footing / Armory Rules | Lobby switch | Everyone base stats + factory builds | Fairness switch so newcomers are not outgunned by a full armory. |

Takeaway: three clear choices on Home, no maps to learn (“room is the map”), Solo doubles as tutorial/permissions check.

## 3. Controls / HUD (AIM/FIRE rings, ammo, timer)

- Reported HUD layout from official screenshots: **AIM ring and FIRE ring at bottom corners, ammo bar on right, grenade button on left, match timer at top**, health (500 HP) + ammo count e.g. 30/30 visible, gun model bottom-centre.
- **AIM** = bring up sights / steady/settle reticle; **FIRE** = tap to shoot. Turn body/phone to aim; no virtual joystick movement.
- Design claim: **no crosshair, radar or chat on purpose** — aim down sights, talk/look around in real life. Other pages/reviews describe crosshair/reticle/kill feed — likely ADS reticle vs hip-fire distinction, or version drift. Lesson: decide one clear rule and teach it in Practice.
- **Ammo is automatic**: when dry, fresh magazine handed + auto-reload (v8.0.2); no ammo scavenging/pickups to walk to (safety). Older clip showed “+1 MAGAZINE” pickup — superseded. Player must track count and use cover during reload pause.
- Timer at top centre; short rounds. Exact round length not consistently published in sources reviewed — do not copy a number blindly.
- Gear buttons separate from FIRE: grenade / flashbang / smoke.

## 4. Guns / armory

- **23 Season 1 guns**, 5 families: pistols, SMGs, rifles (incl. marksman/sniper), shotguns, heavy. Free: Viper (starter) + Onyx. Top examples reported: Kestrel sniper 93 dmg/80 rpm/4 mag, Warthog shotgun 95 dmg/2 shells, Havoc rocket launcher 188 dmg/1 per reload, Mammoth LMG large mag. Caracal exclusive to Shaka Pass ELITE tier 50. Rest unlock with L-Bucks (reported 84–3,360).
- Transparent stats: **damage per hit, fire rate (rpm), magazine capacity**; no range stat. Most guns ~120–140 DPS if every shot hits (official-site claim in guides). Every player **500 HP**, so hits-to-kill is readable.
- **Gunsmith**: 9 part slots (optics, muzzle, barrel, magazine, trigger, stock, etc.), parts 15–120 L-Bucks, bought once, fit every compatible gun; factory parts default. Season 1 replaced per-gun tiers/XP with parts. Claim: paid part beats factory at something without making anything else worse (i.e. straight upgrades — pay/grind power, hence Even Footing).
- Throwables: grenade (damage, blast zone), smoke (blue cloud, blocks sightlines), flashbang (no damage, whites out nearby screens incl. thrower; with HIDE FLASHES it darkens instead). No Cooldown Device in current FAQ (older guides outdated).

## 5. Damage feedback

- Live hit markers + damage updates on screen the moment a shot lands; every phone updates live.
- **Tag Card**: when you tag a rival, your card fills their screen — victim knows exactly who got them. Podium top 3 with guns displayed after match.
- Red visor/screen flash when taking fire (clip/guide descriptions), haptics for shots/hits (can be turned off), recoil feel.
- Kill feed reported in FPS-guide page; ranks next to usernames in squad room; public leaderboard.
- Weakness to learn from: 500 HP + many hits can feel spongy/unrealistic in comments; if feedback is weak, players ask “did that count / are they out?” — exactly our room-duel bug risk (shots, no visible damage).

## 6. Lobby / room flow

1. Install on every phone, allow camera/motion/nearby, update to same version.
2. Host taps FFA/Teams on Home → squad room opens with **4-letter code**.
3. Friends tap Join (nearby discovery) or type code (reliable fallback).
4. In lobby: everyone picks gun; host sets mode + Armory Rules/Even Footing; host confirms every name appears.
5. Clear space / safety check → host taps **Start Match**.
6. Results podium → Supply Drop (up to 10/day, 1 per finished squad match + Solo bosses) → rematch.
- Friction: internet required even face-to-face, version mismatch, permissions, AR-device support, bright even light needed (dark/blank walls/mirrors/glass cause drift), battery/heat.

## 7. Safety settings

Official safety page + v8.0.2 SAFETY settings:
- Settings → SAFETY: **turn off haptics**, **HIDE FLASHES** (hide/soften muzzle/blast flashes; flashbang darkens instead of whiting out). Comfort only, no gameplay change. Still warns photosensitive users to consult doctor.
- **Play Safe briefing** before first play / after major updates; **check-surroundings prompt every PLAY** before mode pick.
- **Speed lock** (TOO FAST in vehicle/bike, controls held, Solo pauses), **no-play zones** near restricted places, **TOO DARK** low-light warning, **NO SHOOTING PEOPLE in Solo** (on-device person detection blocks shot, camera images never leave phone per official claim).
- Rules: stand in spot, turn only, clear floor, away from stairs/glass/water, never aim at non-players, stop word, breaks for heat/eyes, private space only, 18+.
- Privacy: camera/location/nearby permissions; store privacy labels may list coarse location, identifiers, email, purchase history, usage/diagnostics (developer-declared, Apple notes unverified). Guest play available.

## 8. Monetisation / ads / account friction

- Free to download/play all modes; no multiplayer subscription. Optional purchases: L-Bucks packs (100/550/1,200/7,000/15,000), Founder’s Kits, fixed cosmetic packs, **Shaka Pass ELITE** one-time per season (reported $9.99, varies; not a subscription, does not buy tiers/XP).
- **Supply Drops cannot be bought** — earned by play/rank/daily login/free pass lane, odds/outcomes shown, “money never buys random rewards” (Terms). Daily Spin free once/day. Ranks at career squad wins (reported 5/15/30).
- **Rewarded ads opt-in only**, reward stated before watching, never required; personalised only with consent (18+).
- Account: **guest or Apple/Google sign-in**; guest progress tied to device (delete app = lose profile); purchases tied to store/account, Restore Purchases path; account deletion in Settings. Friction: sign-in/restore confusion, server-busy / phone-can’t-be-verified messages, leaderboard/rank pressure, grind/pay power unless Even Footing on.
- For a student demo this whole layer is anti-pattern: account, currency, pass, drops, ads all delay first shot.

## 9. Competitor patterns worth adopting

- **Father.IO** (Proxy42, 2018, stale): GPS radar/satellite map, 16v16 / 32 FFA, 4 weapons, abilities (ammo/medical/EMP/claymore), headshot range — but needs Inceptor hardware + internet + outdoors. Lesson: radar/abilities are exciting, hardware/online/public play kills accessibility/safety. Do not chase scale.
- **laser tag NOW!!!** (Devpost hackathon, peer-to-peer, no server): reticle **locks when player in aim cone**, host/join lobby, roles Light/Regular/Heavy, FFA or 2-team, tune match length/player count, hearts health + floating health bar, power-ups (Medpack/Overdrive/Cloak/Reflector), forward minimap/radar, live kill feed, full-screen **ELIMINATED BY:** takeover, spectator + kill clips, no accounts. Lesson: lock-on feedback, role choice, elimination takeover, legibility over live camera are high-value; UWB/ARKit is not available to us on low-end Android.
- **Neon Laser Tag Online** (social promo): name → gun → marker colours → create room (6-letter code, max 7) → ready up → host START → camera permission → centre crosshair, body +10 / head headshot, cover blocks damage, LAST PLAYER WINS + PLAY AGAIN. Lesson: ready state, head/body scoring clarity, one-tap rematch.
- **Down The Drone / offline AR shooters**: fully offline, no ads, one IAP — contrast with online-only laser tag. Lesson: offline is a feature to headline.
- **PUBG Mobile / mobile FPS HUD**: flashing **damage-direction indicator** toward shooter, minimap sound/footstep direction icons (for muted/no-headphone play), kill feed top-right, compass, health/ammo at a glance, hit markers + damage numbers (colour = normal/critical), 3D Get-Hit Hint arrow with colour/opacity settings, reduced recoil + slight aim assist + gyro fine-aim, HUD customisation/opacity. General mobile-FPS guidance: distinct thumb zones, no overlapping actions, strong silhouette contrast, damage direction + hit feedback + weapon audio, restrained HUD, consistent feedback language (headshot vs armour vs suppression), haptics/screen-shake/recoil conservative — overdone shake/bloom confuses.

## 10. What to AVOID

- **Copying assets/branding/names**: no Light Wars name/logo/gun names (Viper/Onyx/Havoc/Kestrel…), L-Bucks, Shaka Pass, Tag Cards branding, Supply Drops, boss/drone names, screenshots, sounds, UI art. Borrow only generic patterns (rings, code lobby, podium) with our own names/visuals (Tabletop Siege, blasters, Siege Cards/Elimination banner if renamed clearly).
- **Heavy graphics / AR dependence**: photoreal guns, ARCore/ARKit world tracking, person detection, GPS/no-play zones, UWB — breaks low-end phones, professor demo, offline LAN. Camera passthrough is optional flavour, never required to hit.
- **Paywalls / grind power**: currency, pass, loot/drops, unlockable stronger guns, rewarded ads, account sign-in, daily login, leaderboard pressure. In a 2–4 player classroom duel, any power gap feels unfair; Even Footing should be the only footing.
- **Online-only / version / permission friction** before first shot; public-space play; walking-while-aiming; flashbang white-out without hide-flashes option; spongy HP with weak feedback; hidden stats/range falloff; chat/radar clutter if it distracts from real-room play (decide deliberately).

## 11. Recommendations mapped to Tabletop Siege

Context: Flutter, offline LAN Android, room duel 2–4 **tagless** (no printed markers — confirmed preference), rounds, PUBG damage feedback, tabletop wave defense, low-end phones, professor demo. Priority = first shot in <60s, every hit unmistakable, demo survives bad Wi-Fi/light.

### P0 — must have for demo
1. **Home = 3 big cards only**: `Room Duel (2–4)`, `Tabletop Defense (Solo/Waves)`, `Practice / How to Play`. No account, no currency, no store. Practice = 30s aim/fire/reload drill + permission/LAN check (Light Wars Solo-as-tutorial, without drones grind).
2. **Lobby flow copy (generic pattern, own words)**: Host → big 4-letter room code + host IP/QR fallback → Join by code or nearby list → player list with ready ticks + colour/blaster pick → host sets rounds (e.g. first to 3 / best of 5), round timer (60/90s), HP → Start. Show “same Wi-Fi / hotspot, no internet needed” on lobby. Handle join-late/disconnect with plain message + rejoin same code.
3. **Tagless duel honesty**: since no markers/UWB/AR tracking, do not pretend camera knows who is who. Use explicit target selection/lock: centre reticle + tap/hold AIM ring to lock nearest opponent in aim cone / cycle target, FIRE sends hit to locked target via LAN host-authoritative state. Show locked name+colour ring around reticle (“LOCKED: Sohail”). If no lock, FIRE = miss tracer + “No target locked” — never silent no-damage. This directly fixes “shots, no health drop”.
4. **AIM/FIRE rings, thumb zones**: AIM bottom-left ring (hold = ADS zoom + tighter spread/lock faster), FIRE bottom-right big ring (hold for auto on SMG-type, tap for others), grenade/ability small button above AIM, reload tap on ammo bar. Ammo bar + count right side, timer top-centre, HP bar bottom-centre, round pips top. Big touch targets, high contrast, works muted.
5. **PUBG damage feedback stack (both sides, every hit)**:
   - Shooter: hitmarker X (white=hit, red=elimination, yellow=head/critical if implemented), damage number pop, target HP bar tick down, hit sound + short haptic, kill feed top-right (“Farhan ▸ Sohail”).
   - Victim: red edge vignette flash (respect Hide Flashes), **damage-direction arc/arrow** toward shooter (relative bearing from lock/host data; if bearing unknown, show shooter name/colour banner — do not fake direction), HP bar shake + number, distinct hurt sound/haptic, screen shake small/conservative.
   - Elimination: full-screen takeover 1.5s (“ELIMINATED BY …” own styling) → spectator/round-end, podium/round score, PLAY AGAIN / REMATCH one tap.
6. **Readable combat numbers**: 100 HP (not 500) for demo, 3 blasters only with transparent dmg/rpm/mag on pick card (e.g. Pistol balanced, Scatter close/high, Pulse fast/low — own names/stats). Auto-reload when dry + reload ring/progress + “RELOADING” — no pickups, no walking. Even stats for all; host “Fair Play: ON” locked for demo.
7. **Rounds**: countdown 3-2-1, round timer, last-standing or highest HP at timeout, round-win pips, match podium (1st/2nd/3rd + stats: hits, accuracy, eliminations), rematch keeps lobby. Short rounds = professor can see full loop in 2–3 min.
8. **Safety/comfort settings (one screen)**: Haptics on/off, Hide Flashes, Screen Shake on/off, Sound on/off, Left-handed swap AIM/FIRE. Pre-match checklist card: clear space, stand in spot/turn only, aim only at players, stop word. No GPS, no camera upload, state “offline LAN, no account, no data leaves phones” — strong demo/ethics point.

### P1 — tabletop wave defense (Solo/co-op flavour)
9. Waves on tabletop: enemies approach carrier/base, boss every few waves (own names/designs), between-wave 10s breather + choose 1 of 3 free power-ups (Repair / Overdrive fire-rate / Shield — generic, no currency). Wave banner, enemies-left counter, base HP bar. Reuse same AIM/FIRE/ammo/feedback HUD so duel teaches defense and vice versa.
10. Roles/loadout lite: Light/Regular/Heavy style choice only if stats stay fair (speed of lock vs HP vs damage trade-off, shown plainly); otherwise blaster pick is enough. Power-up drops in-world with icons + pickup sound; no minimap unless tabletop view needs it — small forward radar arc is cheaper than full minimap.

### P2 — polish if time
11. Kill clips/spectator, custom elimination card colours/names (free, local only), HUD opacity/size slider, gyro fine-aim toggle (off by default on low-end), accuracy stats, host migration note. Skip leaderboard/accounts/cloud.

### Low-end / Flutter implementation notes (design constraints, not code)
- 2D/vector HUD + simple sprites/shapes over camera or plain tabletop background; cap particles, no bloom/blur stacks, reuse painters, `RepaintBoundary` around HUD overlays, avoid per-frame allocations, target stable 30fps over pretty 60. Test on weakest available phone + muted + bright classroom light.
- Host-authoritative LAN state for HP/rounds/timer; clients send fire/lock intents only; timestamp + sequence hits so feedback matches health drop. Show ping/host indicator small in lobby, not in combat HUD.
- Demo script built into Practice: host/join → lock → hit (see both screens) → elimination → podium → rematch → wave defense 1 wave. If LAN fails, Solo Defense + Practice still demoable offline.

## 12. Top recommendations (summary)

1. Three-card Home, no account/money/ads; Practice doubles as LAN/permission check.
2. 4-letter code lobby + ready ticks + host round/timer/HP settings + one-tap rematch/podium.
3. Tagless = explicit AIM lock with named target ring; unlocked FIRE clearly misses — never silent.
4. AIM/FIRE bottom-corner rings, ammo right, timer top, HP bottom; auto-reload, 100 HP, 3 fair blasters with plain stats.
5. PUBG feedback stack: hitmarker + damage number + kill feed for shooter; red vignette + direction arc/name banner + haptic for victim; elimination takeover.
6. Safety screen: haptics/flashes/shake/sound/left-handed + stand-in-spot checklist; headline offline-LAN privacy.
7. Wave defense reuses same HUD; boss/power-up choices free between waves.
8. Avoid copied names/assets, ARCore/heavy 3D, pay/grind power, online-only friction.

## Sources

Light Wars official / guides:
- https://lightwarsar.com/play/light-wars-ar-gameplay/
- https://lightwarsar.com/safety/
- https://lightwarsar.com/terms-of-service/
- https://lightwarsar.wiki/guides/game-modes/
- https://lightwarsar.wiki/guides/light-wars-ar-gameplay/
- https://lightwarsar.wiki/guides/loadouts-power-ups/
- https://lightwarsar.wiki/guides/laser-tag-gun-app/
- https://lightwarsar.wiki/guides/real-life-laser-tag/
- https://lightwarsar.wiki/guides/real-life-fps-game/
- https://lightwarsar.wiki/guides/safety-settings/
- https://lightwarsar.wiki/guides/purchases-restore/
- https://lightwarsar.org/
- https://lightwarsar.org/guide/modes/
- https://lightwarsar.org/guide/free-and-supply-drops/
- https://togame.io/b/light-wars-ar/
- https://fzook.com/light-wars-ar-laser-tag-review/
- https://boltesports.com/is-light-wars-ar-safe-parents-guide/

Competitors / patterns:
- https://devpost.com/software/laser-tag-1aruf7
- https://father.io/
- https://play.google.com/store/apps/details?id=com.proxy42.father.io
- https://www.kidastudios.com/apps/down-the-drone/guides/best-free-ar-shooting-games-iphone.html
- https://www.kidastudios.com/apps/down-the-drone/guides/ar-shooter-games-compared.html
- https://www.androidauthority.com/pubg-vs-pubg-mobile-858416/
- https://thegaming.space/designing-for-the-tactical-thumb-practical-moves-to-win-the-
- https://mmokb.com/pubg-battlegrounds-ui-and-settings-guide/
