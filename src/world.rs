//! Procedural world: terrain height field, terrain mesh and (later) props.
//!
//! Everything here is deterministic and asset-free: heights come from a
//! small value-noise function and the terrain texture is generated in code.

use fyrox::{
    core::{
        algebra::{Vector2, Vector3},
        color::Color,
        math::TriangleDefinition,
        uuid::Uuid,
    },
    core::algebra::Matrix4,
    material::{Material, MaterialResource},
    resource::texture::{Texture, TextureKind, TexturePixelKind, TextureResource},
    scene::{
        base::BaseBuilder,
        graph::Graph,
        mesh::{
            buffer::{TriangleBuffer, VertexBuffer},
            surface::{SurfaceBuilder, SurfaceData, SurfaceResource},
            vertex::StaticVertex,
            Mesh, MeshBuilder,
        },
    },
};

/// Half extent of the playable world, in meters. The terrain mesh covers
/// `[-WORLD_HALF, WORLD_HALF]` on both axes.
pub const WORLD_HALF: f32 = 80.0;

fn lerp(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}

fn hash2(x: i32, z: i32) -> f32 {
    let mut h = (x as u32)
        .wrapping_mul(374_761_393)
        .wrapping_add((z as u32).wrapping_mul(668_265_263));
    h = (h ^ (h >> 13)).wrapping_mul(1_274_126_177);
    ((h ^ (h >> 16)) & 0xffff) as f32 / 65535.0
}

fn value_noise(x: f32, z: f32) -> f32 {
    let xi = x.floor();
    let zi = z.floor();
    let xf = x - xi;
    let zf = z - zi;
    let u = xf * xf * (3.0 - 2.0 * xf);
    let v = zf * zf * (3.0 - 2.0 * zf);
    let (x0, z0) = (xi as i32, zi as i32);
    let a = hash2(x0, z0);
    let b = hash2(x0.wrapping_add(1), z0);
    let c = hash2(x0, z0.wrapping_add(1));
    let d = hash2(x0.wrapping_add(1), z0.wrapping_add(1));
    lerp(lerp(a, b, u), lerp(c, d, u), v)
}

fn raw_height(x: f32, z: f32) -> f32 {
    value_noise(x * 0.02 + 10.0, z * 0.02 + 10.0) * 5.0
        + value_noise(x * 0.06 + 40.0, z * 0.06 + 40.0) * 1.8
        + value_noise(x * 0.15, z * 0.15) * 0.5
}

/// Terrain height at a world position. Deterministic, finite for every
/// finite input, and flattened around the spawn point (origin).
pub fn terrain_height(x: f32, z: f32) -> f32 {
    if !x.is_finite() || !z.is_finite() {
        return 0.0;
    }
    let origin = raw_height(0.0, 0.0);
    let h = raw_height(x, z) - origin;
    let flat = (1.0 - (x * x + z * z).sqrt() / 16.0).clamp(0.0, 1.0);
    lerp(h, 0.0, flat)
}

/// Approximate surface normal of the height field.
pub fn terrain_normal(x: f32, z: f32) -> Vector3<f32> {
    let d = 0.5;
    let dx = terrain_height(x + d, z) - terrain_height(x - d, z);
    let dz = terrain_height(x, z + d) - terrain_height(x, z - d);
    Vector3::new(-dx, 2.0 * d, -dz).normalize()
}

fn make_terrain_texture() -> TextureResource {
    const SIZE: u32 = 64;
    let mut bytes = Vec::with_capacity((SIZE * SIZE * 4) as usize);
    for y in 0..SIZE as i32 {
        for x in 0..SIZE as i32 {
            let n = value_noise(x as f32 * 0.35, y as f32 * 0.35);
            let patch = value_noise(x as f32 * 0.08 + 7.0, y as f32 * 0.08 + 3.0);
            // Grass base with soft variation and occasional darker clumps.
            let mut r = 0.36 + n * 0.12;
            let mut g = 0.55 + n * 0.14;
            let mut b = 0.26 + n * 0.08;
            if patch > 0.62 {
                r *= 0.82;
                g *= 0.88;
                b *= 0.8;
            }
            // Sparse bright flecks (flowers / dry grass).
            if hash2(x, y) > 0.985 {
                r = 0.82;
                g = 0.78;
                b = 0.42;
            }
            bytes.push((r.clamp(0.0, 1.0) * 255.0) as u8);
            bytes.push((g.clamp(0.0, 1.0) * 255.0) as u8);
            bytes.push((b.clamp(0.0, 1.0) * 255.0) as u8);
            bytes.push(255);
        }
    }
    let texture = Texture::from_bytes(
        TextureKind::Rectangle {
            width: SIZE,
            height: SIZE,
        },
        TexturePixelKind::RGBA8,
        bytes,
    )
    .expect("terrain texture bytes must match its dimensions");
    TextureResource::new_embedded(texture)
}

