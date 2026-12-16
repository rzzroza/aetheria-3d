//! Aetheria 3D - a survival-crafting game on top of the Fyrox engine.
//!
//! The game runs as a single Fyrox plugin: `Game` builds one procedural scene
//! at startup and advances every subsystem from `Plugin::update`.

mod enemies;
mod fx;
mod inventory;
mod player;
mod progression;
mod save;
mod sound;
mod ui;
mod world;

use fyrox::{
    gui::button::ButtonMessage,
    gui::message::UiMessage,
    core::{
        algebra::{UnitQuaternion, Vector2, Vector3},
        color::Color,
        pool::Handle,
        reflect::prelude::*,
        visitor::prelude::*,
    },
    engine::executor::Executor,
    gui::UserInterface,
    event_loop::EventLoop,
    keyboard::KeyCode,
    plugin::{error::GameResult, Plugin, PluginContext},
    scene::{
        base::BaseBuilder,
        camera::CameraBuilder,
        light::{directional::DirectionalLightBuilder, BaseLightBuilder},
        node::Node,
        transform::TransformBuilder,
        Scene,
    },
};
use inventory::{Inventory, ItemId};
use player::{camera_pose, MoveInput, Player};
use world::{Rand, ResourceKind, ResourceNode};

/// Clamps frame time so a lag spike cannot tunnel physics or drain needs.
fn clamp_dt(dt: f32) -> f32 {
    dt.clamp(0.0, 0.1)
}

/// Right mouse button id in Fyrox's `InputState` button map.
const RIGHT_MOUSE_BUTTON: u32 = 1;
/// Seconds the game runs before exiting in smoke-test mode
/// (`AETHERIA_SMOKE=1`, used for headless verification).
const SMOKE_EXIT_AFTER: f32 = 6.0;

#[derive(Debug, Visit, Reflect)]
#[reflect(non_cloneable)]
struct Game {
    #[visit(skip)]
    #[reflect(hidden)]
    scene: Option<Handle<Scene>>,
    #[visit(skip)]
    #[reflect(hidden)]
    player: Option<Player>,
    #[visit(skip)]
    #[reflect(hidden)]
    camera: Option<Handle<Node>>,
    #[visit(skip)]
    #[reflect(hidden)]
    hud: Option<ui::Hud>,
    #[visit(skip)]
    #[reflect(hidden)]
    craft_panel: Option<ui::CraftPanel>,
    #[visit(skip)]
    #[reflect(hidden)]
    hotbar: Option<ui::Hotbar>,
    #[visit(skip)]
    #[reflect(hidden)]
    buildings: Vec<world::Building>,
    #[visit(skip)]
    #[reflect(hidden)]
    marker: Option<Handle<Node>>,
    selected_slot: usize,
    near_workbench: bool,
    near_campfire: bool,
    #[visit(skip)]
    #[reflect(hidden)]
    enemies: enemies::EnemyManager,
    #[visit(skip)]
    #[reflect(hidden)]
    sun: Option<Handle<Node>>,
    #[visit(skip)]
    #[reflect(hidden)]
    held_light: Option<Handle<Node>>,
    #[visit(skip)]
    #[reflect(hidden)]
    time: world::TimeOfDay,
    dead: bool,
    smoke: bool,
    save_timer: f32,
    #[visit(skip)]
    #[reflect(hidden)]
    level: progression::Level,
    #[visit(skip)]
    #[reflect(hidden)]
    quests: progression::QuestLog,
    #[visit(skip)]
    #[reflect(hidden)]
    particles: fx::Particles,
    #[visit(skip)]
    #[reflect(hidden)]
    trauma: fx::Trauma,
    #[visit(skip)]
    #[reflect(hidden)]
    hit_stop: fx::HitStop,
    #[visit(skip)]
    #[reflect(hidden)]
    sounds: Option<sound::SoundBank>,
    #[visit(skip)]
    #[reflect(hidden)]
    sfx_queue: Vec<sound::Sfx>,
    hurt_cd: f32,
    vignette: f32,
    banner: f32,
    bonus_damage: f32,
    was_night: bool,
    #[visit(skip)]
    #[reflect(hidden)]
    resources: Vec<ResourceNode>,
    #[visit(skip)]
    #[reflect(hidden)]
    inventory: Inventory,
    #[visit(skip)]
    #[reflect(hidden)]
    rng: Rand,
    gather_target: Option<usize>,
    gather_progress: f32,
    cam_yaw: f32,
    cam_pitch: f32,
    cam_dist: f32,
    elapsed: f32,
    autotest: bool,
    autotest_time: f32,
    #[visit(skip)]
    #[reflect(hidden)]
    autotest_start: Option<Vector3<f32>>,
}

