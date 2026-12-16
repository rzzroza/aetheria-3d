//! Character progression (XP/levels) and the quest chain.

use crate::inventory::ItemId;

// ---------------------------------------------------------------------------
// Levels
// ---------------------------------------------------------------------------

/// Player level and XP toward the next level.
#[derive(Debug, Clone, Copy, Default)]
pub struct Level {
    pub level: u32,
    pub xp: f32,
}

impl Level {
    pub fn new() -> Self {
        Self { level: 1, xp: 0.0 }
    }

    /// XP needed to go from `level` to `level + 1` (cubic-ish curve keeps
    /// early levels fast and later ones longer).
    pub fn xp_to_next(level: u32) -> f32 {
        60.0 * (level as f32).powf(1.35)
    }

    /// Adds XP and returns how many levels were gained.
    pub fn add_xp(&mut self, amount: f32) -> u32 {
        self.xp += amount.max(0.0);
        let mut gained = 0;
        while self.xp >= Self::xp_to_next(self.level) {
            self.xp -= Self::xp_to_next(self.level);
            self.level += 1;
            gained += 1;
        }
        gained
    }

    /// Progress into the current level, 0..1.
    pub fn fraction(&self) -> f32 {
        (self.xp / Self::xp_to_next(self.level)).clamp(0.0, 1.0)
    }
}

// ---------------------------------------------------------------------------
// Quests
// ---------------------------------------------------------------------------

/// What a quest asks for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum QuestGoal {
    Gather(ItemId, u32),
    Craft(ItemId),
    Kill(u32),
    SurviveNight(u32),
}

impl QuestGoal {
    pub fn needed(&self) -> u32 {
        match self {
            QuestGoal::Gather(_, n) | QuestGoal::Kill(n) | QuestGoal::SurviveNight(n) => *n,
            QuestGoal::Craft(_) => 1,
        }
    }

    pub fn describe(&self) -> String {
        match self {
            QuestGoal::Gather(id, n) => format!("Kumpulkan {n} {}", id.name()),
            QuestGoal::Craft(id) => format!("Buat {}", id.name()),
            QuestGoal::Kill(n) => format!("Kalahkan {n} bayangan"),
            QuestGoal::SurviveNight(n) => format!("Bertahan sampai malam ke-{n}"),
        }
    }
}

/// Events the game reports to the quest log.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum QuestEvent {
    Gathered(ItemId, u32),
    Crafted(ItemId),
    Killed,
    NightSurvived(u32),
}

/// A quest with live progress.
#[derive(Debug)]
pub struct Quest {
    pub title: &'static str,
    pub goal: QuestGoal,
    pub progress: u32,
    pub reward_xp: f32,
    pub reward_item: Option<(ItemId, u32)>,
}

impl Quest {
    fn is_done(&self) -> bool {
        self.progress >= self.goal.needed()
    }
}

/// Reward granted by completing a quest.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Reward {
    pub xp: f32,
    pub item: Option<(ItemId, u32)>,
}

/// The ordered quest chain.
#[derive(Debug)]
pub struct QuestLog {
    pub quests: Vec<Quest>,
    pub index: usize,
}

impl Default for QuestLog {
    fn default() -> Self {
        Self::new()
    }
}

impl QuestLog {
    pub fn new() -> Self {
        let quests = vec![
            Quest {
                title: "Langkah Pertama",
                goal: QuestGoal::Gather(ItemId::Wood, 8),
                progress: 0,
                reward_xp: 25.0,
                reward_item: Some((ItemId::Berry, 3)),
            },
            Quest {
                title: "Bekal Bertahan",
                goal: QuestGoal::Craft(ItemId::Axe),
                progress: 0,
                reward_xp: 35.0,
                reward_item: Some((ItemId::Fiber, 3)),
            },
            Quest {
                title: "Bayangan di Malam Hari",
                goal: QuestGoal::Kill(5),
                progress: 0,
                reward_xp: 60.0,
                reward_item: Some((ItemId::Essence, 2)),
            },
            Quest {
                title: "Titik Aman",
                goal: QuestGoal::Craft(ItemId::Campfire),
                progress: 0,
                reward_xp: 50.0,
                reward_item: Some((ItemId::Stone, 5)),
            },
            Quest {
                title: "Melewati Malam",
                goal: QuestGoal::SurviveNight(2),
                progress: 0,
                reward_xp: 100.0,
                reward_item: Some((ItemId::Potion, 2)),
            },
        ];
        Self { quests, index: 0 }
    }

    pub fn current(&self) -> Option<&Quest> {
        self.quests.get(self.index)
    }