/// Builds the terrain mesh node and returns its handle.
pub fn build_terrain(graph: &mut Graph) -> fyrox::core::pool::Handle<Mesh> {
    const SEGMENTS: usize = 128;
    let step = (WORLD_HALF * 2.0) / SEGMENTS as f32;
    let row = SEGMENTS + 1;

    let mut vertices = Vec::with_capacity(row * row);
    for j in 0..=SEGMENTS {
        for i in 0..=SEGMENTS {
            let x = -WORLD_HALF + i as f32 * step;
            let z = -WORLD_HALF + j as f32 * step;
            let y = terrain_height(x, z);
            vertices.push(StaticVertex::from_pos_uv_normal(
                Vector3::new(x, y, z),
                // Repeat the texture every 6 meters.
                Vector2::new(x / 6.0, z / 6.0),
                terrain_normal(x, z),
            ));
        }
    }

    let mut triangles = Vec::with_capacity(SEGMENTS * SEGMENTS * 2);
    for j in 0..SEGMENTS {
        for i in 0..SEGMENTS {
            let v00 = (j * row + i) as u32;
            let v10 = v00 + 1;
            let v01 = v00 + row as u32;
            let v11 = v01 + 1;
            // Counter-clockwise when viewed from above -> +Y facing normals.
            triangles.push(TriangleDefinition([v00, v01, v10]));
            triangles.push(TriangleDefinition([v10, v01, v11]));
        }
    }

    let vertex_buffer =
        VertexBuffer::new::<StaticVertex>(vertices.len(), vertices).expect("valid vertex data");
    let triangle_buffer = TriangleBuffer::new(triangles);
    let surface_data = SurfaceData::new(vertex_buffer, triangle_buffer);

    let mut material = Material::standard();
    material.set_property("diffuseColor", Color::WHITE);
    material.bind("diffuseTexture", make_terrain_texture());

    let surface = SurfaceBuilder::new(SurfaceResource::new_embedded(surface_data))
        .with_material(MaterialResource::new_ok(
            Uuid::new_v4(),
            fyrox::asset::untyped::ResourceKind::Embedded,
            material,
        ))
        .build();

    MeshBuilder::new(BaseBuilder::new().with_name("Terrain"))
        .with_surfaces(vec![surface])
        .build(graph)
}

/// Builds a flat-colored surface from primitive geometry.
pub fn colored_surface(data: SurfaceData, color: Color) -> fyrox::scene::mesh::surface::Surface {
    let mut material = Material::standard();
    material.set_property("diffuseColor", color);
    SurfaceBuilder::new(SurfaceResource::new_embedded(data))
        .with_material(MaterialResource::new_ok(
            Uuid::new_v4(),
            fyrox::asset::untyped::ResourceKind::Embedded,
            material,
        ))
        .build()
}

/// A colored cube surface: geometry scaled then translated.
pub fn cube_surface(
    offset: Vector3<f32>,
    scale: Vector3<f32>,
    color: Color,
) -> fyrox::scene::mesh::surface::Surface {
    let transform = Matrix4::new_translation(&offset) * Matrix4::new_nonuniform_scaling(&scale);
    colored_surface(SurfaceData::make_cube(transform), color)
}