impl Default for Game {
    fn default() -> Self {
        Self {
            scene: None,
            player: None,
            camera: None,
            hud: None,
            craft_panel: None,
            hotbar: None,
            buildings: Vec::new(),
            marker: None,
            selected_slot: 0,
            near_workbench: false,
            enemies: enemies::EnemyManager::new(),
            sun: None,
            held_light: None,
            time: world::TimeOfDay::default(),
            dead: false,
            smoke: std::env::var("AETHERIA_SMOKE").is_ok(),
            save_timer: 0.0,
            level: progression::Level::new(),
            quests: progression::QuestLog::new(),
            particles: fx::Particles::default(),
            trauma: fx::Trauma::default(),
            hit_stop: fx::HitStop::default(),
            sounds: None,
            sfx_queue: Vec::new(),
            hurt_cd: 0.0,
            vignette: 0.0,
            banner: 0.0,
            bonus_damage: 0.0,
            was_night: false,
            near_campfire: false,
            resources: Vec::new(),
            inventory: Inventory::default(),
            rng: Rand::default(),
            gather_target: None,
            gather_progress: 0.0,
            cam_yaw: 0.0,
            cam_pitch: 0.35,
            cam_dist: 6.0,
            elapsed: 0.0,
            autotest: std::env::var("AETHERIA_AUTOTEST").is_ok(),
            autotest_time: 0.0,
            autotest_start: None,
        }
    }
}