    /// Reports an event. Returns the reward when it completes the current
    /// quest (exactly once per quest).
    pub fn on_event(&mut self, event: QuestEvent) -> Option<Reward> {
        let quest = self.quests.get_mut(self.index)?;
        let matches = match (&quest.goal, event) {
            (QuestGoal::Gather(want, _), QuestEvent::Gathered(got, n)) => *want == got && {
                quest.progress += n;
                true
            },
            (QuestGoal::Craft(want), QuestEvent::Crafted(got)) => {
                if *want == got {
                    quest.progress = 1;
                    true
                } else {
                    false
                }
            }
            (QuestGoal::Kill(_), QuestEvent::Killed) => {
                quest.progress += 1;
                true
            }
            (QuestGoal::SurviveNight(target), QuestEvent::NightSurvived(day)) => {
                if day >= *target {
                    quest.progress = *target;
                    true
                } else {
                    false
                }
            }
            _ => false,
        };
        if !matches {
            return None;
        }
        if quest.is_done() {
            let reward = Reward {
                xp: quest.reward_xp,
                item: quest.reward_item,
            };
            self.index += 1;
            Some(reward)
        } else {
            None
        }
    }

    /// Quest tracker line for the HUD.
    pub fn tracker_text(&self) -> String {
        match self.current() {
            Some(q) => format!(
                "📜 {}: {} ({}/{})",
                q.title,
                q.goal.describe(),
                q.progress.min(q.goal.needed()),
                q.goal.needed()
            ),
            None => "📜 Semua quest selesai!".to_string(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn xp_curve_grows_with_level() {
        assert!(Level::xp_to_next(2) > Level::xp_to_next(1));
        assert!(Level::xp_to_next(10) > Level::xp_to_next(9));
        assert!(Level::xp_to_next(1) > 0.0);
    }

    #[test]
    fn add_xp_levels_up_and_carries_remainder() {
        let mut l = Level::new();
        let need = Level::xp_to_next(1);
        assert_eq!(l.add_xp(need - 5.0), 0);
        assert_eq!(l.level, 1);
        assert_eq!(l.add_xp(10.0), 1);
        assert_eq!(l.level, 2);
        assert!((l.xp - 5.0).abs() < 1e-4);
    }

    #[test]
    fn huge_xp_grants_multiple_levels() {
        let mut l = Level::new();
        let gained = l.add_xp(10_000.0);
        assert!(gained >= 3, "gained={gained}");
        assert!(l.fraction() >= 0.0 && l.fraction() < 1.0);
    }

    #[test]
    fn gather_quest_progresses_and_completes_once() {
        let mut log = QuestLog::new();
        assert_eq!(log.index, 0);
        assert!(log.on_event(QuestEvent::Gathered(ItemId::Wood, 5)).is_none());
        assert_eq!(log.quests[0].progress, 5);
        // Wrong item does nothing.
        assert!(log.on_event(QuestEvent::Gathered(ItemId::Stone, 5)).is_none());
        assert_eq!(log.quests[0].progress, 5);
        let reward = log.on_event(QuestEvent::Gathered(ItemId::Wood, 3));
        assert!(reward.is_some());
        assert_eq!(log.index, 1);
        // Completing again is impossible: the next quest is different.
        assert!(log.on_event(QuestEvent::Gathered(ItemId::Wood, 3)).is_none());
    }

    #[test]
    fn craft_quest_needs_the_right_item() {
        let mut log = QuestLog::new();
        log.on_event(QuestEvent::Gathered(ItemId::Wood, 8)); // finish quest 1
        assert!(log.on_event(QuestEvent::Crafted(ItemId::Sword)).is_none());
        let reward = log.on_event(QuestEvent::Crafted(ItemId::Axe));
        assert_eq!(reward.map(|r| r.xp), Some(35.0));
    }

    #[test]
    fn kill_quest_counts_each_kill() {
        let mut log = QuestLog::new();
        log.on_event(QuestEvent::Gathered(ItemId::Wood, 8));
        log.on_event(QuestEvent::Crafted(ItemId::Axe));
        for _ in 0..4 {
            assert!(log.on_event(QuestEvent::Killed).is_none());
        }
        assert!(log.on_event(QuestEvent::Killed).is_some());
    }

    #[test]
    fn night_quest_requires_the_target_day() {
        let mut log = QuestLog::new();
        log.on_event(QuestEvent::Gathered(ItemId::Wood, 8));
        log.on_event(QuestEvent::Crafted(ItemId::Axe));
        for _ in 0..5 {
            log.on_event(QuestEvent::Killed);
        }
        log.on_event(QuestEvent::Crafted(ItemId::Campfire));
        assert!(log.on_event(QuestEvent::NightSurvived(1)).is_none());
        assert!(log.on_event(QuestEvent::NightSurvived(2)).is_some());
        assert_eq!(log.index, 5);
    }

    #[test]
    fn tracker_shows_progress() {
        let mut log = QuestLog::new();
        log.on_event(QuestEvent::Gathered(ItemId::Wood, 3));
        let text = log.tracker_text();
        assert!(text.contains("3/8"), "{text}");
    }
}