/// A colored sphere surface, optionally squashed on Y.
pub fn sphere_surface(
    offset: Vector3<f32>,
    radius: f32,
    squash_y: f32,
    color: Color,
) -> fyrox::scene::mesh::surface::Surface {
    let transform = Matrix4::new_translation(&offset)
        * Matrix4::new_nonuniform_scaling(&Vector3::new(1.0, squash_y, 1.0));
    colored_surface(SurfaceData::make_sphere(12, 12, radius, &transform), color)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn height_is_deterministic() {
        let a = terrain_height(12.3, -7.8);
        let b = terrain_height(12.3, -7.8);
        assert_eq!(a, b);
    }

    #[test]
    fn height_is_finite_everywhere() {
        for &(x, z) in &[
            (0.0, 0.0),
            (WORLD_HALF, WORLD_HALF),
            (-WORLD_HALF, -WORLD_HALF),
            (WORLD_HALF, -WORLD_HALF),
            (1e6, -1e6),
            (f32::MAX, 0.0),
        ] {
            assert!(terrain_height(x, z).is_finite(), "height at ({x},{z})");
        }
    }

    #[test]
    fn spawn_area_is_flat() {
        assert!(terrain_height(0.0, 0.0).abs() < 0.01);
        assert!(terrain_height(2.0, -2.0).abs() < 0.2);
    }

    #[test]
    fn height_is_continuous() {
        // No cliffs: neighbors 0.1m apart differ by a small amount, walking
        // diagonally so both axes stay continuous.
        let (mut x, mut z) = (-40.0, -40.0);
        let mut prev = terrain_height(x, z);
        while x < 40.0 {
            x += 0.1;
            z += 0.037;
            let h = terrain_height(x, z);
            assert!((h - prev).abs() < 0.5, "jump at ({x}, {z})");
            prev = h;
        }
    }

    #[test]
    fn height_varies_across_world() {
        // Guards against a trivially flat implementation.
        let mut min = f32::MAX;
        let mut max = f32::MIN;
        let mut x = -60.0;
        while x <= 60.0 {
            let mut z = -60.0;
            while z <= 60.0 {
                let h = terrain_height(x, z);
                min = min.min(h);
                max = max.max(h);
                z += 3.0;
            }
            x += 3.0;
        }
        assert!(max - min > 1.0, "terrain is too flat: min={min} max={max}");
    }

    #[test]
    fn normal_is_unit_length_and_upward() {
        let n = terrain_normal(5.0, 5.0);
        assert!((n.magnitude() - 1.0).abs() < 1e-4);
        assert!(n.y > 0.0);
    }
}

// ---------------------------------------------------------------------------
// Resources: trees, rocks, berry bushes
// ---------------------------------------------------------------------------

use crate::inventory::ItemId;
use fyrox::core::algebra::UnitQuaternion;
use fyrox::core::pool::Handle;
use fyrox::scene::node::Node;
use fyrox::scene::transform::TransformBuilder;

/// Small deterministic RNG (xorshift64) so a session is reproducible from
/// its seed.
#[derive(Debug, Clone)]
pub struct Rand(u64);

impl Default for Rand {
    fn default() -> Self {
        Self(0x9E37_79B9_7F4A_7C15)
    }
}

impl Rand {
    pub fn new(seed: u64) -> Self {
        Self(seed.max(1))
    }

    pub fn from_clock() -> Self {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos() as u64)
            .unwrap_or(0);
        Self::new(nanos ^ 0x9E37_79B9_7F4A_7C15)
    }

    pub fn next_u32(&mut self) -> u32 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        (x >> 32) as u32
    }

    pub fn unit(&mut self) -> f32 {
        self.next_u32() as f32 / u32::MAX as f32
    }

    /// Uniform integer in `[min, max]` (inclusive).
    pub fn range(&mut self, min: u32, max: u32) -> u32 {
        if max <= min {
            min
        } else {
            min + self.next_u32() % (max - min + 1)
        }
    }

    pub fn range_f32(&mut self, min: f32, max: f32) -> f32 {
        min + self.unit() * (max - min)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ResourceKind {
    Tree,
    Rock,
    Bush,
}

impl ResourceKind {
    pub fn collision_radius(&self) -> f32 {
        match self {
            ResourceKind::Tree => 0.45,
            ResourceKind::Rock => 0.85,
            ResourceKind::Bush => 0.25,
        }
    }

    pub fn respawn_secs(&self) -> f32 {
        match self {
            ResourceKind::Tree => 120.0,
            ResourceKind::Rock => 180.0,
            ResourceKind::Bush => 45.0,
        }
    }

    /// Gathering progress per second with bare hands.
    pub fn gather_speed(&self) -> f32 {
        match self {
            ResourceKind::Tree => 0.5,
            ResourceKind::Rock => 0.15,
            ResourceKind::Bush => 0.8,
        }
    }

    pub fn prompt(&self) -> &'static str {
        match self {
            ResourceKind::Tree => "Tahan E · Tebang pohon",
            ResourceKind::Rock => "Tahan E · Tambang batu",
            ResourceKind::Bush => "Tahan E · Petik beri",
        }
    }

    pub fn loot(&self, rand: &mut Rand) -> Vec<(ItemId, u32)> {
        match self {
            ResourceKind::Tree => {
                let mut loot = vec![(ItemId::Wood, rand.range(2, 4))];
                if rand.unit() < 0.4 {
                    loot.push((ItemId::Fiber, 1));
                }
                loot
            }
            ResourceKind::Rock => vec![(ItemId::Stone, rand.range(2, 3))],
            ResourceKind::Bush => vec![
                (ItemId::Berry, rand.range(1, 2)),
                (ItemId::Fiber, 1),
            ],
        }
    }
}