impl Plugin for Game {
    fn init(
        &mut self,
        #[allow(unused_variables)] scene_path: Option<&str>,
        context: PluginContext,
    ) -> GameResult {
        let saved = if self.autotest {
            None
        } else {
            save::load(&save::default_save_path())
        };

        let mut scene = Scene::new();

        let camera = CameraBuilder::new(
            BaseBuilder::new().with_local_transform(
                TransformBuilder::new()
                    .with_local_position(Vector3::new(0.0, 4.0, -7.0))
                    .build(),
            ),
        )
        .build(&mut scene.graph);

        let sun = DirectionalLightBuilder::new(BaseLightBuilder::new(
            BaseBuilder::new().with_local_transform(
                TransformBuilder::new()
                    .with_local_position(Vector3::new(0.0, 10.0, 0.0))
                    .with_local_rotation(UnitQuaternion::from_axis_angle(
                        &Vector3::x_axis(),
                        -45.0f32.to_radians(),
                    ))
                    .build(),
            ),
        ))
        .build(&mut scene.graph);
        self.sun = Some(sun.transmute());

        self.held_light = Some({
            use fyrox::scene::light::{point::PointLightBuilder, BaseLightBuilder};
            PointLightBuilder::new(BaseLightBuilder::new(
                BaseBuilder::new().with_local_transform(
                    TransformBuilder::new()
                        .with_local_position(Vector3::new(0.0, -50.0, 0.0))
                        .build(),
                ),
            ))
            .with_radius(7.0)
            .build(&mut scene.graph)
            .transmute()
        });

        world::build_terrain(&mut scene.graph);
        let resources = world::spawn_resources(&mut scene.graph);
        let mut player = Player::spawn(&mut scene.graph);

        // Restore a previous session, if any.
        let mut inventory = Inventory::default();
        let mut time = world::TimeOfDay::default();
        let mut buildings = Vec::new();
        let mut level = progression::Level::new();
        let mut quests = progression::QuestLog::new();
        if let Some(data) = &saved {
            player.position = Vector3::new(data.player_pos[0], data.player_pos[1], data.player_pos[2]);
            player.stats.hp = data.hp;
            player.stats.hunger = data.hunger;
            for (id, n) in &data.inventory {
                if let Some(item) = ItemId::from_id_str(id) {
                    inventory.restore(item, *n);
                }
            }
            time.time = data.time;
            time.day = data.day;
            level.level = data.level.max(1);
            level.xp = data.xp;
            quests.index = data.quest_index.min(quests.quests.len());
            for b in &data.buildings {
                if let Some(kind) = ItemId::from_id_str(&b.kind) {
                    let pos = Vector3::new(b.pos[0], b.pos[1], b.pos[2]);
                    if let Some(node) = world::spawn_building(kind, pos, b.yaw, &mut scene.graph) {
                        buildings.push(world::Building { kind, node, position: pos, yaw: b.yaw });
                    }
                }
            }
        }

        // Graphics context is not initialized yet at plugin init, so the UI
        // starts with a placeholder size and is resized every frame in update().
        let mut ui = UserInterface::new(Vector2::new(1280.0, 720.0));
        let ui_root = ui.root();
        let (hud, craft_panel, hotbar) = {
            let mut ctx = ui.build_ctx();
            let hud = ui::Hud::build(&mut ctx);
            ctx.link(hud.root(), ui_root);
            let mut craft_panel = ui::CraftPanel::build(&mut ctx);
            ctx.link(craft_panel.root(), ui_root);
            craft_panel.set_open(&mut ctx, false);
            let hotbar = ui::Hotbar::build(&mut ctx);
            ctx.link(hotbar.root(), ui_root);
            (hud, craft_panel, hotbar)
        };
        context.user_interfaces.add(ui);

        self.camera = Some(camera.transmute());
        self.resources = resources;
        self.inventory = inventory;
        self.time = time;
        self.buildings = buildings;
        self.level = level;
        self.quests = quests;
        self.rng = Rand::from_clock();
        self.player = Some(player);
        self.hud = Some(hud);
        self.craft_panel = Some(craft_panel);
        self.hotbar = Some(hotbar);
        self.marker = Some(
            world::spawn_marker(&mut scene.graph),
        );
        self.sounds = Some(sound::SoundBank::build(&mut scene.graph));
        self.scene = Some(context.scenes.add(scene));
        Ok(())
    }

