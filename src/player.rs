//! Player character: movement math, world clamping, camera rig and the
//! on-screen avatar built from primitive meshes.

use fyrox::core::algebra::{UnitQuaternion, Vector3};

use crate::world::WORLD_HALF;

/// Input for one frame, already mapped from keyboard/UI state.
#[derive(Default, Clone, Copy, Debug)]
pub struct MoveInput {
    pub forward: f32,
    pub right: f32,
    pub sprint: bool,
    pub jump: bool,
}

/// Camera-relative movement direction on the XZ plane.
///
/// `forward` points where the camera looks (Fyrox camera forward is +Z rotated
/// by `yaw`); `right` is `forward × up`, which is screen-right.
pub fn move_dir(yaw: f32, input: MoveInput) -> Vector3<f32> {
    let forward = Vector3::new(yaw.sin(), 0.0, yaw.cos());
    let right = Vector3::new(-yaw.cos(), 0.0, yaw.sin());
    let v = forward * input.forward + right * input.right;
    let len_sq = v.magnitude_squared();
    if len_sq > 1.0 {
        v.normalize()
    } else if len_sq > f32::EPSILON {
        v
    } else {
        Vector3::default()
    }
}

/// Keeps the player inside the generated world bounds.
pub fn clamp_to_world(mut pos: Vector3<f32>) -> Vector3<f32> {
    let limit = WORLD_HALF - 2.0;
    pos.x = pos.x.clamp(-limit, limit);
    pos.z = pos.z.clamp(-limit, limit);
    pos
}

/// Camera eye position and orientation orbiting a target point.
///
/// `yaw` rotates around Y (0 looks toward +Z), `pitch` (radians, positive
/// looks down) tilts, `dist` is the orbit radius.
pub fn camera_pose(
    target: Vector3<f32>,
    yaw: f32,
    pitch: f32,
    dist: f32,
) -> (Vector3<f32>, UnitQuaternion<f32>) {
    let rotation = UnitQuaternion::from_axis_angle(&Vector3::y_axis(), yaw)
        * UnitQuaternion::from_axis_angle(&Vector3::x_axis(), pitch);
    let forward = rotation * Vector3::new(0.0, 0.0, 1.0);
    (target - forward * dist, rotation)
}

/// Interpolates angles along the shortest arc (degrees-agnostic).
pub fn lerp_angle(a: f32, b: f32, t: f32) -> f32 {
    use std::f32::consts::{PI, TAU};
    let mut d = (b - a) % TAU;
    if d > PI {
        d -= TAU;
    }
    if d < -PI {
        d += TAU;
    }
    a + d * t
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f32::consts::TAU;

    fn close(a: Vector3<f32>, b: Vector3<f32>) -> bool {
        (a - b).magnitude() < 1e-4
    }

    #[test]
    fn forward_input_moves_along_camera_forward() {
        let v = move_dir(0.0, MoveInput { forward: 1.0, ..Default::default() });
        assert!(close(v, Vector3::new(0.0, 0.0, 1.0)), "{v}");
    }

    #[test]
    fn right_input_moves_to_screen_right() {
        // Facing +Z, screen-right is -X in a right-handed Y-up space.
        let v = move_dir(0.0, MoveInput { right: 1.0, ..Default::default() });
        assert!(close(v, Vector3::new(-1.0, 0.0, 0.0)), "{v}");
    }

    #[test]
    fn diagonal_is_normalized() {
        let v = move_dir(0.7, MoveInput { forward: 1.0, right: 1.0, ..Default::default() });
        assert!((v.magnitude() - 1.0).abs() < 1e-4);
    }

    #[test]
    fn no_input_stays_put() {
        assert_eq!(move_dir(1.3, MoveInput::default()), Vector3::default());
    }

    #[test]
    fn world_clamp_limits_xz_but_not_height() {
        let p = clamp_to_world(Vector3::new(1000.0, 5.0, -1000.0));
        assert_eq!(p.x, WORLD_HALF - 2.0);
        assert_eq!(p.z, -(WORLD_HALF - 2.0));
        assert_eq!(p.y, 5.0);
    }

    #[test]
    fn camera_looks_at_target() {
        let target = Vector3::new(3.0, 1.5, -2.0);
        let (eye, rot) = camera_pose(target, 0.8, 0.35, 5.5);
        let forward = rot * Vector3::new(0.0, 0.0, 1.0);
        let expected = (target - eye).normalize();
        assert!((forward - expected).magnitude() < 1e-4);
    }

    #[test]
    fn camera_sits_behind_player() {
        let target = Vector3::new(0.0, 1.5, 0.0);
        let (eye, _) = camera_pose(target, 0.0, 0.3, 5.5);
        assert!(eye.z < target.z, "camera should be behind (+Z forward)");
        assert!(eye.y > target.y, "camera should be above");
    }

    #[test]
    fn angle_lerp_takes_shortest_path() {
        let result = lerp_angle(3.0, -3.0, 1.0);
        // Shortest path from 3.0 to -3.0 crosses PI: ends at -3.0 + TAU.
        assert!((result - (-3.0 + TAU)).abs() < 1e-4, "{result}");
    }
}

