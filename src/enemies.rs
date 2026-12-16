//! Night enemies ("Shade" family), melee combat helpers and enemy variety.

use fyrox::{
    core::{
        algebra::{UnitQuaternion, Vector3},
        color::Color,
        pool::Handle,
    },
    graph::SceneGraph,
    scene::{
        base::BaseBuilder, graph::Graph, mesh::Mesh, mesh::MeshBuilder, node::Node,
        transform::TransformBuilder,
    },
};

use crate::world::{sphere_surface, terrain_height, Rand, WORLD_HALF};

/// Half-angle of the melee cone, in degrees.
pub const ATTACK_HALF_ANGLE: f32 = 60.0;

/// True when `target` lies within `range` and inside the frontal cone
/// (half angle `half_angle_deg`) of a character at `origin` facing `yaw`.
pub fn cone_contains(
    origin: Vector3<f32>,
    yaw: f32,
    range: f32,
    half_angle_deg: f32,
    target: Vector3<f32>,
) -> bool {
    let rel = Vector3::new(target.x - origin.x, 0.0, target.z - origin.z);
    let dist = rel.magnitude();
    if dist < 1e-4 {
        // Overlapping the attacker counts as a hit.
        return true;
    }
    if dist > range {
        return false;
    }
    let forward = Vector3::new(yaw.sin(), 0.0, yaw.cos());
    rel.normalize().dot(&forward) >= half_angle_deg.to_radians().cos()
}

// ---------------------------------------------------------------------------
// Enemy kinds
// ---------------------------------------------------------------------------

/// Which flavour of shade spawned.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EnemyKind {
    /// Baseline blob.
    Shade,
    /// Small and fast.
    Swift,
    /// Slow and heavy.
    Brute,
}

/// Derived combat numbers for one kind at the current day.
#[derive(Debug, Clone, Copy)]
pub struct EnemyStats {
    pub hp: f32,
    pub speed: f32,
    pub damage: f32,
    pub scale: f32,
    pub body: Color,
    pub eye: Color,
    pub xp: f32,
}

impl EnemyKind {
    pub fn stats(self, day: u32) -> EnemyStats {
        let d = day as f32;
        match self {
            EnemyKind::Shade => EnemyStats {
                hp: 30.0 + d * 6.0,
                speed: 2.6 + d * 0.12,
                damage: 8.0 + d,
                scale: 1.0,
                body: Color::opaque(52, 30, 70),
                eye: Color::opaque(235, 70, 210),
                xp: 10.0 + d * 2.0,
            },
            EnemyKind::Swift => EnemyStats {
                hp: 18.0 + d * 4.0,
                speed: 4.4 + d * 0.15,
                damage: 6.0 + d * 0.8,
                scale: 0.75,
                body: Color::opaque(20, 80, 80),
                eye: Color::opaque(90, 255, 240),
                xp: 8.0 + d * 1.5,
            },
            EnemyKind::Brute => EnemyStats {
                hp: 60.0 + d * 10.0,
                speed: 1.8 + d * 0.08,
                damage: 13.0 + d * 1.2,
                scale: 1.35,
                body: Color::opaque(80, 24, 30),
                eye: Color::opaque(255, 140, 50),
                xp: 22.0 + d * 4.0,
            },
        }
    }

    /// Weighted pick: brutes and swifts appear from day 2 on.
    pub fn pick(rand: &mut Rand, day: u32) -> Self {
        let roll = rand.unit();
        if day >= 2 && roll < 0.25 {
            EnemyKind::Brute
        } else if day >= 2 && roll < 0.6 {
            EnemyKind::Swift
        } else {
            EnemyKind::Shade
        }
    }
}

/// A live shade enemy.
#[derive(Debug)]
pub struct Enemy {
    pub node: Handle<Node>,
    pub pos: Vector3<f32>,
    pub hp: f32,
    pub kind: EnemyKind,
    pub xp: f32,
    body_color: Color,
    attack_cd: f32,
    /// Remaining seconds of the white hit flash.
    flash: f32,
    bob: f32,
}

/// What a killed enemy leaves behind.
#[derive(Debug, Clone, Copy)]
pub struct EnemyDeath {
    pub pos: Vector3<f32>,
    pub xp: f32,
    pub color: Color,
}

/// Spawns, moves and resolves combat for all shades.
#[derive(Debug, Default)]
pub struct EnemyManager {
    pub enemies: Vec<Enemy>,
    spawn_timer: f32,
}