    fn update(&mut self, context: &mut PluginContext) -> GameResult {
        let real_dt = clamp_dt(context.dt);
        let input = context.input_state;
        // Hit-stop freezes the world briefly; shake and UI keep real time.
        let frozen = self.hit_stop.tick(real_dt);
        let dt = if frozen { 0.0 } else { real_dt };
        self.time.advance(dt);

        // Third-person camera orbit with right-mouse drag.
        let mouse_speed = input.mouse.speed;
        if input.is_mouse_button_down(RIGHT_MOUSE_BUTTON) {
            self.cam_yaw -= mouse_speed.x * 0.0025;
            self.cam_pitch =
                (self.cam_pitch + mouse_speed.y * 0.0025).clamp(-0.25, 1.2);
        }

        // Map keyboard to move input.
        let mut mv = MoveInput::default();
        if input.is_key_down(KeyCode::KeyW) || input.is_key_down(KeyCode::ArrowUp) {
            mv.forward += 1.0;
        }
        if input.is_key_down(KeyCode::KeyS) || input.is_key_down(KeyCode::ArrowDown) {
            mv.forward -= 1.0;
        }
        if input.is_key_down(KeyCode::KeyD) || input.is_key_down(KeyCode::ArrowRight) {
            mv.right += 1.0;
        }
        if input.is_key_down(KeyCode::KeyA) || input.is_key_down(KeyCode::ArrowLeft) {
            mv.right -= 1.0;
        }
        mv.sprint = input.is_key_down(KeyCode::ShiftLeft);
        mv.jump = input.is_key_pressed(KeyCode::Space);
        if self.dead {
            mv = MoveInput::default();
        }

        // Autotest: walk forward for two seconds, then verify displacement.
        let autotest_time = self.autotest_time + dt;
        let mut autotest_start = self.autotest_start;
        let autotest_done = self.autotest && autotest_time >= 2.2;
        if self.autotest {
            if autotest_time < 2.0 {
                mv.forward = 1.0;
                mv.sprint = autotest_time > 1.0;
            } else {
                mv = MoveInput::default();
            }
        }

        // Quick-eat Q: berry, then stew, then potion.
        if input.is_key_pressed(KeyCode::KeyQ) {
            let stats = &mut self.player.as_mut().expect("player must exist").stats;
            if self.inventory.remove(ItemId::Berry, 1) {
                stats.hunger = (stats.hunger + 18.0).min(player::MAX_HUNGER);
                stats.hp = (stats.hp + 3.0).min(stats.max_hp);
            } else if self.inventory.remove(ItemId::Stew, 1) {
                stats.hunger = (stats.hunger + 35.0).min(player::MAX_HUNGER);
                stats.hp = (stats.hp + 40.0).min(stats.max_hp);
            } else if self.inventory.remove(ItemId::Potion, 1) {
                stats.hp = (stats.hp + 50.0).min(stats.max_hp);
            }
        }

        let cam_yaw = self.cam_yaw;
        let cam_pitch = self.cam_pitch;
        let cam_dist = self.cam_dist;
        let scene = context
            .scenes
            .try_get_mut(self.scene.expect("scene must exist"))
            .expect("valid scene handle");
        let player = self.player.as_mut().expect("player must exist");

        if self.autotest && autotest_start.is_none() {
            autotest_start = Some(player.position);
        }
        player.update(dt, mv, cam_yaw, &self.resources, &mut scene.graph);

        // Camera follow with terrain collision.
        let target = player.position + Vector3::new(0.0, 1.5, 0.0);
        let (mut eye, rotation) = camera_pose(target, cam_yaw, cam_pitch, cam_dist);
        eye += self.trauma.offset();
        eye.y = eye.y.max(world::terrain_height(eye.x, eye.z) + 0.4);
        scene
            .graph[self.camera.expect("camera must exist")]
            .local_transform_mut()
            .set_position(eye)
            .set_rotation(rotation);

        self.autotest_time = autotest_time;
        self.autotest_start = autotest_start;

        // --- Resources respawn + gathering ---
        world::update_resources(&mut self.resources, dt, &mut scene.graph);

        let ui_open = self
            .craft_panel
            .as_ref()
            .map(|panel| panel.is_open())
            .unwrap_or(false);

        let player_pos = self.player.as_ref().expect("player must exist").position;
        let nearest = self
            .resources
            .iter()
            .enumerate()
            .filter(|(_, r)| !r.depleted)
            .map(|(i, r)| {
                let d = (r.position.x - player_pos.x).hypot(r.position.z - player_pos.z);
                (i, d)
            })
            .filter(|(_, d)| *d < 2.6)
            .min_by(|a, b| a.1.total_cmp(&b.1));

        let mut prompt = String::new();
        let mut gather_view = None;
        if let Some((i, _)) = nearest {
            let kind = self.resources[i].kind;
            if self.gather_target != Some(i) {
                self.gather_target = Some(i);
                self.gather_progress = 0.0;
            }
            prompt = kind.prompt().to_string();
            if !ui_open && input.is_key_down(KeyCode::KeyE) {
                let mut speed = kind.gather_speed();
                match kind {
                    ResourceKind::Tree if self.inventory.count(ItemId::Axe) > 0 => speed = 1.2,
                    ResourceKind::Rock if self.inventory.count(ItemId::Pickaxe) > 0 => speed = 1.2,
                    _ => {}
                }
                self.gather_progress += dt * speed;
                if self.gather_progress >= 1.0 {
                    self.gather_progress = 0.0;
                    let loot = kind.loot(&mut self.rng);
                    for (item, n) in loot {
                        self.inventory.add(item, n);
                        if let Some(reward) = self
                            .quests
                            .on_event(progression::QuestEvent::Gathered(item, n))
                        {
                            self.grant_reward(reward);
                        }
                    }
                    self.resources[i].depleted = true;
                    self.resources[i].respawn = kind.respawn_secs();
                    scene.graph[self.resources[i].node].set_visibility(false);
                    self.sfx_queue.push(sound::Sfx::Chop);
                    self.sfx_queue.push(sound::Sfx::Pickup);
                } else {
                    gather_view = Some(self.gather_progress);
                }
            } else {
                self.gather_progress = 0.0;
            }
        } else {
            self.gather_target = None;
            self.gather_progress = 0.0;
        }

        // --- Buildings: proximity, campfire heal, bedroll rest ---
        let player_pos = self.player.as_ref().expect("player must exist").position;
        let dist_xz = |a: Vector3<f32>, b: Vector3<f32>| (a.x - b.x).hypot(a.z - b.z);
        self.near_workbench = self
            .buildings
            .iter()
            .any(|b| b.kind == ItemId::Workbench && dist_xz(b.position, player_pos) < 5.0);
        self.near_campfire = self
            .buildings
            .iter()
            .any(|b| b.kind == ItemId::Campfire && dist_xz(b.position, player_pos) < 4.5);
        if self.near_campfire {
            let stats = &mut self.player.as_mut().expect("player must exist").stats;
            stats.hp = (stats.hp + 3.0 * dt).min(stats.max_hp);
        }
        let near_bed = self
            .buildings
            .iter()
            .any(|b| b.kind == ItemId::Bedroll && dist_xz(b.position, player_pos) < 2.5);
        if near_bed && !ui_open && input.is_key_pressed(KeyCode::KeyE) {
            let stats = &mut self.player.as_mut().expect("player must exist").stats;
            stats.hp = (stats.hp + 40.0).min(stats.max_hp);
            stats.hunger = (stats.hunger - 10.0).max(0.0);
            self.time.sleep_until_morning();
        }

        // --- Hotbar selection ---
        let items = inventory::hotbar_items(&self.inventory);
        let digit_keys = [
            KeyCode::Digit1,
            KeyCode::Digit2,
            KeyCode::Digit3,
            KeyCode::Digit4,
            KeyCode::Digit5,
            KeyCode::Digit6,
            KeyCode::Digit7,
            KeyCode::Digit8,
            KeyCode::Digit9,
            KeyCode::Digit0,
        ];
        for (i, key) in digit_keys.iter().enumerate() {
            if input.is_key_pressed(*key) {
                self.selected_slot = i;
            }
        }
        self.selected_slot = if items.is_empty() {
            0
        } else {
            self.selected_slot.min(items.len() - 1)
        };

        // --- Placement ---
        let player_yaw = self.player.as_ref().expect("player must exist").yaw;
        let selected_item = items.get(self.selected_slot).copied();
        let marker_pos = match selected_item {
            Some(item) if item.is_placeable() => {
                let pos = world::placement_position(player_pos, player_yaw);
                if input.mouse.pressed_buttons.contains(&0) && self.inventory.count(item) > 0 {
                    let yaw = world::snap_rotation(player_yaw);
                    if let Some(node) = world::spawn_building(item, pos, yaw, &mut scene.graph) {
                        self.buildings.push(world::Building {
                            kind: item,
                            node,
                            position: pos,
                            yaw,
                        });
                        self.inventory.remove(item, 1);
                    }
                }
                Some(pos)
            }
            _ => None,
        };
        if let Some(marker) = self.marker {
            match marker_pos {
                Some(pos) => {
                    scene.graph[marker].set_visibility(true);
                    scene.graph[marker]
                        .local_transform_mut()
                        .set_position(pos + Vector3::new(0.0, 0.06, 0.0));
                }
                None => {
                    scene.graph[marker].set_visibility(false);
                }
            }
        }

        // Play queued one-shot sounds.
        for sfx in std::mem::take(&mut self.sfx_queue) {
            if let Some(bank) = &self.sounds {
                bank.play(sfx, &mut scene.graph);
            }
        }

        // --- Enemies (night shades) ---
        let night = self.time.is_night();
        if self.was_night && !night {
            if let Some(reward) = self
                .quests
                .on_event(progression::QuestEvent::NightSurvived(self.time.day))
            {
                self.grant_reward(reward);
            }
        }
        self.was_night = night;
        self.particles.update(dt, &mut scene.graph);
        let player_pos = self.player.as_ref().expect("player must exist").position;
        let mut hurt = 0.0;
        {
            let stats = &mut self.player.as_mut().expect("player must exist").stats;
            let mut hurt_cd = self.hurt_cd;
            self.enemies.update(
                dt,
                player_pos,
                night,
                self.time.day,
                &mut self.rng,
                &mut |damage| {
                    if hurt_cd <= 0.0 {
                        stats.damage(damage);
                        hurt += damage;
                        hurt_cd = 0.6;
                    }
                },
                &mut scene.graph,
            );
            self.hurt_cd = hurt_cd;
        }
        if hurt > 0.0 {
            self.trauma.add(0.5);
            self.vignette = 0.25;
            self.sfx_queue.push(sound::Sfx::Hurt);
        }

        // --- Player melee attack ---
        let attack_clicked = input.mouse.pressed_buttons.contains(&0);
        let placing = selected_item.map(|it| it.is_placeable()).unwrap_or(false);
        if attack_clicked && !placing && !ui_open && !self.dead {
            let (pos, yaw) = {
                let player = self.player.as_mut().expect("player must exist");
                (player.position, player.yaw)
            };
            if self.player.as_mut().expect("player must exist").try_attack() {
                self.sfx_queue.push(sound::Sfx::Hit);
                let damage = inventory::best_weapon_damage(&self.inventory) + self.bonus_damage;
                let deaths = self
                    .enemies
                    .damage_in_cone(pos, yaw, 2.6, damage, &mut scene.graph);
                let kills = deaths.len() as u32;
                for death in &deaths {
                    self.particles.burst(
                        death.pos,
                        death.color,
                        10,
                        &mut self.rng,
                        &mut scene.graph,
                    );
                    self.add_xp(death.xp);
                    if let Some(reward) = self.quests.on_event(progression::QuestEvent::Killed) {
                        self.grant_reward(reward);
                    }
                }
                if kills > 0 {
                    self.trauma.add(0.3);
                    self.hit_stop.trigger(0.05);
                }
                for (item, n) in enemies::drops_for_kills(kills) {
                    self.inventory.add(item, n);
                }
            }
        }

        // --- Death / respawn ---
        if self.player.as_ref().expect("player must exist").stats.is_dead() {
            self.dead = true;
        }
        if self.dead {
            prompt = "Kamu tumbang! Tekan R untuk bangkit".to_string();
            if input.is_key_pressed(KeyCode::KeyR) {
                let player = self.player.as_mut().expect("player must exist");
                player.position = Vector3::new(0.0, world::terrain_height(0.0, 0.0), 0.0);
                player.stats.hp = 60.0;
                player.stats.hunger = 60.0;
                self.dead = false;
            }
        }

        // Timers and banner.
        self.vignette = (self.vignette - real_dt).max(0.0);
        if self.banner > 0.0 {
            self.banner = (self.banner - real_dt).max(0.0);
            prompt = format!("⭐ LEVEL UP! Sekarang Lv {}", self.level.level);
        }
        self.trauma.update(real_dt);

        // --- Held light (torch/lantern) ---
        if let Some(light) = self.held_light {
            let held = match selected_item {
                Some(ItemId::Torch) => Some(1.6),
                Some(ItemId::Lantern) => Some(2.2),
                _ => None,
            };
            let node = &mut scene.graph[light];
            if let Some(point) = node.cast_mut::<fyrox::scene::light::point::PointLight>() {
                point.base_light_mut().set_intensity(held.unwrap_or(0.0));
            }
            node.local_transform_mut()
                .set_position(player_pos + Vector3::new(0.0, 1.6, 0.0));
        }

        // --- Day/night lighting ---
        let elevation = self.time.sun_elevation();
        if let Some(sun) = self.sun {
            if let Some(light) = scene
                .graph[sun]
                .cast_mut::<fyrox::scene::light::directional::DirectionalLight>()
            {
                let base = light.base_light_mut();
                base.set_intensity(if elevation > 0.0 {
                    0.6 + elevation * 1.6
                } else {
                    0.18
                });
                base.set_color(if elevation > 0.0 {
                    Color::opaque(255, 245, 225)
                } else {
                    Color::opaque(120, 140, 200)
                });
            }
        }
        let (sky, ambient) = world::sky_and_ambient(elevation);
        scene.rendering_options.ambient_lighting_color = ambient;
        scene.rendering_options.clear_color = Some(sky);

        // HUD refresh (and keep the UI screen size in sync with the window).
        if let (Some(hud), Some(player)) = (&self.hud, &self.player) {
            let window_size = context
                .graphics_context
                .as_initialized_ref()
                .window
                .inner_size();
            let ui = context.user_interfaces.first_mut();
            ui.set_screen_size(Vector2::new(
                window_size.width as f32,
                window_size.height as f32,
            ));
            let screen = Vector2::new(
                context
                    .graphics_context
                    .as_initialized_ref()
                    .window
                    .inner_size()
                    .width as f32,
                context
                    .graphics_context
                    .as_initialized_ref()
                    .window
                    .inner_size()
                    .height as f32,
            );
            let mut ctx = ui.build_ctx();
            ui::update(&mut ctx, hud, &player.stats);
            ui::set_prompt(&mut ctx, hud, &prompt);
            ui::set_gather(&mut ctx, hud, gather_view);
            ui::set_clock(&mut ctx, hud, &self.time.clock_text());
            ui::set_xp(&mut ctx, hud, &self.level);
            ui::set_quest(&mut ctx, hud, &self.quests.tracker_text());
            ui::set_vignette(&mut ctx, hud, screen, self.vignette > 0.0);
            if let Some(hotbar) = &self.hotbar {
                hotbar.refresh(&mut ctx, &items, self.selected_slot, &self.inventory, screen);
            }
        }

        // Crafting panel: toggle with C, refresh while open.
        {
            let window_size = context
                .graphics_context
                .as_initialized_ref()
                .window
                .inner_size();
            let ui = context.user_interfaces.first_mut();
            ui.set_screen_size(Vector2::new(
                window_size.width as f32,
                window_size.height as f32,
            ));
            let mut ctx = ui.build_ctx();
            if input.is_key_pressed(KeyCode::KeyC) {
                if let Some(panel) = &mut self.craft_panel {
                    panel.toggle(&mut ctx);
                }
            }
            if let Some(panel) = &self.craft_panel {
                if panel.is_open() {
                    panel.refresh(&mut ctx, &self.inventory, self.near_workbench, self.near_campfire);
                }
            }
        }

        // Autosave every 30 s of play.
        if !self.autotest {
            self.save_timer += dt;
            if self.save_timer >= 30.0 {
                self.save_timer = 0.0;
                self.save_game();
            }
        }

        if autotest_done {
            let start = self.autotest_start.expect("autotest start recorded");
            let moved = (self.player.as_ref().unwrap().position - start).magnitude();
            println!("AUTOTEST moved={moved:.2}");
            assert!(moved > 2.0, "autotest: player did not move (moved={moved})");
            println!("AUTOTEST OK");
            context.loop_controller.exit();
        } else if self.smoke {
            self.elapsed += dt;
            if self.elapsed > SMOKE_EXIT_AFTER {
                self.save_game();
                context.loop_controller.exit();
            }
        }
        Ok(())
    }

