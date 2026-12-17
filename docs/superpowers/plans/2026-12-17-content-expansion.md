# Aetheria 3D - Content Expansion Round

Owner directive: add items, skills, styles, monsters, effects, animations, story line, assets, vault. FPS targets: min 60, mid 90, max 120 (selectable graphics quality). Asset vault: fill locally toward 5 GB (hard ceiling 10 GB).

Inherited constraints (still binding): Godot 4.7.x, GDScript only, save format stays backward compatible (unknown fields tolerated), bot plays the whole game, every task ends with a green full harness and a commit, every task gets an independent review.

Environment reality: no image/model generation. Real HD assets come from CC0 sources (Poly Haven) - downloaded, credited, and wired. The 5-10 GB figure is a vault budget, not an APK target: the shipped APK must stay installable (Play base-APK limits), so only wired assets ship and the rest stays in the local vault with a manifest.

Execution order (file ownership is the parallelization map): 39 -> 40 -> 41 -> 42 -> 43 -> 44 -> 45, strictly sequential because the content tasks share game.gd/bot.gd/ui.gd.

---

## Task 39: Wire the real HD assets

**Files:** Modify `godot/scripts/textures.gd`, `godot/scripts/models.gd`, `godot/scripts/graphics.gd`, `godot/tests/textures_test.gd`, `godot/tests/models_test.gd`, `godot/tests/graphics_test.gd`, `godot/tests/player_test.gd`, `godot/tests/enemies_test.gd`
**Do NOT touch:** `main.gd`, `ui.gd`, `menu.gd`, `game.gd`, `bot.gd`

Steps:
1. Textures loader: accept JPG sources from `godot/assets/textures/hd/` (Godot imports jpg natively) mapped per surface (grass_ground -> terrain, bark_brown_01 -> bark, rock_06 -> rock, leaves_forest_ground -> leaves, dirt -> dirt variant), returning albedo plus normal and roughness textures; keep PNG drop-in first and procedural fallback last. Remove the user:// disk cache for real files, keep it for procedural. Style rule (owner critique): ONE coherent look - photoreal Poly Haven only; procedural stays only as a fallback, never mixed in when a real file exists.
2. Models loader: support `.gltf` folders in `godot/assets/models/hd/` - full set now includes island_tree_01 (32k tris after optimization), grass_medium_01, moon_rock_01, boulder_01, shrub_02, fern_02, dead_tree_trunk(_02), stone_fire_pit, wooden_crate_01, wooden_axe, food_apple_01, wooden_lantern_01, tree_stump_01, rock_moss_set_01/02, grass_medium_02, namaqualand_boulder_02, rock_09, dry_branches_medium_01 - as well as `.glb` drop-ins. Map every primitive the game currently fakes to a real model where one exists (campfire -> stone_fire_pit, crate/axe/apple/lantern props, bush -> shrub_02, fern, stump, dead trunks, boulders), scale to the game's sizes, and keep primitives only as fallback. Guard against missing/corrupt files exactly like the GLB path.
3. Graphics: load `godot/assets/sky/puresky_1k.hdr` as the sky (PanoramaSkyMaterial) when present; keep ProceduralSkyMaterial fallback.
4. Update the GLB drop-in tests that break when real files exist (the parked minor: skip guards using ResourceLoader.exists).
5. Document the asset mapping and licenses in `godot/docs/EXPORT.md` + point to `godot/assets/CREDITS.md`.
6. `godot --headless --import`, full harness, commit.

---

## Task 40: Items, inventory depth, equipment

**Files:** Modify `godot/scripts/inventory.gd`, `godot/scripts/game.gd`, `godot/scripts/bot.gd`, `godot/scripts/ui.gd`, `godot/scripts/main.gd`, `godot/tests/inventory_test.gd`, `godot/tests/game_test.gd`, `godot/tests/bot_test.gd`, `godot/tests/ui_test.gd`
**Create:** `godot/scripts/items.gd`, `godot/tests/items_test.gd`
**Do NOT touch:** `enemies.gd`, `fx.gd`, `models.gd`, `player.gd`