// ---------------------------------------------------------------------------
// Avatar and per-frame simulation
// ---------------------------------------------------------------------------

use crate::world::{cube_surface, sphere_surface, terrain_height};
use fyrox::{
    core::{color::Color, pool::Handle},
    scene::{
        base::BaseBuilder, graph::Graph, mesh::MeshBuilder, node::Node,
        transform::TransformBuilder,
    },
};

pub const WALK_SPEED: f32 = 4.5;
pub const SPRINT_SPEED: f32 = 7.5;
const GRAVITY: f32 = 22.0;
const JUMP_SPEED: f32 = 8.0;

/// Handles of the animated limb nodes.
#[derive(Debug)]
struct Limbs {
    arm_l: Handle<Node>,
    arm_r: Handle<Node>,
    leg_l: Handle<Node>,
    leg_r: Handle<Node>,
}

#[derive(Debug)]
pub struct Player {
    pub node: Handle<Node>,
    pub position: Vector3<f32>,
    pub yaw: f32,
    pub vy: f32,
    pub grounded: bool,
    pub stats: Stats,
    attack_cd: f32,
    /// Remaining seconds of the attack swing animation.
    attack_anim: f32,
    walk_phase: f32,
    limbs: Limbs,
}

impl Player {
    /// Builds the avatar as a jointed hierarchy (limbs rotate around their
    /// pivots for walk/attack animation).
    pub fn spawn(graph: &mut Graph) -> Self {
        let position = Vector3::new(0.0, terrain_height(0.0, 0.0), 0.0);

        let skin = Color::opaque(240, 196, 158);
        let shirt = Color::opaque(72, 112, 205);
        let pants = Color::opaque(64, 52, 40);
        let hair = Color::opaque(74, 48, 32);

        // A limb is a mesh node placed at its joint; the geometry hangs
        // below the joint so rotating the node swings it.
        let limb = |pivot: Vector3<f32>, scale: Vector3<f32>, color: Color, graph: &mut Graph| {
            let node: Handle<Node> = MeshBuilder::new(
                BaseBuilder::new().with_local_transform(
                    TransformBuilder::new()
                        .with_local_position(pivot)
                        .build(),
                ),
            )
            .with_surfaces(vec![cube_surface(
                Vector3::new(0.0, -scale.y / 2.0, 0.0),
                scale,
                color,
            )])
            .build(graph)
            .transmute();
            node
        };
        let leg_l = limb(Vector3::new(0.15, 0.64, 0.0), Vector3::new(0.22, 0.64, 0.24), pants, graph);
        let leg_r = limb(Vector3::new(-0.15, 0.64, 0.0), Vector3::new(0.22, 0.64, 0.24), pants, graph);
        let arm_l = limb(Vector3::new(0.39, 1.34, 0.0), Vector3::new(0.16, 0.62, 0.16), skin, graph);
        let arm_r = limb(Vector3::new(-0.39, 1.34, 0.0), Vector3::new(0.16, 0.62, 0.16), skin, graph);

        let torso = MeshBuilder::new(
            BaseBuilder::new().with_local_transform(
                TransformBuilder::new()
                    .with_local_position(Vector3::new(0.0, 1.03, 0.0))
                    .build(),
            ),
        )
        .with_surfaces(vec![
            cube_surface(Vector3::zeros(), Vector3::new(0.56, 0.74, 0.34), shirt),
            // Belt
            cube_surface(
                Vector3::new(0.0, -0.36, 0.0),
                Vector3::new(0.58, 0.1, 0.36),
                Color::opaque(120, 84, 50),
            ),
        ])
        .build(graph);

        let head = MeshBuilder::new(
            BaseBuilder::new().with_local_transform(
                TransformBuilder::new()
                    .with_local_position(Vector3::new(0.0, 1.63, 0.0))
                    .build(),
            ),
        )
        .with_surfaces(vec![
            sphere_surface(Vector3::zeros(), 0.23, 1.0, skin),
            sphere_surface(Vector3::new(0.0, 0.1, -0.04), 0.235, 0.7, hair),
        ])
        .build(graph);

        // An empty mesh node is the animated root (no surfaces of its own).
        let node: Handle<Node> = MeshBuilder::new(
            BaseBuilder::new()
                .with_name("Player")
                .with_local_transform(
                    TransformBuilder::new()
                        .with_local_position(position)
                        .build(),
                )
                .with_child(leg_l)
                .with_child(leg_r)
                .with_child(arm_l)
                .with_child(arm_r)
                .with_child(torso)
                .with_child(head),
        )
        .build(graph)
        .transmute();

        Self {
            node,
            position,
            yaw: 0.0,
            vy: 0.0,
            grounded: true,
            stats: Stats::default(),
            attack_cd: 0.0,
            attack_anim: 0.0,
            walk_phase: 0.0,
            limbs: Limbs {
                arm_l,
                arm_r,
                leg_l,
                leg_r,
            },
        }
    }

