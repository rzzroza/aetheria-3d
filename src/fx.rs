//! Game-feel helpers: trauma-based camera shake, hit-stop and particle bursts.

use fyrox::{
    core::{algebra::Matrix4, algebra::Vector3, color::Color, pool::Handle},
    graph::SceneGraph,
    scene::{
        base::BaseBuilder, graph::Graph, mesh::surface::SurfaceData, mesh::MeshBuilder,
        node::Node, transform::TransformBuilder,
    },
};

use crate::world::{colored_surface, Rand};

/// Decaying screen-shake amount (Squirrel Eiserloh's trauma model).
///
/// Callers add trauma on impactful events; the camera offset is applied on
/// top of the follow position and decays in real time.
#[derive(Debug)]
pub struct Trauma {
    value: f32,
    time: f32,
    decay: f32,
    max_offset: f32,
}

impl Default for Trauma {
    fn default() -> Self {
        Self {
            value: 0.0,
            time: 0.0,
            decay: 1.4,
            max_offset: 0.35,
        }
    }
}

impl Trauma {
    /// Adds trauma (clamped to 1.0). Small events: 0.1-0.2, hits: 0.3-0.5,
    /// kills/boss hits: 0.7-1.0.
    pub fn add(&mut self, amount: f32) {
        self.value = (self.value + amount.max(0.0)).min(1.0);
    }

    pub fn update(&mut self, dt: f32) {
        if self.value > 0.0 {
            self.value = (self.value - self.decay * dt).max(0.0);
            self.time += dt;
        }
    }

    /// Camera offset for this frame. Shrinks quadratically with trauma and
    /// snaps to zero at rest.
    pub fn offset(&self) -> Vector3<f32> {
        if self.value <= 0.0 {
            return Vector3::default();
        }
        let shake = self.value * self.value * self.max_offset;
        Vector3::new(
            (self.time * 37.0).sin() * shake,
            (self.time * 47.0).sin() * shake * 0.6,
            (self.time * 31.0).sin() * shake * 0.5,
        )
    }

    #[allow(dead_code)] // used by tests
    pub fn value(&self) -> f32 {
        self.value
    }
}

/// Short freeze after impactful hits. Measured in real time so overlapping
/// hits keep the freeze going instead of ending each other early.
#[derive(Debug, Default)]
pub struct HitStop {
    remaining: f32,
}

impl HitStop {
    pub fn trigger(&mut self, seconds: f32) {
        self.remaining = self.remaining.max(seconds);
    }

    /// Advances in real seconds; returns true while the world is frozen.
    pub fn tick(&mut self, dt: f32) -> bool {
        if self.remaining > 0.0 {
            self.remaining = (self.remaining - dt).max(0.0);
        }
        self.remaining > 0.0
    }

    #[allow(dead_code)] // used by tests
    pub fn is_active(&self) -> bool {
        self.remaining > 0.0
    }
}

/// A short-lived debris chunk.
#[derive(Debug)]
pub struct Particle {
    pub node: Handle<Node>,
    pub velocity: Vector3<f32>,
    pub life: f32,
}

/// Pool of debris particles spawned on impacts and deaths.
#[derive(Debug, Default)]
pub struct Particles {
    pub items: Vec<Particle>,
}

impl Particles {
    /// Spawns a burst of small colored cubes at `pos`.
    pub fn burst(
        &mut self,
        pos: Vector3<f32>,
        color: Color,
        count: usize,
        rand: &mut Rand,
        graph: &mut Graph,
    ) {
        for _ in 0..count {
            let dir = Vector3::new(
                rand.range_f32(-1.0, 1.0),
                rand.range_f32(0.3, 1.3),
                rand.range_f32(-1.0, 1.0),
            );
            let scale = rand.range_f32(0.05, 0.14);
            let node = MeshBuilder::new(
                BaseBuilder::new()
                    .with_cast_shadows(false)
                    .with_local_transform(
                        TransformBuilder::new()
                            .with_local_position(pos + Vector3::new(0.0, 0.7, 0.0))
                            .with_local_scale(Vector3::repeat(scale))
                            .build(),
                    ),
            )
            .with_surfaces(vec![colored_surface(
                SurfaceData::make_cube(Matrix4::identity()),
                color,
            )])
            .build(graph)
            .transmute();
            self.items.push(Particle {
                node,
                velocity: dir * rand.range_f32(2.0, 5.0),
                life: 0.45,
            });
        }
    }

    pub fn update(&mut self, dt: f32, graph: &mut Graph) {
        self.items.retain_mut(|p| {
            p.life -= dt;
            if p.life <= 0.0 {
                graph.remove_node(p.node);
                return false;
            }
            p.velocity.y -= 9.0 * dt;
            let current = **graph[p.node].local_transform().position();
            let pos = current + p.velocity * dt;
            graph[p.node].local_transform_mut().set_position(pos);
            true
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trauma_clamps_and_decays_to_zero() {
        let mut t = Trauma::default();
        t.add(0.6);
        t.add(0.6);
        assert!((t.value() - 1.0).abs() < 1e-6);
        for _ in 0..100 {
            t.update(0.1);
        }
        assert_eq!(t.value(), 0.0);
        assert_eq!(t.offset(), Vector3::default());
    }

    #[test]
    fn trauma_offset_is_bounded() {
        let mut t = Trauma::default();
        t.add(1.0);
        t.update(0.05);
        let o = t.offset();
        assert!(o.magnitude() < 1.0);
    }

    #[test]
    fn overlapping_hit_stops_keep_the_longest_freeze() {
        let mut h = HitStop::default();
        h.trigger(0.08);
        assert!(h.tick(0.05), "still frozen after 50 ms");
        h.trigger(0.08); // second hit extends the freeze
        assert!(h.tick(0.05), "second hit must extend the freeze");
        assert!(!h.tick(0.1), "freeze ends after the real time passes");
        assert!(!h.is_active());
    }
}