Steps:
1. `items.gd` item catalog: id, name, kind (material/consumable/weapon/armor/trinket), rarity (common..legendary), stats, stack size, description. Expand: 3 weapons, 3 armor pieces, potions (heal, stamina), trinkets with small bonuses, new materials.
2. Equipment slots (weapon, armor, trinket) in the inventory with stat aggregation; keep the saved JSON backward compatible (old saves load with empty slots).
3. Rarity-based stat rolls with the game RNG (deterministic).
4. Crafting recipes for the new items; bot crafts and equips upgrades, drinks potions when low.
5. UI: equipment row, item tooltips (name, rarity color, stats) in the craft panel/backpack, rarity colors.
6. Tests: catalog integrity, equip/unequip stat math, save round-trip with old and new saves, bot equip/potion behavior, tooltip content.
7. Full harness, commit.

---

## Task 41: Skills and combat styles

**Files:** Modify `godot/scripts/player.gd`, `godot/scripts/game.gd`, `godot/scripts/bot.gd`, `godot/scripts/ui.gd`, `godot/scripts/main.gd`, `godot/scripts/progression.gd`, `godot/tests/player_test.gd`, `godot/tests/game_test.gd`, `godot/tests/bot_test.gd`, `godot/tests/progression_test.gd`
**Create:** `godot/scripts/skills.gd`, `godot/tests/skills_test.gd`
**Do NOT touch:** `enemies.gd`, `fx.gd`, `models.gd`, `inventory.gd`

Steps:
1. `skills.gd`: skill definitions with cooldown, stamina cost, unlock level - dash (i-frames), heavy strike (AoE), heal, block. Two combat styles: Sword & Shield (melee focus) and Ranger (bow, range focus) switchable in-game; each modifies base stats and available skills.
2. Player: stamina resource (already saved as optional field), skill execution with cooldowns, block/damage reduction, bow projectile for Ranger style.
3. Bot: chooses skills by situation (dash to escape, heal when low, heavy strike on clusters), uses the style that fits its equipment.
4. UI: skill bar with cooldown radial fills, style switcher button, touch-sized.
5. Tests: cooldown gating, stamina costs, style stat changes, projectile hit math, bot skill usage, save compatibility.
6. Full harness, commit.

---

## Task 42: Monsters, elites, boss

**Files:** Modify `godot/scripts/enemies.gd`, `godot/scripts/game.gd`, `godot/scripts/bot.gd`, `godot/scripts/models.gd`, `godot/tests/enemies_test.gd`, `godot/tests/game_test.gd`, `godot/tests/bot_test.gd`, `godot/tests/models_test.gd`
**Do NOT touch:** `inventory.gd`, `skills.gd`, `fx.gd`

Steps:
1. New monster kinds: bat (fast, erratic, flying height), slime (slow, splits on death into small slime), shaman (ranged projectile), and a Wraith boss every 3rd night (big HP, telegraphed AoE, summons shades).
2. Elite modifiers on spawned monsters (armored, swift, regenerating) with visual tint and stat multipliers, deterministic from seed.
3. Spawn director: tiers by day/night, distance from spawn, and player level; caps per tier.
4. Loot drops per kind routed into the existing inventory, boss drops a guaranteed rare.
5. Bot: handles ranged shaman, boss phases, slime split.
6. Tests: kind stats, elite determinism, spawn caps, boss phase transitions, slime split cap, bot reaction.
7. Full harness, commit.

---

## Task 43: Story line, journal, chapters

**Files:** Modify `godot/scripts/progression.gd`, `godot/scripts/game.gd`, `godot/scripts/ui.gd`, `godot/scripts/bot.gd`, `godot/tests/progression_test.gd`, `godot/tests/game_test.gd`, `godot/tests/ui_test.gd`
**Create:** `godot/scripts/story.gd`, `godot/tests/story_test.gd`
**Do NOT touch:** `enemies.gd`, `fx.gd`, `models.gd`, `player.gd`, `inventory.gd`