/// A gatherable world object.
#[derive(Debug)]
pub struct ResourceNode {
    pub kind: ResourceKind,
    pub node: Handle<Node>,
    pub position: Vector3<f32>,
    pub depleted: bool,
    /// Seconds until respawn while depleted.
    pub respawn: f32,
}

fn tree_surfaces(rand: &mut Rand) -> Vec<fyrox::scene::mesh::surface::Surface> {
    let green = |g: f32| Color::opaque(60, (120.0 * g) as u8, 50);
    vec![
        colored_surface(
            SurfaceData::make_cylinder(
                8,
                0.22,
                2.4,
                true,
                &Matrix4::new_translation(&Vector3::new(0.0, 1.2, 0.0)),
            ),
            Color::opaque(96, 66, 40),
        ),
        colored_surface(
            SurfaceData::make_cone(
                10,
                1.6,
                2.4,
                &Matrix4::new_translation(&Vector3::new(0.0, 3.0, 0.0)),
            ),
            green(rand.range_f32(0.85, 1.15)),
        ),
        colored_surface(
            SurfaceData::make_cone(
                8,
                1.1,
                1.8,
                &Matrix4::new_translation(&Vector3::new(0.0, 4.1, 0.0)),
            ),
            green(rand.range_f32(0.95, 1.25)),
        ),
    ]
}

fn rock_surfaces(rand: &mut Rand) -> Vec<fyrox::scene::mesh::surface::Surface> {
    let shade = rand.range_f32(0.4, 0.62);
    let grey = |s: f32| Color::opaque((150.0 * s) as u8, (150.0 * s) as u8, (155.0 * s) as u8);
    vec![
        colored_surface(
            SurfaceData::make_sphere(
                8,
                6,
                0.9,
                &(Matrix4::new_translation(&Vector3::new(0.0, 0.45, 0.0))
                    * Matrix4::new_nonuniform_scaling(&Vector3::new(1.0, 0.65, 0.9))),
            ),
            grey(shade),
        ),
        colored_surface(
            SurfaceData::make_sphere(
                6,
                5,
                0.45,
                &Matrix4::new_translation(&Vector3::new(0.55, 0.25, 0.3)),
            ),
            grey(shade * 0.85),
        ),
    ]
}

fn bush_surfaces(rand: &mut Rand) -> Vec<fyrox::scene::mesh::surface::Surface> {
    let g = rand.range_f32(0.8, 1.1);
    let leaf = Color::opaque(50, (110.0 * g) as u8, 45);
    let berry = Color::opaque(190, 40, 55);
    let mut surfaces = vec![colored_surface(
        SurfaceData::make_sphere(
            8,
            6,
            0.6,
            &(Matrix4::new_translation(&Vector3::new(0.0, 0.4, 0.0))
                * Matrix4::new_nonuniform_scaling(&Vector3::new(1.1, 0.75, 1.0))),
        ),
        leaf,
    )];
    for i in 0..3 {
        let a = i as f32 * 2.1;
        surfaces.push(colored_surface(
            SurfaceData::make_sphere(
                5,
                4,
                0.09,
                &Matrix4::new_translation(&Vector3::new(
                    a.cos() * 0.5,
                    0.45 + 0.2 * (a * 1.7).sin(),
                    a.sin() * 0.5,
                )),
            ),
            berry,
        ));
    }
    surfaces
}