    fn on_ui_message(
        &mut self,
        _context: &mut PluginContext,
        message: &UiMessage,
        _ui_handle: Handle<UserInterface>,
    ) -> GameResult {
        self.handle_ui_message(message);
        Ok(())
    }
}

impl Game {
    /// Grants XP and applies level-up bonuses.
    fn add_xp(&mut self, amount: f32) {
        let gained = self.level.add_xp(amount);
        if gained > 0 {
            self.bonus_damage += gained as f32;
            let stats = &mut self.player.as_mut().expect("player must exist").stats;
            stats.max_hp += 8.0 * gained as f32;
            stats.hp = (stats.hp + 20.0 * gained as f32).min(stats.max_hp);
            self.banner = 2.5;
            self.trauma.add(0.25);
            self.sfx_queue.push(sound::Sfx::LevelUp);
        }
    }

    /// Applies a quest reward.
    fn grant_reward(&mut self, reward: progression::Reward) {
        self.add_xp(reward.xp);
        if let Some((item, n)) = reward.item {
            self.inventory.add(item, n);
        }
        self.banner = 2.5;
    }

    /// Serializes the persistent part of the game to disk.
    fn save_game(&self) {
        let player = match &self.player {
            Some(player) => player,
            None => return,
        };
        let data = save::SaveData {
            version: save::SAVE_VERSION,
            player_pos: [player.position.x, player.position.y, player.position.z],
            hp: player.stats.hp,
            hunger: player.stats.hunger,
            inventory: self
                .inventory
                .iter()
                .map(|(id, n)| (id.id_str().to_string(), n))
                .collect(),
            day: self.time.day,
            time: self.time.time,
            level: self.level.level,
            xp: self.level.xp,
            quest_index: self.quests.index,
            buildings: self
                .buildings
                .iter()
                .map(|b| save::SavedBuilding {
                    kind: b.kind.id_str().to_string(),
                    pos: [b.position.x, b.position.y, b.position.z],
                    yaw: b.yaw,
                })
                .collect(),
        };
        if let Err(e) = save::save(&data, &save::default_save_path()) {
            println!("SAVE ERROR: {e}");
        }
    }