Steps:
1. `story.gd`: 5 chapters with intro text, goals tied to existing/new quests (survive night 1, craft first weapon, kill a brute, build a shelter, defeat the boss), and an ending text + credits. All text Indonesian, short.
2. Chapter progression persisted in save (optional `story_chapter` field, old saves start at chapter 1 inference).
3. UI: journal panel (chapter list, current goal, ending screen) + toast on chapter completion.
4. Bot follows the story goals naturally through the quest system.
5. Tests: chapter gating, save round-trip, journal content, ending trigger.
6. Full harness, commit.

---

## Task 44: Animations and effects for the new content

**Files:** Modify `godot/scripts/fx.gd`, `godot/scripts/models.gd`, `godot/scripts/player.gd`, `godot/scripts/enemies.gd`, `godot/scripts/game.gd`, `godot/tests/fx_test.gd`, `godot/tests/models_test.gd`
**Do NOT touch:** `ui.gd`, `bot.gd`, `inventory.gd`, `skills.gd`

Steps:
1. Skill VFX: dash trail, heavy-strike shockwave, heal glow, block spark, bow tracer.
2. Monster VFX: bat flutter, slime bounce squash, shaman cast circle, boss aura + AoE telegraph ring, death effects per kind.
3. Avatar animations: attack swing per style, skill poses, hurt flinch, potion drink.
4. Cap and pool everything (mobile budget); extend the performance budget test from Task 38.
5. Full harness, commit.

---

## Task 45: Vault integration and final docs

**Files:** Modify `.gitignore`, `godot/docs/EXPORT.md`, `README.md`
**Create:** `.vault/` (local, ignored) with `MANIFEST.tsv`, `tools/fill_vault.py` (exists), `docs/vault.md`

Steps:
1. Verify the vault manifest and size; document the vault (what it holds, how to refill, how to wire a vault asset into the repo).
2. Record the final asset/size numbers: repo assets, vault size, APK size, and the 60/90/120 fps quality targets with what each preset changes.
3. Update README and EXPORT.md.
4. Commit docs; final harness is the controller's gate.

---

## Final gate (controller)

Final harness, push, CI green, APK artifact verified, merge to `main`, then the owner-facing recommendations.

---

## Task 46: Weather and living world

**Owner directive:** "tambahan game supaya realistis" - approved 2026-12-17. Not X: ragdoll/cloth/ray tracing - mobile budget forbids.

**Files:** Modify `godot/scripts/world.gd`, `godot/scripts/game.gd`, `godot/scripts/main.gd`, `godot/scripts/graphics.gd`, `godot/tests/world_test.gd`, `godot/tests/game_test.gd`, `godot/tests/graphics_test.gd`
**Create:** `godot/scripts/weather.gd`, `godot/tests/weather_test.gd`
**Do NOT touch:** `bot.gd`, `ui.gd`, `inventory.gd`, `skills.gd`, `models.gd`

Steps:
1. Weather state machine (bersih / berawan / hujan / badai) deterministic from day + world seed, smooth transitions: rain CPUParticles3D following the player (capped), wet darkening on terrain/props via material parameter, fog density lerp, wind gusts (sin sway amplitude on tree/grass transforms or shader time uniform).
2. Lightning: sky flash + directional light pulse, thunder after a delay (audio hook only - sound wired in Task 47).
3. Ecology: grazing critters (deer/rabbit) that flee from player and enemies, birds, wolf packs that hunt at night, fireflies at night via MultiMesh. All capped and pooled; animal AI is a tiny state machine (graze -> alert -> flee/hunt).
4. Water realism: fresnel tint, shoreline foam strip, rain ripple decal on the water plane.
5. Determinism: same seed + day => same weather sequence; animals use a render/eco RNG seeded from world seed, never the gameplay RNG.
6. Tests: weather transition determinism, particle caps, animal state machine transitions, flee/hunt triggers, no gameplay-RNG consumption, frame budget static checks.
7. `godot --headless --import`, full harness, commit.

---

## Task 47: Survival realism and audio