    /// Fires a melee attack if the cooldown is ready.
    pub fn try_attack(&mut self) -> bool {
        if self.attack_cd > 0.0 {
            return false;
        }
        self.attack_cd = 0.5;
        self.attack_anim = 0.25;
        true
    }

    /// Advances the player one frame. Returns the horizontal speed used.
    pub fn update(
        &mut self,
        dt: f32,
        input: MoveInput,
        cam_yaw: f32,
        resources: &[crate::world::ResourceNode],
        graph: &mut Graph,
    ) -> f32 {
        self.attack_cd = (self.attack_cd - dt).max(0.0);
        self.attack_anim = (self.attack_anim - dt).max(0.0);

        let dir = move_dir(cam_yaw, input);
        let moving = dir.magnitude_squared() > 1e-6;
        let sprinting = input.sprint && moving && self.stats.stamina > 0.0;
        self.stats.update(dt, sprinting);
        let speed = if moving {
            if sprinting {
                SPRINT_SPEED
            } else {
                WALK_SPEED
            }
        } else {
            0.0
        };

        if moving {
            let target_yaw = dir.x.atan2(dir.z);
            self.yaw = lerp_angle(self.yaw, target_yaw, (dt * 12.0).min(1.0));
            self.position += dir * speed * dt;
        }

        // Gravity + ground snapping against the height field.
        self.vy -= GRAVITY * dt;
        self.position.y += self.vy * dt;
        let ground = terrain_height(self.position.x, self.position.z);
        if self.position.y <= ground {
            self.position.y = ground;
            self.vy = 0.0;
            self.grounded = true;
        } else {
            self.grounded = false;
        }
        if input.jump && self.grounded {
            self.vy = JUMP_SPEED;
            self.grounded = false;
        }
        crate::world::collide_player(&mut self.position, resources);
        self.position = clamp_to_world(self.position);

        // Walk bob + facing.
        self.walk_phase += speed * dt * 2.2;
        let bob = if moving {
            self.walk_phase.sin().abs() * 0.06
        } else {
            0.0
        };
        graph[self.node].local_transform_mut()
            .set_position(self.position + Vector3::new(0.0, bob, 0.0))
            .set_rotation(UnitQuaternion::from_axis_angle(&Vector3::y_axis(), self.yaw));

        // Limb swing: legs alternate, arms counter-swing, right arm attacks.
        let s = self.walk_phase.sin();
        let swing = if moving { 0.7 } else { 0.0 };
        let attack = if self.attack_anim > 0.0 {
            (self.attack_anim / 0.25 * std::f32::consts::PI).sin() * -1.7
        } else {
            0.0
        };
        let set_pitch = |graph: &mut Graph, h: Handle<Node>, pitch: f32| {
            graph[h].local_transform_mut().set_rotation(
                UnitQuaternion::from_axis_angle(&Vector3::x_axis(), pitch),
            );
        };
        set_pitch(graph, self.limbs.leg_l, s * swing);
        set_pitch(graph, self.limbs.leg_r, -s * swing);
        set_pitch(graph, self.limbs.arm_l, -s * swing * 0.8);
        set_pitch(graph, self.limbs.arm_r, s * swing * 0.8 + attack);

        speed
    }
}