/// Spawns trees, rocks and bushes across the world.
pub fn spawn_resources(graph: &mut Graph) -> Vec<ResourceNode> {
    let mut rand = Rand::from_clock();
    let mut resources: Vec<ResourceNode> = Vec::new();
    let mut placed: Vec<Vector3<f32>> = Vec::new();
    let limit = WORLD_HALF - 6.0;

    // (kind, count, min distance from spawn, min spacing between props)
    let plan = [
        (ResourceKind::Tree, 160usize, 8.0f32, 4.2f32),
        (ResourceKind::Rock, 70, 6.0, 5.0),
        (ResourceKind::Bush, 90, 5.0, 3.6),
    ];

    for (kind, count, min_origin, spacing) in plan {
        let mut spawned = 0;
        let mut attempts = 0;
        while spawned < count && attempts < count * 40 {
            attempts += 1;
            let x = rand.range_f32(-limit, limit);
            let z = rand.range_f32(-limit, limit);
            if (x * x + z * z).sqrt() < min_origin {
                continue;
            }
            let pos = Vector3::new(x, terrain_height(x, z), z);
            if placed
                .iter()
                .any(|p| (p.x - pos.x).hypot(p.z - pos.z) < spacing)
            {
                continue;
            }
            placed.push(pos);

            let (surfaces, scale) = match kind {
                ResourceKind::Tree => (tree_surfaces(&mut rand), rand.range_f32(0.85, 1.35)),
                ResourceKind::Rock => (rock_surfaces(&mut rand), rand.range_f32(0.7, 1.6)),
                ResourceKind::Bush => (bush_surfaces(&mut rand), rand.range_f32(0.8, 1.2)),
            };

            let node = MeshBuilder::new(
                BaseBuilder::new()
                    .with_name("Resource")
                    .with_cast_shadows(false)
                    .with_local_transform(
                        TransformBuilder::new()
                            .with_local_position(pos)
                            .with_local_rotation(UnitQuaternion::from_axis_angle(
                                &Vector3::y_axis(),
                                rand.range_f32(0.0, std::f32::consts::TAU),
                            ))
                            .with_local_scale(Vector3::repeat(scale))
                            .build(),
                    ),
            )
            .with_surfaces(surfaces)
            .build(graph)
            .transmute();

            resources.push(ResourceNode {
                kind,
                node,
                position: pos,
                depleted: false,
                respawn: 0.0,
            });
            spawned += 1;
        }
    }
    resources
}

/// Advances respawn timers and re-shows nodes that grew back.
pub fn update_resources(resources: &mut [ResourceNode], dt: f32, graph: &mut Graph) {
    for resource in resources.iter_mut() {
        if resource.depleted {
            resource.respawn -= dt;
            if resource.respawn <= 0.0 {
                resource.depleted = false;
                graph[resource.node].set_visibility(true);
            }
        }
    }
}

/// Pushes the player out of prop collisions using circle-vs-circle on XZ plane.
/// Modifies `pos` to separate from overlapping resources.
pub fn collide_player(pos: &mut Vector3<f32>, resources: &[ResourceNode]) {
    for resource in resources {
        if resource.depleted {
            continue;
        }
        let radius = resource.kind.collision_radius() + 0.35;
        let dx = pos.x - resource.position.x;
        let dz = pos.z - resource.position.z;
        let dist_sq = dx * dx + dz * dz;
        if dist_sq < radius * radius && dist_sq > 1e-6 {
            let dist = dist_sq.sqrt();
            let push = (radius - dist) / dist;
            pos.x += dx * push;
            pos.z += dz * push;
        }
    }
}

#[cfg(test)]
mod resource_tests {
    use super::*;

    #[test]
    fn rand_range_stays_within_bounds() {
        let mut rand = Rand::new(42);
        for _ in 0..1000 {
            let v = rand.range(2, 4);
            assert!((2..=4).contains(&v));
            let f = rand.range_f32(-1.0, 1.0);
            assert!((-1.0..=1.0).contains(&f));
        }
    }

    #[test]
    fn rand_is_deterministic_per_seed() {
        let mut a = Rand::new(7);
        let mut b = Rand::new(7);
        for _ in 0..10 {
            assert_eq!(a.next_u32(), b.next_u32());
        }
    }

    #[test]
    fn collision_pushes_player_out_of_a_tree() {
        let resource = ResourceNode {
            kind: ResourceKind::Tree,
            node: Handle::default(),
            position: Vector3::new(0.0, 0.0, 0.0),
            depleted: false,
            respawn: 0.0,
        };
        let mut pos = Vector3::new(0.1, 0.0, 0.0);
        collide_player(&mut pos, std::slice::from_ref(&resource));
        let dist = pos.x.hypot(pos.z);
        assert!(dist >= ResourceKind::Tree.collision_radius() + 0.35 - 1e-3, "dist={dist}");
    }

    #[test]
    fn collision_ignores_far_positions_and_depleted_nodes() {
        let mut depleted = ResourceNode {
            kind: ResourceKind::Rock,
            node: Handle::default(),
            position: Vector3::new(0.0, 0.0, 0.0),
            depleted: true,
            respawn: 5.0,
        };
        let mut pos = Vector3::new(0.1, 0.0, 0.0);
        collide_player(&mut pos, std::slice::from_ref(&depleted));
        assert_eq!(pos, Vector3::new(0.1, 0.0, 0.0));
        depleted.depleted = false;
        let far = Vector3::new(30.0, 0.0, 0.0);
        let mut far_pos = far;
        collide_player(&mut far_pos, std::slice::from_ref(&depleted));
        assert_eq!(far_pos, far);
    }
}