**Files:** Modify `godot/scripts/game.gd`, `godot/scripts/bot.gd`, `godot/scripts/ui.gd`, `godot/scripts/inventory.gd`, `godot/scripts/sound.gd`, `godot/scripts/main.gd`, `godot/tests/game_test.gd`, `godot/tests/bot_test.gd`, `godot/tests/ui_test.gd`, `godot/tests/inventory_test.gd`, `godot/tests/sound_test.gd`
**Create:** `godot/scripts/survival.gd`, `godot/tests/survival_test.gd`
**Do NOT touch:** `enemies.gd`, `fx.gd`, `models.gd`, `world.gd`, `weather.gd`

Steps:
1. `survival.gd` needs: thirst (new), temperature (cold at night/rain, warm near campfire/shelter), wetness (rain), on top of the existing hunger. Effects: slow stamina regen, then HP drain at the extremes; HUD icons with warning pulses.
2. Consumables: water sources (river drink / water skin item), warm tea, berries; campfire warms a radius; shelter reduces wetness. Save fields optional (old saves stay valid, defaults derived).
3. Bot: drinks, eats, warms up, shelters in storms - extends its priority picker without breaking existing behavior.
4. Audio: wire the CC0 sound library (downloaded in parallel) through pooled AudioStreamPlayers: footsteps per surface, wind/rain/birds ambience loops, fire crackle, combat hits, crafting, UI, quest toast, monster growls per kind, thunder. Bus layout master/SFX/ambience/music honoring the Task 36 volume settings.
5. Tests: need decay/clamp math, temperature sources, bot consumption order, every wired sound has an existing stream + pool cap, UI icon states.
6. Full harness, commit.

---

## Task 48: Larger map

**Owner directive:** "Luasin map.." - approved 2026-12-17. Runs after Task 37 (file conflict: world.gd).

**Files:** Modify `godot/scripts/world.gd`, `godot/scripts/game.gd`, `godot/scripts/main.gd`, `godot/scripts/graphics.gd`, `godot/scripts/minimap.gd`, `godot/tests/world_test.gd`, `godot/tests/game_test.gd`, `godot/tests/minimap_test.gd`
**Create:** `godot/tests/map_expansion_test.gd`
**Do NOT touch:** `bot.gd` logic beyond spawn distances, `enemies.gd`, `fx.gd`

Steps:
1. Grow the playable area substantially (target: at least 4x the current area, exact factor set from the current constant in world.gd) with the same world edge contract (invisible wall / clamp) and the same spawn-point guarantee.
2. Keep mobile perf: chunk the terrain into tiles with distance LOD (far chunks decimated or flat-shaded), or keep one mesh if the vertex budget allows - measure and pick. Prop density must scale with area while the simultaneous visible prop count stays capped (streaming by distance around the player).
3. Biome variation across the map: edges keep the dense forest, add clearings/meadow, rocky highlands, a pond area - deterministic from seed, existing resource distribution rules preserved.
4. Update spawn director distances, minimap scale/radius, camera far plane and fog range so the bigger world reads correctly.
5. Save compatibility: absolute positions stay floats - old saves must load unchanged.
6. Tests: determinism per seed, resource counts scale, chunk streaming keeps node count capped, old save loads, minimap projection at the new scale.
7. `godot --headless --import`, full harness, commit.

---

## Task 49: In-game update checker

**Owner question:** "apa game ini auto update setelah di push git?" - answer: no, an installed APK never updates itself from a git push. This task makes the game TELL the player when a newer build exists.

**Files:** Create `godot/scripts/update_check.gd`, `godot/tests/update_check_test.gd`; modify `godot/scripts/main.gd`, `godot/scripts/menu.gd`, `godot/tests/main_test.gd`, `godot/tests/menu_test.gd`, `godot/project.godot` (version string), `.github/workflows/android.yml` (publish version.json with the artifact)
**Do NOT touch:** gameplay logic files

