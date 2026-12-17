# Aetheria 3D - Visual Upgrade Round

Owner feedback after the mobile port shipped: "tampilan, grafik, fps, smooth, quests, realisme, efek, gerakan, menu, UI masih terlalu basic - UPGRADE, jangan hemat, max 5 GB; ikon launcher; fps target 60."

Constraints inherited from the port plan (still binding): Godot 4.7.x, GDScript only, save format unchanged, every task ends with a green full harness and a commit.

Environment limits: no image/model generation tools are available, so photo/painted textures and GLB assets cannot be produced here. The 5 GB budget is an upper bound, not a target: we deepen what we own (procedural art, animation, VFX, UI) and keep drop-in loaders for real assets. Device fps (target 60) must be measured on a phone; tasks must stay within a conservative mobile budget and prove it headless where possible.

---

## Task 36: Branding, main menu, pause menu, settings, quest tracker, minimap

**Files:**
- Create: `godot/scripts/menu.gd`, `godot/tests/menu_test.gd`, `godot/scripts/minimap.gd`, `godot/tests/minimap_test.gd`
- Modify: `godot/scripts/main.gd`, `godot/scripts/ui.gd`, `godot/tests/main_test.gd`, `godot/tests/ui_test.gd`, `godot/tests/mobile_ui_test.gd`, `godot/icon.svg`, `godot/export_presets.cfg`, `godot/project.godot`
- Do NOT touch: `world.gd`, `models.gd`, `player.gd`, `enemies.gd`, `fx.gd`, `graphics.gd`

Steps:
1. Author a real game icon in `godot/icon.svg` (Aetheria emblem: crystal tree / rune), then rasterize it headless to `godot/icon_192.png` and `godot/icon_432.png` with a small Godot script (load the imported SVG texture, `get_image()`, `save_png`), and point the Android preset (`application/icon`) and project icon at it. Keep the generated PNGs committed.
2. Main menu scene overlay: title, "Mulai" (new game), "Lanjutkan" (loads `user://save.json` if present, disabled otherwise), "Pengaturan", "Keluar" (quit on desktop; hidden on mobile web). Bot stays the way it plays the game; the menu only gates start.
3. Pause menu: resume, restart, settings, quit-to-menu. Settings screen: master/SFX volume sliders wired to `Sound`, game speed buttons, camera sensitivity slider, invert-Y toggle - persisted in `user://settings.cfg` via ConfigFile.
4. Quest tracker HUD: active quest name + progress line, toast banner on quest completion and level-up.
5. Minimap: small corner Control drawn from world data (player dot + heading, resources/enemies/campfires as colored dots within a radius), refreshed at most 2 Hz, toggleable.
6. Tests (TDD): menu state machine open/close/start/continue-enabled-only-with-save, settings persistence round-trip, quest tracker text, minimap dot projection math and HUD non-overlap with the new widgets at 16:9 and 20:9.
7. `godot --headless --import` (new class_names), full harness, commit.

---

## Task 37: World and character visual overhaul

**Files:**
- Modify: `godot/scripts/world.gd`, `godot/scripts/models.gd`, `godot/scripts/player.gd`, `godot/scripts/enemies.gd`, `godot/tests/terrain_test.gd`, `godot/tests/world_test.gd`, `godot/tests/models_test.gd`, `godot/tests/avatar_test.gd`, `godot/tests/player_test.gd`, `godot/tests/enemies_test.gd`
- Create: `godot/tests/visual_overhaul_test.gd`
- Do NOT touch: `main.gd`, `ui.gd`, `fx.gd`, `graphics.gd`, `textures.gd`, save/game logic files

Steps:
1. Trees: tapered trunk (bottom radius > top), 2-3 branch stubs, multi-cluster canopy (layered spheres/cones with the leaves texture), per-instance scale/rotation variation restored. Rocks: 2-3 overlapping deformed spheres with a flat base and rock texture. Bushes: 3 leaf clusters. Campfire: stacked stones, crossed logs, flame cone.
2. Terrain dressing: MultiMesh grass tufts and flowers scattered by the seeded RNG (density by biome/height), a water plane with a semi-transparent blue material at low elevations, distant cloud billboards. Everything must stay cheap: use MultiMesh for any repeated small prop, document the instance counts.
3. Avatar: keep `Torso`/`Head` contract; add articulated arms/legs as pivots with meshes, hands, feet, hair/backpack accent; walk cycle driven by horizontal speed (limb swing + slight bob), idle breathing, gather/attack arm swing triggered by the existing action signals.
4. Enemies: distinct silhouettes per kind - shade (floating wraith with tail wisps and glowing eyes), swift (lean quadruped fox-like with ears and tail), brute (hulking golem with big fists). Legs/lunge animation on attack; hurt wobble.
5. Determinism: same seed must still reproduce the same world; do not consume RNG in render-only code paths (or use a separate render RNG seeded from the world seed).
6. Tests: part counts and joint names per model, multimesh instance counts > 0 and bounded, walk-cycle angle changes with speed, enemy silhouettes differ per kind, world determinism per seed unchanged in contract.
7. `godot --headless --import`, full harness, commit.

---

## Task 38: VFX, game feel, rendering polish, performance guard

**Files:**
- Modify: `godot/scripts/fx.gd`, `godot/scripts/graphics.gd`, `godot/scripts/main.gd`, `godot/scripts/game.gd`, `godot/scripts/enemies.gd`, `godot/tests/fx_test.gd`, `godot/tests/graphics_test.gd`, `godot/tests/main_test.gd`, `godot/tests/game_test.gd`
- Create: `godot/tests/performance_budget_test.gd`
- Do NOT touch: `ui.gd`, `menu.gd`, `world.gd`, `models.gd`, `player.gd`, `textures.gd`, `bot.gd`, save files

Steps:
1. Particles (CPUParticles3D, mobile-cheap): gather sparkle at resource, hit sparks + dust at combat, campfire smoke and embers, footstep dust puffs, leaves drifting near trees, level-up burst. Pooled, capped counts.
2. Floating combat text: pooled `Label3D`s for damage, healing, pickup names; rise+fade tween.
3. Enemy feedback: hit flash (material override), death pop (scale + fade), loot pop.
4. Rendering: sky with sun disc, moon and stars at night; dual sun/moon light driving the existing day/night palette; pin glow to one level; add vignette and subtle color grading through Environment adjustments; tune fog; anisotropy on terrain.
5. Performance guard: `performance_budget_test.gd` asserts caps - particle counts per system, Label3D pool size, multimesh instances, total node count added per effect, no per-frame allocations in the hot path (static check: no `new`/instantiate inside `_process` of the new code). Document the draw-call estimate and the on-device profiling checklist (60 fps target) in `godot/docs/EXPORT.md`.
6. Full harness, 300-frame smoke, commit.

---

## Final gate (controller)

After the three tasks are reviewed: final harness, push, CI green, APK artifact verified, merge to `main`.