fn spawn_enemy(
    pos: Vector3<f32>,
    kind: EnemyKind,
    elite: bool,
    day: u32,
    rand: &mut Rand,
    graph: &mut Graph,
) -> Enemy {
    let st = kind.stats(day);
    let scale = st.scale * if elite { 1.35 } else { 1.0 };
    let body_color = if elite {
        Color::opaque(210, 175, 60)
    } else {
        st.body
    };
    let eye = if elite { Color::opaque(255, 240, 150) } else { st.eye };
    let hp = st.hp * if elite { 2.2 } else { 1.0 };

    let node: Handle<Node> = MeshBuilder::new(
        BaseBuilder::new()
            .with_name("Shade")
            .with_cast_shadows(false)
            .with_local_transform(
                TransformBuilder::new()
                    .with_local_position(pos)
                    .with_local_scale(Vector3::repeat(scale))
                    .build(),
            ),
    )
    .with_surfaces(vec![
        sphere_surface(Vector3::new(0.0, 0.0, 0.0), 0.55, 0.85, body_color),
        sphere_surface(Vector3::new(0.17, 0.18, 0.42), 0.09, 1.0, eye),
        sphere_surface(Vector3::new(-0.17, 0.18, 0.42), 0.09, 1.0, eye),
    ])
    .build(graph)
    .transmute();

    Enemy {
        node,
        pos,
        hp,
        kind,
        xp: st.xp * if elite { 3.0 } else { 1.0 },
        body_color,
        attack_cd: 0.0,
        flash: 0.0,
        bob: rand.range_f32(0.0, std::f32::consts::TAU),
    }
}

fn mix_color(from: Color, to: Color, t: f32) -> Color {
    let t = t.clamp(0.0, 1.0);
    let f = |a: u8, b: u8| (a as f32 + (b as f32 - a as f32) * t) as u8;
    Color::from_rgba(f(from.r, to.r), f(from.g, to.g), f(from.b, to.b), 255)
}

impl EnemyManager {
    pub fn new() -> Self {
        Self::default()
    }

    /// Spawns shades at night, moves them toward the player and applies
    /// contact damage through `on_hit_player`.
    pub fn update(
        &mut self,
        dt: f32,
        player_pos: Vector3<f32>,
        night: bool,
        day: u32,
        rand: &mut Rand,
        on_hit_player: &mut dyn FnMut(f32),
        graph: &mut Graph,
    ) {
        // Spawning.
        if night {
            self.spawn_timer -= dt;
            let cap = 4 + (day as usize) * 2;
            if self.spawn_timer <= 0.0 && self.enemies.len() < cap {
                self.spawn_timer = 4.5;
                let angle = rand.range_f32(0.0, std::f32::consts::TAU);
                let dist = rand.range_f32(18.0, 30.0);
                let limit = WORLD_HALF - 6.0;
                let x = (player_pos.x + angle.sin() * dist).clamp(-limit, limit);
                let z = (player_pos.z + angle.cos() * dist).clamp(-limit, limit);
                let pos = Vector3::new(x, terrain_height(x, z), z);
                let kind = EnemyKind::pick(rand, day);
                let elite = day >= 3 && rand.unit() < 0.15;
                let enemy = spawn_enemy(pos, kind, elite, day, rand, graph);
                self.enemies.push(enemy);
            }
        }

        // Movement, attacks and cleanup.
        let mut i = 0;
        while i < self.enemies.len() {
            let enemy = &mut self.enemies[i];
            enemy.bob += dt * 3.0;
            enemy.attack_cd = (enemy.attack_cd - dt).max(0.0);

            // Hit flash decays and tints the body material.
            if enemy.flash > 0.0 {
                enemy.flash = (enemy.flash - dt).max(0.0);
                let t = (enemy.flash / 0.15).clamp(0.0, 1.0) * 0.9;
                let color = mix_color(enemy.body_color, Color::WHITE, t);
                if let Some(mesh) = graph[enemy.node].cast::<Mesh>() {
                    if let Some(surface) = mesh.surfaces().first() {
                        surface
                            .material()
                            .data_ref()
                            .set_property("diffuseColor", color);
                    }
                }
            }

            let st = enemy.kind.stats(day);
            let dx = player_pos.x - enemy.pos.x;
            let dz = player_pos.z - enemy.pos.z;
            let dist = dx.hypot(dz);

            if !night || dist > 60.0 {
                // Shades dissolve at dawn (or when left far behind).
                let enemy = self.enemies.swap_remove(i);
                graph.remove_node(enemy.node);
                continue;
            }

            if dist > 1.4 {
                let step = st.speed * dt / dist.max(1e-4);
                enemy.pos.x += dx * step;
                enemy.pos.z += dz * step;
            } else if enemy.attack_cd <= 0.0 {
                enemy.attack_cd = 1.2;
                on_hit_player(st.damage);
            }

            let ground = terrain_height(enemy.pos.x, enemy.pos.z);
            enemy.pos.y = ground + 0.75 + enemy.bob.sin() * 0.08;
            let yaw = dx.atan2(dz);
            graph[enemy.node]
                .local_transform_mut()
                .set_position(enemy.pos)
                .set_rotation(UnitQuaternion::from_axis_angle(&Vector3::y_axis(), yaw));
            i += 1;
        }

        // Keep shades from stacking into one blob.
        let n = self.enemies.len();
        for i in 0..n {
            for j in (i + 1)..n {
                let delta = Vector3::new(
                    self.enemies[i].pos.x - self.enemies[j].pos.x,
                    0.0,
                    self.enemies[i].pos.z - self.enemies[j].pos.z,
                );
                let d = delta.magnitude();
                if d < 1.0 && d > 1e-4 {
                    let push = delta / d * (1.0 - d) * 0.5;
                    self.enemies[i].pos += push;
                    self.enemies[j].pos -= push;
                }
            }
        }
    }