Steps:
1. `update_check.gd`: fetch a small `version.json` (repo raw URL or GitHub releases API) over HTTPRequest with a short timeout, compare semver against `Application/config/version`; never block the game, fail silently offline.
2. Menu banner when newer: "Versi baru tersedia" + button opening the download URL via `OS.shell_open` (Android intent). Explain in-app that install needs the user's confirmation (no silent update on Android).
3. CI writes `version.json` (version + APK artifact URL/run id) and uploads it as an artifact/release so the checker has something real to read.
4. Tests: version comparison (older/equal/newer/garbage), offline timeout path, banner state machine - HTTP mocked.
5. Full harness, commit.

---

## Task 50: TikTok live bridge

**Owner directive:** "saya mau buat game ini untuk live tiktok" - approved 2026-12-17. The bot auto-plays (perfect 24/7 live content); viewers interact through comments/gifts. Gameplay stays fully offline-capable - only the comment feed needs internet.

**Files:** Create `tools/tiktok_relay/relay.py`, `tools/tiktok_relay/README.md`, `godot/scripts/live_bridge.gd`, `godot/tests/live_bridge_test.gd`
**Do NOT touch:** `main.gd`, `menu.gd`, `ui.gd`, gameplay scripts (wiring is Task 51)

Steps:
1. `relay.py`: connect to a TikTok live room by username (`TikTokLive` python lib), normalize events (comment, gift, like, follow, share, join) into JSON lines over a local WebSocket (default ws://127.0.0.1:8765), with `--mock` mode replaying scripted events so everything is testable without a live.
2. `live_bridge.gd`: `WebSocketPeer` client (works on Android/desktop/web), auto-reconnect, bounded event queue, pure parser (JSON line -> event dict with kind/user/text/gift count), never blocks the frame, disabled by default.
3. Tests: parser for every event kind, malformed lines ignored, queue cap drops oldest, reconnect backoff math - socket mocked.
4. README: how to run during a live (PC runs relay, phone/PC runs the game), OBS capture setup.
5. Full harness, commit.

---

## Task 51: Live interactions

**Files:** Modify `godot/scripts/main.gd`, `godot/scripts/menu.gd`, `godot/scripts/ui.gd`, `godot/scripts/game.gd`, `godot/scripts/bot.gd`, `godot/tests/menu_test.gd`, `godot/tests/ui_test.gd`, `godot/tests/game_test.gd`
**Do NOT touch:** `enemies.gd`, `fx.gd`

Steps:
1. Interaction map (config in `user://live.cfg`, sane defaults): comment commands (`!heal`, `!spawn`, `!speed`, `!vote A/B`), gift effects tiered (rose = kecil ... tier besar = boss spawn / buff besar), likes = kecil recharge.
2. On-screen live widgets: viewer feed (nama + aksi), gift alert banner, top-supporter leaderboard, vote bar - all touch-free, 2 Hz refresh, capped lines.
3. Anti-abuse: per-user cooldown, command rate limit, whitelist/blacklist, effect caps - the live chat is untrusted input.
4. Menu: live toggle + relay URL field; saved in live.cfg. Web export preset for OBS browser-source overlay (transparent background option).
5. Tests: command parsing + cooldowns, gift tiers, caps, widget text, menu persistence.
6. Full harness, commit.

---

## Task 52: Complete README (owner directive)

**Owner directive:** "panduan lengkap semuanya di readme" - final docs pass, runs LAST (after 36-51).

**Files:** Modify `README.md`, `godot/docs/EXPORT.md`
Steps:
1. Rewrite README.md (Indonesian) as the single complete guide: what the game is, fitur, kontrol, cara jalan (desktop + Android), cara build/export (APK via CI, iOS via CI, web), cara menjalankan test, struktur repo, aset & lisensi (CC0 credits), vault aset, setup TikTok live di HP (Termux relay) + OBS, update APK manual (tidak ada auto-update), troubleshooting umum, batasan yang diketahui (fps harus diukur di device, dll).
2. Cross-link godot/docs/EXPORT.md, PROFILING.md, STORY.md; keep every command copy-pasteable and verified against the final repo state. State plainly that the 5-10 GB vault is a local library, NOT what ships: Play allows ~200 MB base APK and ~4 GB total with asset delivery, so the shipped game selects assets from the vault.
3. Tech rule (owner critique): no "advanced" feature is added without a measured bottleneck - README lists what is used today and why, plus the measure-first checklist.

---

## Task 53: Robustness hardening (crash-proofing)

**Owner directive:** anticipate every bug/error/failure that could wreck the game's reputation. Defenses already in place that this task extends: atomic save writes, versioned save migration with unknown-id tolerance, asset loaders with primitive fallback, texture cache validation, runner guards that turn SCRIPT ERROR into a test failure, untrusted live-chat input caps.

**Files:** Modify `godot/scripts/save_system.gd`, `godot/scripts/game.gd`, `godot/scripts/bot.gd`, `godot/scripts/main.gd`, `godot/scripts/live_bridge.gd`, `godot/scripts/menu.gd`, `godot/tests/save_system_test.gd`, `godot/tests/game_test.gd`, `godot/tests/bot_test.gd`, `godot/tests/main_test.gd`
**Create:** `godot/scripts/guard.gd`, `godot/tests/guard_test.gd`

Steps:
1. Save corruption recovery: keep `save.json.bak` (previous good save), verify JSON+required fields before accepting, fall back to backup, then to a fresh game - never crash on load, never silently lose both.
2. `guard.gd` helpers for risky paths: safe float (NaN/inf clamp), safe int, safe JSON parse, safe file read; audit every place the game parses external data (save, settings.cfg, live.cfg, version.json, relay events) and route through them.
3. NaN/overflow guards: positions, velocities, health, timers clamped to sane ranges each tick where they could poison the game (physics blows up = the #1 mobile crash source).
4. Bot watchdog: detect a stuck bot (no progress for N seconds while alive, e.g. unreachable target) and force a re-path/re-target; detect a soft-locked world (bot dead-looping) and log a recoverable event.
5. App lifecycle: pause on background + autosave (already), resume restores correctly, handle Android back button, rotation (landscape lock is fine but handle it), interrupted save mid-frame, low-memory hint (Godot ObjectDB warnings) - degrade gracefully (drop caches).
6. Asset failures: corrupt PNG/JPG/GLTF/OGG must fall back, never abort the game; test with deliberately truncated files.
7. Tests for every guard: corrupted save variants, NaN injection, stuck-bot scenario, truncated asset, malformed settings/live config.
8. Full harness, 300-frame smoke, commit.

---

## Task 54: Fuzz and soak audit

**Files:** Create `godot/tests/fuzz_test.gd`, `tools/soak.sh`; modify `godot/tests/run_tests.gd` only if needed to register the fuzz test.
**Do NOT touch:** gameplay logic - this task finds issues, it fixes nothing; findings become Task 55.

Steps:
1. Fuzzers (seeded, deterministic): random save JSON mutations (truncate, shuffle bytes, huge strings, negative numbers, wrong types), random live events (garbage kinds, giant text, unicode, 100k gifts), random touch input sequences, random settings.cfg content. Assert: no crash, no unhandled error, state stays valid.
2. Soak: run the game headless with the bot at 4x speed for simulated 24 in-game days (a few hours wall-clock at most - run in background), assert: no SCRIPT ERROR in output, memory does not grow unboundedly (ObjectDB count stable), save/reload every day round-trips, determinism across two runs with the same seed.
3. Verify the harness turns any SCRIPT ERROR into failure (it does) - the fuzz test must fail first on any real crash found.
4. Triage every finding into a report: .superpowers/sdd/2026-12-17-content-expansion/task-54-report.md with severity + repro.
5. Commit the fuzz test + soak script (findings go to Task 55).

---

## Task 55: Fix every fuzz/soak finding

**Files:** whichever files the Task 54 findings touch.
**Do NOT touch:** files owned by other still-running tasks.

Steps:
1. Fix every finding from Task 54 (Critical/Important first, minors if cheap), each with a regression test.
2. Re-run fuzz + soak to prove clean.
3. Full harness, commit.
