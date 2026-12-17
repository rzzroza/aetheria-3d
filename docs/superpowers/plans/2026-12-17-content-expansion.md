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
1. Textures loader: accept JPG sources from `godot/assets/textures/hd/` (Godot imports jpg natively) mapped per surface (grass_ground -> terrain, bark_brown_01 -> bark, rock_06 -> rock, leaves_forest_ground -> leaves, dirt -> dirt variant), returning albedo plus normal and roughness textures; keep PNG drop-in first and procedural fallback last. Remove the user:// disk cache for real files, keep it for procedural.
2. Models loader: support `.gltf` folders in `godot/assets/models/hd/` (island_tree_01, grass_medium_01, moon_rock_01) as well as `.glb` drop-ins; map tree -> island tree (scaled to the game's tree size), rock -> moon rock, and use grass for the terrain dressing multimesh. Guard against missing/corrupt files exactly like the GLB path.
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