    /// Damages enemies inside the frontal cone. Returns the killed ones.
    pub fn damage_in_cone(
        &mut self,
        player_pos: Vector3<f32>,
        player_yaw: f32,
        range: f32,
        damage: f32,
        graph: &mut Graph,
    ) -> Vec<EnemyDeath> {
        let mut deaths = Vec::new();
        let mut i = 0;
        while i < self.enemies.len() {
            let enemy = &mut self.enemies[i];
            if cone_contains(player_pos, player_yaw, range, ATTACK_HALF_ANGLE, enemy.pos) {
                enemy.hp -= damage;
                enemy.flash = 0.15;
                let away = enemy.pos - player_pos;
                let len = away.magnitude();
                if len > 1e-4 {
                    enemy.pos += away / len * 0.6;
                }
                if enemy.hp <= 0.0 {
                    let enemy = self.enemies.swap_remove(i);
                    graph.remove_node(enemy.node);
                    deaths.push(EnemyDeath {
                        pos: enemy.pos,
                        xp: enemy.xp,
                        color: enemy.body_color,
                    });
                    continue;
                }
            }
            i += 1;
        }
        deaths
    }

}

/// Enemies drop a shadow essence each.
pub fn drops_for_kills(kills: u32) -> Vec<(crate::inventory::ItemId, u32)> {
    if kills == 0 {
        Vec::new()
    } else {
        vec![(crate::inventory::ItemId::Essence, kills)]
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const ORIGIN: Vector3<f32> = Vector3::new(0.0, 0.0, 0.0);

    #[test]
    fn target_in_front_is_in_cone() {
        assert!(cone_contains(ORIGIN, 0.0, 2.4, 60.0, Vector3::new(0.0, 0.0, 2.0)));
    }

    #[test]
    fn target_behind_is_not_in_cone() {
        assert!(!cone_contains(ORIGIN, 0.0, 2.4, 60.0, Vector3::new(0.0, 0.0, -2.0)));
    }

    #[test]
    fn target_out_of_range_is_not_in_cone() {
        assert!(!cone_contains(ORIGIN, 0.0, 2.4, 60.0, Vector3::new(0.0, 0.0, 10.0)));
    }

    #[test]
    fn cone_edges_and_rotation() {
        assert!(cone_contains(ORIGIN, 0.0, 3.0, 60.0, Vector3::new(2.0, 0.0, 2.0)));
        assert!(!cone_contains(ORIGIN, 0.0, 3.0, 60.0, Vector3::new(2.9, 0.0, 0.5)));
        assert!(cone_contains(ORIGIN, std::f32::consts::FRAC_PI_2, 3.0, 60.0, Vector3::new(2.0, 0.0, 0.0)));
    }

    #[test]
    fn overlapping_target_counts_as_hit() {
        assert!(cone_contains(ORIGIN, 0.0, 2.4, 60.0, ORIGIN));
    }

    #[test]
    fn kills_drop_essence() {
        assert!(drops_for_kills(0).is_empty());
        assert_eq!(drops_for_kills(2), vec![(crate::inventory::ItemId::Essence, 2)]);
    }

    #[test]
    fn enemy_stats_grow_with_day() {
        let early = EnemyKind::Shade.stats(1);
        let late = EnemyKind::Shade.stats(5);
        assert!(late.hp > early.hp);
        assert!(late.damage > early.damage);
        assert!(late.xp > early.xp);
        // Brutes are tougher than swifts.
        assert!(EnemyKind::Brute.stats(1).hp > EnemyKind::Swift.stats(1).hp);
    }

    #[test]
    fn day_one_only_spawns_baseline_shades() {
        let mut rand = Rand::new(123);
        for _ in 0..50 {
            assert_eq!(EnemyKind::pick(&mut rand, 1), EnemyKind::Shade);
        }
        // From day 2 the pool widens.
        let mut rand = Rand::new(123);
        let mut saw_other = false;
        for _ in 0..50 {
            if EnemyKind::pick(&mut rand, 2) != EnemyKind::Shade {
                saw_other = true;
            }
        }
        assert!(saw_other);
    }

    #[test]
    fn flash_mix_returns_body_color_at_zero() {
        let c = mix_color(Color::opaque(10, 20, 30), Color::WHITE, 0.0);
        assert_eq!((c.r, c.g, c.b), (10, 20, 30));
        let w = mix_color(Color::opaque(10, 20, 30), Color::WHITE, 1.0);
        assert_eq!((w.r, w.g, w.b), (255, 255, 255));
    }
}
