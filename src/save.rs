//! Local save/load of the game state to JSON.

use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

pub const SAVE_VERSION: u32 = 1;

/// A placed structure as stored on disk.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SavedBuilding {
    pub kind: String,
    pub pos: [f32; 3],
    pub yaw: f32,
}

/// Everything persisted between sessions.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SaveData {
    pub version: u32,
    pub player_pos: [f32; 3],
    pub hp: f32,
    pub hunger: f32,
    pub inventory: Vec<(String, u32)>,
    pub day: u32,
    pub time: f32,
    #[serde(default)]
    pub level: u32,
    #[serde(default)]
    pub xp: f32,
    #[serde(default)]
    pub quest_index: usize,
    pub buildings: Vec<SavedBuilding>,
}

/// Writes `data` as pretty JSON, creating parent directories.
pub fn save(data: &SaveData, path: &Path) -> std::io::Result<()> {
    if let Some(dir) = path.parent() {
        if !dir.as_os_str().is_empty() {
            std::fs::create_dir_all(dir)?;
        }
    }
    let json = serde_json::to_string_pretty(data).map_err(std::io::Error::other)?;
    std::fs::write(path, json)
}

/// Reads a save file. Returns `None` for a missing, corrupt or
/// incompatible file - the game then starts fresh instead of crashing.
pub fn load(path: &Path) -> Option<SaveData> {
    let text = std::fs::read_to_string(path).ok()?;
    let data: SaveData = serde_json::from_str(&text).ok()?;
    if data.version != SAVE_VERSION {
        return None;
    }
    Some(data)
}

/// Where the game keeps its save file.
pub fn default_save_path() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("save.json")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample() -> SaveData {
        SaveData {
            version: SAVE_VERSION,
            player_pos: [1.5, 2.0, -3.5],
            hp: 42.0,
            hunger: 77.0,
            inventory: vec![("wood".to_string(), 5), ("axe".to_string(), 1)],
            day: 3,
            time: 120.0,
            level: 4,
            xp: 33.0,
            quest_index: 2,
            buildings: vec![SavedBuilding {
                kind: "campfire".to_string(),
                pos: [2.0, 0.4, 1.0],
                yaw: 0.5,
            }],
        }
    }

    fn temp_path(name: &str) -> PathBuf {
        std::env::temp_dir().join(format!(
            "aetheria-save-test-{}-{name}.json",
            std::process::id()
        ))
    }

    #[test]
    fn save_then_load_roundtrips() {
        let path = temp_path("roundtrip");
        let data = sample();
        save(&data, &path).expect("save must succeed");
        let loaded = load(&path).expect("load must succeed");
        assert_eq!(loaded, data);
        std::fs::remove_file(&path).ok();
    }

    #[test]
    fn missing_file_loads_as_none() {
        assert_eq!(load(&temp_path("missing")), None);
    }

    #[test]
    fn corrupt_file_loads_as_none() {
        let path = temp_path("corrupt");
        std::fs::write(&path, "{ this is not json !!").unwrap();
        assert_eq!(load(&path), None);
        // Wrong version also refuses.
        let mut data = sample();
        data.version = 999;
        save(&data, &path).unwrap();
        assert_eq!(load(&path), None);
        std::fs::remove_file(&path).ok();
    }
}
