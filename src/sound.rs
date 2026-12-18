//! Procedural sound effects (no audio assets): short synthesized one-shots.

use fyrox::{
    core::pool::Handle,
    graph::BaseSceneGraph,
    scene::{
        base::BaseBuilder,
        graph::Graph,
        node::Node,
        sound::{Sound, SoundBuilder},
    },
};
use fyrox_sound::buffer::{DataSource, SoundBuffer, SoundBufferResource};

use crate::world::Rand;

const SAMPLE_RATE: usize = 44100;

/// One-shot effects the game can play.
#[derive(Debug, Clone, Copy)]
pub enum Sfx {
    Chop,
    Hit,
    Pickup,
    Hurt,
    LevelUp,
    Craft,
}

fn envelope(t: f32, dur: f32, curve: f32) -> f32 {
    let x = (t / dur).clamp(0.0, 1.0);
    (1.0 - x).powf(curve)
}

/// A decaying sine sweep from `from` Hz to `to` Hz.
fn sweep(from: f32, to: f32, dur: f32, curve: f32, gain: f32) -> Vec<f32> {
    let n = (dur * SAMPLE_RATE as f32) as usize;
    let mut out = Vec::with_capacity(n);
    let mut phase = 0.0f32;
    for i in 0..n {
        let t = i as f32 / SAMPLE_RATE as f32;
        let freq = from + (to - from) * (t / dur);
        phase += freq / SAMPLE_RATE as f32 * std::f32::consts::TAU;
        out.push(phase.sin() * envelope(t, dur, curve) * gain);
    }
    out
}

/// Decaying noise, for chops and thuds.
fn noise(dur: f32, curve: f32, gain: f32) -> Vec<f32> {
    let n = (dur * SAMPLE_RATE as f32) as usize;
    let mut rng = Rand::new(7);
    (0..n)
        .map(|i| {
            let t = i as f32 / SAMPLE_RATE as f32;
            rng.range_f32(-1.0, 1.0) * envelope(t, dur, curve) * gain
        })
        .collect()
}

fn mix(parts: &[Vec<f32>]) -> Vec<f32> {
    let len = parts.iter().map(|p| p.len()).max().unwrap_or(0);
    let mut out = vec![0.0; len];
    for part in parts {
        for (i, sample) in part.iter().enumerate() {
            out[i] += sample;
        }
    }
    out
}

fn concat(parts: &[Vec<f32>]) -> Vec<f32> {
    parts.iter().flatten().copied().collect()
}

fn to_buffer(samples: Vec<f32>) -> SoundBufferResource {
    let buffer = SoundBuffer::raw_generic(DataSource::Raw {
        sample_rate: SAMPLE_RATE,
        channel_count: 1,
        samples,
    })
    .expect("procedurally generated samples are valid");
    SoundBufferResource::new_embedded(buffer)
}

/// Sound nodes for every one-shot effect.
#[derive(Debug)]
pub struct SoundBank {
    chop: Handle<Node>,
    hit: Handle<Node>,
    pickup: Handle<Node>,
    hurt: Handle<Node>,
    levelup: Handle<Node>,
    craft: Handle<Node>,
}

impl SoundBank {
    pub fn build(graph: &mut Graph) -> Self {
        let spawn = |samples: Vec<f32>, graph: &mut Graph| -> Handle<Node> {
            let node: Handle<Node> = SoundBuilder::new(BaseBuilder::new())
                .with_buffer(Some(to_buffer(samples)))
                .with_play_once(true)
                .build(graph)
                .transmute();
            // Non-spatial: play as a 2D one-shot without a listener.
            if let Some(sound) = graph[node].cast_mut::<Sound>() {
                sound.set_spatial_blend(0.0);
            }
            node
        };
        Self {
            chop: spawn(
                mix(&[
                    noise(0.14, 2.5, 0.8),
                    sweep(180.0, 90.0, 0.14, 3.0, 0.4),
                ]),
                graph,
            ),
            hit: spawn(sweep(320.0, 110.0, 0.12, 2.0, 0.7), graph),
            pickup: spawn(
                concat(&[
                    sweep(660.0, 660.0, 0.07, 1.0, 0.5),
                    sweep(990.0, 990.0, 0.1, 1.5, 0.5),
                ]),
                graph,
            ),
            hurt: spawn(
                mix(&[
                    sweep(300.0, 90.0, 0.25, 1.5, 0.8),
                    noise(0.12, 3.0, 0.4),
                ]),
                graph,
            ),
            levelup: spawn(
                concat(&[
                    sweep(523.0, 523.0, 0.09, 1.0, 0.5),
                    sweep(659.0, 659.0, 0.09, 1.0, 0.5),
                    sweep(784.0, 784.0, 0.09, 1.0, 0.5),
                    sweep(1046.0, 1046.0, 0.18, 2.0, 0.5),
                ]),
                graph,
            ),
            craft: spawn(
                mix(&[
                    noise(0.05, 3.0, 0.5),
                    sweep(880.0, 1320.0, 0.12, 2.0, 0.5),
                ]),
                graph,
            ),
        }
    }

    /// Plays a one-shot from its start (repeatable).
    pub fn play(&self, sfx: Sfx, graph: &mut Graph) {
        let handle = match sfx {
            Sfx::Chop => self.chop,
            Sfx::Hit => self.hit,
            Sfx::Pickup => self.pickup,
            Sfx::Hurt => self.hurt,
            Sfx::LevelUp => self.levelup,
            Sfx::Craft => self.craft,
        };
        // Node may have been removed (e.g. one-shot finished or scene reload) - never index blindly.
        if let Ok(node) = graph.try_get_mut(handle) {
            if let Some(sound) = node.cast_mut::<Sound>() {
                sound.set_playback_time(0.0);
                sound.play();
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generated_effects_are_non_silent_and_finite() {
        let chop = mix(&[noise(0.05, 2.5, 0.8), sweep(180.0, 90.0, 0.05, 3.0, 0.4)]);
        assert!(!chop.is_empty());
        assert!(chop.iter().all(|s| s.is_finite()));
        assert!(chop.iter().any(|s| s.abs() > 0.01), "sound must be audible");
        for s in &chop {
            assert!(s.abs() <= 2.0, "mixed samples must not clip wildly");
        }
    }

    #[test]
    fn envelope_decays_to_zero() {
        assert!((envelope(0.0, 1.0, 2.0) - 1.0).abs() < 1e-6);
        assert!((envelope(1.0, 1.0, 2.0)).abs() < 1e-6);
        assert!(envelope(0.5, 1.0, 2.0) < envelope(0.4, 1.0, 2.0));
    }
}