    /// Handles crafting-panel button clicks.
    fn handle_ui_message(&mut self, message: &UiMessage) {
        if message.data::<ButtonMessage>() != Some(&ButtonMessage::Click) {
            return;
        }
        let clicked = self
            .craft_panel
            .as_ref()
            .and_then(|panel| panel.output_for(message.destination()));
        if let Some(output) = clicked {
            if let Some(recipe) = inventory::recipe_for(output) {
                if inventory::craft(
                    recipe,
                    &mut self.inventory,
                    self.near_workbench,
                    self.near_campfire,
                ) {
                    self.sfx_queue.push(sound::Sfx::Craft);
                    if let Some(reward) = self
                        .quests
                        .on_event(progression::QuestEvent::Crafted(output))
                    {
                        self.grant_reward(reward);
                    }
                }
            }
        }
    }
}

fn main() {
    let mut window_attributes = fyrox::window::WindowAttributes::default();
    window_attributes.title = "Aetheria 3D".to_string();
    window_attributes.inner_size =
        Some(fyrox::dpi::LogicalSize::new(1280.0, 720.0).into());

    let mut executor = Executor::from_params(
        Some(EventLoop::new().unwrap()),
        fyrox::engine::GraphicsContextParams {
            window_attributes,
            ..Default::default()
        },
    );
    executor.add_plugin(Game::default());
    executor.run()
}

#[cfg(test)]
mod tests {
    use super::clamp_dt;

    #[test]
    fn dt_is_clamped_to_sane_range() {
        assert_eq!(clamp_dt(5.0), 0.1);
        assert_eq!(clamp_dt(-1.0), 0.0);
        assert_eq!(clamp_dt(0.016), 0.016);
    }
}