// ---------------------------------------------------------------------------
// Buildings
// ---------------------------------------------------------------------------

/// Snaps a yaw to the nearest quarter turn (walls/floors align to a grid).
pub fn snap_rotation(yaw: f32) -> f32 {
    use std::f32::consts::FRAC_PI_2;
    (yaw / FRAC_PI_2).round() * FRAC_PI_2
}

/// Position where a placeable would land: 3 m ahead of the player.
pub fn placement_position(player_pos: Vector3<f32>, player_yaw: f32) -> Vector3<f32> {
    let x = player_pos.x + player_yaw.sin() * 3.0;
    let z = player_pos.z + player_yaw.cos() * 3.0;
    Vector3::new(x, terrain_height(x, z), z)
}

/// A placed structure.
#[derive(Debug)]
pub struct Building {
    pub kind: ItemId,
    /// Mesh node of the placed structure (kept for future despawn/upgrade).
    #[allow(dead_code)]
    pub node: Handle<Node>,
    pub position: Vector3<f32>,
    pub yaw: f32,
}
/// Returns surfaces for building types such as campfires and walls.
fn building_surfaces(kind: ItemId) -> Option<Vec<fyrox::scene::mesh::surface::Surface>> {
    let t = |x: f32, y: f32, z: f32| Matrix4::new_translation(&Vector3::new(x, y, z));
    let s = |x: f32, y: f32, z: f32| Matrix4::new_nonuniform_scaling(&Vector3::new(x, y, z));
    Some(match kind {
        ItemId::Campfire => {
            let mut surfaces = Vec::new();
            for i in 0..6 {
                let a = i as f32 * std::f32::consts::TAU / 6.0;
                surfaces.push(colored_surface(
                    SurfaceData::make_sphere(
                        6,
                        5,
                        0.16,
                        &(t(a.cos() * 0.55, 0.1, a.sin() * 0.55) * s(1.0, 0.7, 1.0)),
                    ),
                    Color::opaque(120, 118, 115),
                ));
            }
            for i in 0..3 {
                let a = i as f32 * std::f32::consts::TAU / 3.0;
                surfaces.push(colored_surface(
                    SurfaceData::make_cylinder(
                        6,
                        0.08,
                        0.8,
                        true,
                        &(t(0.0, 0.12, 0.0)
                            * Matrix4::new_rotation(Vector3::new(
                                0.5 * a.cos(),
                                0.0,
                                0.5 * a.sin(),
                            ))),
                    ),
                    Color::opaque(110, 74, 42),
                ));
            }
            surfaces.push(colored_surface(
                SurfaceData::make_cone(7, 0.28, 0.55, &t(0.0, 0.32, 0.0)),
                Color::opaque(255, 140, 40),
            ));
            surfaces.push(colored_surface(
                SurfaceData::make_cone(6, 0.15, 0.4, &t(0.0, 0.42, 0.0)),
                Color::opaque(255, 220, 90),
            ));
            surfaces
        }
        ItemId::Workbench => vec![
            cube_surface(Vector3::new(0.0, 0.9, 0.0), Vector3::new(1.4, 0.12, 0.8), Color::opaque(130, 90, 55)),
            cube_surface(Vector3::new(0.6, 0.45, 0.3), Vector3::new(0.12, 0.9, 0.12), Color::opaque(100, 68, 40)),
            cube_surface(Vector3::new(-0.6, 0.45, 0.3), Vector3::new(0.12, 0.9, 0.12), Color::opaque(100, 68, 40)),
            cube_surface(Vector3::new(0.6, 0.45, -0.3), Vector3::new(0.12, 0.9, 0.12), Color::opaque(100, 68, 40)),
            cube_surface(Vector3::new(-0.6, 0.45, -0.3), Vector3::new(0.12, 0.9, 0.12), Color::opaque(100, 68, 40)),
        ],
        ItemId::Wall => vec![cube_surface(
            Vector3::new(0.0, 1.0, 0.0),
            Vector3::new(2.0, 2.0, 0.26),
            Color::opaque(140, 104, 66),
        )],
        ItemId::Floor => vec![cube_surface(
            Vector3::new(0.0, 0.07, 0.0),
            Vector3::new(2.0, 0.14, 2.0),
            Color::opaque(150, 112, 72),
        )],
        ItemId::Bedroll => vec![
            cube_surface(Vector3::new(0.0, 0.06, 0.0), Vector3::new(0.9, 0.12, 1.9), Color::opaque(170, 60, 60)),
            sphere_surface(Vector3::new(0.0, 0.14, -0.75), 0.3, 0.4, Color::opaque(235, 230, 220)),
        ],
        _ => return None,
    })
}