// ---------------------------------------------------------------------------
// Survival stats
// ---------------------------------------------------------------------------

pub const MAX_HP: f32 = 100.0;
pub const MAX_HUNGER: f32 = 100.0;
pub const MAX_STAMINA: f32 = 100.0;
/// Hunger lost per second.
pub const HUNGER_DRAIN: f32 = 0.25;
/// HP lost per second while starving.
pub const STARVE_DAMAGE: f32 = 2.0;
pub const STAMINA_DRAIN: f32 = 18.0;
pub const STAMINA_REGEN: f32 = 12.0;

/// Survival vitals: health, hunger and stamina.
#[derive(Debug, Clone, Copy)]
pub struct Stats {
    pub hp: f32,
    pub max_hp: f32,
    pub hunger: f32,
    pub stamina: f32,
}

impl Default for Stats {
    fn default() -> Self {
        Self {
            hp: MAX_HP,
            max_hp: MAX_HP,
            hunger: MAX_HUNGER,
            stamina: MAX_STAMINA,
        }
    }
}

impl Stats {
    /// Applies damage, clamped so HP never goes below zero.
    pub fn damage(&mut self, amount: f32) {
        self.hp = (self.hp - amount.max(0.0)).max(0.0);
    }

    pub fn is_dead(&self) -> bool {
        self.hp <= 0.0
    }

    /// Advances needs for one frame.
    pub fn update(&mut self, dt: f32, sprinting: bool) {
        self.hunger = (self.hunger - HUNGER_DRAIN * dt).max(0.0);
        if self.hunger <= 0.0 {
            self.hp = (self.hp - STARVE_DAMAGE * dt).max(0.0);
        }
        if sprinting {
            self.stamina = (self.stamina - STAMINA_DRAIN * dt).max(0.0);
        } else {
            self.stamina = (self.stamina + STAMINA_REGEN * dt).min(MAX_STAMINA);
        }
    }
}

#[cfg(test)]
mod stats_tests {
    use super::*;

    #[test]
    fn damage_never_makes_hp_negative() {
        let mut s = Stats::default();
        s.damage(1000.0);
        assert_eq!(s.hp, 0.0);
        assert!(s.is_dead());
        s.damage(-5.0); // negative damage is ignored
        assert_eq!(s.hp, 0.0);
    }

    #[test]
    fn hunger_reaches_zero_and_stays() {
        let mut s = Stats::default();
        for _ in 0..10_000 {
            s.update(1.0, false);
        }
        assert_eq!(s.hunger, 0.0);
    }

    #[test]
    fn hp_drains_only_while_starving() {
        let mut fed = Stats::default();
        fed.update(1.0, false);
        assert_eq!(fed.hp, MAX_HP, "no hp loss while fed");

        let mut starving = Stats {
            hunger: 0.0,
            ..Default::default()
        };
        starving.update(1.0, false);
        assert!(starving.hp < MAX_HP, "hp must drain while starving");
    }

    #[test]
    fn stamina_drains_when_sprinting_and_regens_otherwise() {
        let mut s = Stats::default();
        s.update(1.0, true);
        assert!(s.stamina < MAX_STAMINA);
        let drained = s.stamina;
        s.update(1.0, false);
        assert!(s.stamina > drained);
        // Never exceeds the cap.
        for _ in 0..1000 {
            s.update(1.0, false);
        }
        assert_eq!(s.stamina, MAX_STAMINA);
    }
}