/// Spawns a placed structure (and its light for fire sources).
/// Returns `None` for items that are not placeable.
pub fn spawn_building(
    kind: ItemId,
    pos: Vector3<f32>,
    yaw: f32,
    graph: &mut Graph,
) -> Option<Handle<Node>> {
    let surfaces = building_surfaces(kind)?;
    let node: Handle<Node> = MeshBuilder::new(
        BaseBuilder::new()
            .with_name("Building")
            .with_cast_shadows(false)
            .with_local_transform(
                TransformBuilder::new()
                    .with_local_position(pos)
                    .with_local_rotation(UnitQuaternion::from_axis_angle(&Vector3::y_axis(), yaw))
                    .build(),
            ),
    )
    .with_surfaces(surfaces)
    .build(graph)
    .transmute();

    match kind {
        ItemId::Campfire => {
            use fyrox::scene::light::{point::PointLightBuilder, BaseLightBuilder};
            PointLightBuilder::new(BaseLightBuilder::new(
                BaseBuilder::new().with_local_transform(
                    TransformBuilder::new()
                        .with_local_position(pos + Vector3::new(0.0, 1.0, 0.0))
                        .build(),
                ),
            ))
            .with_radius(9.0)
            .build(graph);
        }
        ItemId::Lantern => { /* lantern is a tool; light handled when held */ }
        _ => {}
    }
    Some(node)
}

/// Spawns the (hidden) placement marker: a flat yellow quad.
pub fn spawn_marker(graph: &mut Graph) -> Handle<Node> {
    MeshBuilder::new(
        BaseBuilder::new()
            .with_name("PlacementMarker")
            .with_visibility(false)
            .with_cast_shadows(false),
    )
    .with_surfaces(vec![cube_surface(
        Vector3::new(0.0, 0.0, 0.0),
        Vector3::new(0.7, 0.04, 0.7),
        Color::opaque(240, 220, 90),
    )])
    .build(graph)
    .transmute()
}

#[cfg(test)]
mod building_tests {
    use super::*;

    #[test]
    fn rotation_snaps_to_quarter_turns() {
        use std::f32::consts::{FRAC_PI_2, FRAC_PI_4, PI};
        assert_eq!(snap_rotation(0.1), 0.0);
        assert_eq!(snap_rotation(FRAC_PI_4 * 0.9), 0.0);
        assert_eq!(snap_rotation(FRAC_PI_4 * 1.1), FRAC_PI_2);
        assert_eq!(snap_rotation(FRAC_PI_2 + 0.1), FRAC_PI_2);
        assert_eq!(snap_rotation(PI), PI);
    }

    #[test]
    fn placement_is_three_meters_ahead_on_terrain() {
        let player = Vector3::new(4.0, 0.0, -6.0);
        // yaw 0 faces +Z.
        let pos = placement_position(player, 0.0);
        assert!((pos.x - 4.0).abs() < 1e-4);
        assert!((pos.z - (-3.0)).abs() < 1e-4);
        assert!((pos.y - terrain_height(pos.x, pos.z)).abs() < 1e-4);
    }
}

// ---------------------------------------------------------------------------
// Day/night cycle
// ---------------------------------------------------------------------------

/// Seconds of daytime per cycle.
pub const DAY_LENGTH_SECS: f32 = 300.0;
/// Seconds of night per cycle.
pub const NIGHT_LENGTH_SECS: f32 = 180.0;
pub const CYCLE_SECS: f32 = DAY_LENGTH_SECS + NIGHT_LENGTH_SECS;

/// Simple day/night clock.
#[derive(Debug, Clone, Copy)]
pub struct TimeOfDay {
    /// Seconds into the current cycle.
    pub time: f32,
    pub day: u32,
}

impl Default for TimeOfDay {
    fn default() -> Self {
        Self { time: 0.0, day: 1 }
    }
}

impl TimeOfDay {
    pub fn advance(&mut self, dt: f32) {
        self.time += dt;
        while self.time >= CYCLE_SECS {
            self.time -= CYCLE_SECS;
            self.day += 1;
        }
    }

    pub fn is_night(&self) -> bool {
        self.time >= DAY_LENGTH_SECS
    }

    /// Sun elevation in `[-0.8, 1]`: 0 at sunrise/sunset, 1 at midday,
    /// negative at night.
    pub fn sun_elevation(&self) -> f32 {
        if !self.is_night() {
            (self.time / DAY_LENGTH_SECS * std::f32::consts::PI).sin()
        } else {
            let p = (self.time - DAY_LENGTH_SECS) / NIGHT_LENGTH_SECS;
            -(p * std::f32::consts::PI).sin() * 0.8
        }
    }

    /// Skips the rest of the night (used by the bedroll).
    pub fn sleep_until_morning(&mut self) {
        if self.is_night() {
            self.time = 0.0;
            self.day += 1;
        }
    }

    pub fn clock_text(&self) -> String {
        format!(
            "Hari {} · {}",
            self.day,
            if self.is_night() { "🌙 Malam" } else { "☀️ Siang" }
        )
    }
}

fn lerp_color(a: Color, b: Color, t: f32) -> Color {
    let t = t.clamp(0.0, 1.0);
    let f = |x: u8, y: u8| (x as f32 + (y as f32 - x as f32) * t) as u8;
    Color::from_rgba(f(a.r, b.r), f(a.g, b.g), f(a.b, b.b), 255)
}

/// Sky clear color and ambient light color for a sun elevation.
pub fn sky_and_ambient(elevation: f32) -> (Color, Color) {
    let day_sky = Color::opaque(140, 190, 235);
    let sunset_sky = Color::opaque(235, 160, 110);
    let night_sky = Color::opaque(12, 16, 34);
    let day_ambient = Color::opaque(110, 110, 115);
    let night_ambient = Color::opaque(28, 32, 60);
    if elevation >= 0.0 {
        let t = elevation.clamp(0.0, 1.0);
        (
            lerp_color(sunset_sky, day_sky, t),
            lerp_color(night_ambient, day_ambient, (t * 2.0).min(1.0)),
        )
    } else {
        let t = (-elevation).clamp(0.0, 1.0);
        (
            lerp_color(sunset_sky, night_sky, t),
            lerp_color(day_ambient, night_ambient, t),
        )
    }
}

#[cfg(test)]
mod time_tests {
    use super::*;

    #[test]
    fn cycle_wraps_and_counts_days() {
        let mut t = TimeOfDay::default();
        t.advance(CYCLE_SECS - 1.0);
        assert_eq!(t.day, 1);
        t.advance(2.0);
        assert_eq!(t.day, 2);
        assert!(t.time < CYCLE_SECS);
    }

    #[test]
    fn night_boundaries() {
        let mut t = TimeOfDay::default();
        t.advance(DAY_LENGTH_SECS - 0.5);
        assert!(!t.is_night());
        t.advance(1.0);
        assert!(t.is_night());
        t.advance(NIGHT_LENGTH_SECS);
        assert!(!t.is_night());
    }

    #[test]
    fn sky_is_bright_at_day_and_dark_at_night() {
        let bright = |c: Color| c.r as u32 + c.g as u32 + c.b as u32;
        let (day_sky, day_amb) = sky_and_ambient(1.0);
        let (night_sky, night_amb) = sky_and_ambient(-0.8);
        assert!(bright(day_sky) > bright(night_sky) * 3);
        assert!(bright(day_amb) > bright(night_amb) * 2);
    }

    #[test]
    fn sleeping_skips_night_only() {
        let mut t = TimeOfDay::default();
        t.advance(DAY_LENGTH_SECS + 10.0);
        let day = t.day;
        t.sleep_until_morning();
        assert!(!t.is_night());
        assert_eq!(t.day, day + 1);
        // Sleeping during the day changes nothing.
        let before = t.time;
        t.sleep_until_morning();
        assert_eq!(t.time, before);
    }

    #[test]
    fn sun_elevation_peaks_at_midday_and_dips_at_midnight() {
        let mut t = TimeOfDay::default();
        t.advance(DAY_LENGTH_SECS / 2.0);
        assert!(t.sun_elevation() > 0.99);
        let mut t = TimeOfDay::default();
        t.advance(DAY_LENGTH_SECS + NIGHT_LENGTH_SECS / 2.0);
        assert!(t.sun_elevation() < -0.7);
    }
}
