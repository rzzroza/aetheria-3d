//! Inventory, items and crafting recipes.

use std::collections::HashMap;

/// Everything the player can carry.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ItemId {
    // Raw resources
    Wood,
    Stone,
    Berry,
    Fiber,
    Essence,
    // Tools
    Axe,
    Pickaxe,
    Sword,
    Spear,
    Torch,
    Lantern,
    // Placeables
    Campfire,
    Workbench,
    Wall,
    Floor,
    Bedroll,
    // Consumables
    Stew,
    Potion,
}

impl ItemId {
    /// Every item, used for save-file round-trips and tests.
    pub const ALL: [ItemId; 18] = [
        ItemId::Wood,
        ItemId::Stone,
        ItemId::Berry,
        ItemId::Fiber,
        ItemId::Essence,
        ItemId::Axe,
        ItemId::Pickaxe,
        ItemId::Sword,
        ItemId::Spear,
        ItemId::Torch,
        ItemId::Lantern,
        ItemId::Campfire,
        ItemId::Workbench,
        ItemId::Wall,
        ItemId::Floor,
        ItemId::Bedroll,
        ItemId::Stew,
        ItemId::Potion,
    ];

    /// Indonesian display name.
    pub fn name(&self) -> &'static str {
        match self {
            ItemId::Wood => "Kayu",
            ItemId::Stone => "Batu",
            ItemId::Berry => "Beri",
            ItemId::Fiber => "Serat",
            ItemId::Essence => "Esensi",
            ItemId::Axe => "Kapak",
            ItemId::Pickaxe => "Beliung",
            ItemId::Sword => "Pedang",
            ItemId::Spear => "Tombak",
            ItemId::Torch => "Obor",
            ItemId::Lantern => "Lentera",
            ItemId::Campfire => "Api Unggun",
            ItemId::Workbench => "Meja Kerja",
            ItemId::Wall => "Dinding",
            ItemId::Floor => "Lantai",
            ItemId::Bedroll => "Kasur Gulung",
            ItemId::Stew => "Sup Beri",
            ItemId::Potion => "Ramuan",
        }
    }

    pub fn icon(&self) -> &'static str {
        match self {
            ItemId::Wood => "🪵",
            ItemId::Stone => "🪨",
            ItemId::Berry => "🍒",
            ItemId::Fiber => "🌿",
            ItemId::Essence => "🔮",
            ItemId::Axe => "🪓",
            ItemId::Pickaxe => "⛏️",
            ItemId::Sword => "⚔️",
            ItemId::Spear => "🔱",
            ItemId::Torch => "🔥",
            ItemId::Lantern => "🏮",
            ItemId::Campfire => "🏕️",
            ItemId::Workbench => "🛠️",
            ItemId::Wall => "🧱",
            ItemId::Floor => "🟫",
            ItemId::Bedroll => "⛺",
            ItemId::Stew => "🍲",
            ItemId::Potion => "🧪",
        }
    }

    /// Stable id used by save files.
    pub fn id_str(&self) -> &'static str {
        match self {
            ItemId::Wood => "wood",
            ItemId::Stone => "stone",
            ItemId::Berry => "berry",
            ItemId::Fiber => "fiber",
            ItemId::Essence => "essence",
            ItemId::Axe => "axe",
            ItemId::Pickaxe => "pickaxe",
            ItemId::Sword => "sword",
            ItemId::Spear => "spear",
            ItemId::Torch => "torch",
            ItemId::Lantern => "lantern",
            ItemId::Campfire => "campfire",
            ItemId::Workbench => "workbench",
            ItemId::Wall => "wall",
            ItemId::Floor => "floor",
            ItemId::Bedroll => "bedroll",
            ItemId::Stew => "stew",
            ItemId::Potion => "potion",
        }
    }

    pub fn from_id_str(s: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|item| item.id_str() == s)
    }
/// Returns true for placeable items: campfire, workbench, wall, floor, and bedroll.
    pub fn is_placeable(&self) -> bool {
        matches!(
            self,
            ItemId::Campfire | ItemId::Workbench | ItemId::Wall | ItemId::Floor | ItemId::Bedroll
        )
    }
}

/// Counts of carried items.
#[derive(Debug, Default, Clone)]
pub struct Inventory {
    counts: HashMap<ItemId, u32>,
}

impl Inventory {
    pub fn add(&mut self, id: ItemId, amount: u32) {
        let slot = self.counts.entry(id).or_insert(0);
        *slot = slot.saturating_add(amount);
    }

    /// Removes `amount` of `id`. Returns false (leaving the inventory
    /// untouched) when there is not enough of it.
    pub fn remove(&mut self, id: ItemId, amount: u32) -> bool {
        let have = self.count(id);
        if have < amount {
            return false;
        }
        let left = have - amount;
        if left == 0 {
            self.counts.remove(&id);
        } else {
            self.counts.insert(id, left);
        }
        true
    }

    pub fn count(&self, id: ItemId) -> u32 {
        self.counts.get(&id).copied().unwrap_or(0)
    }

    /// Iterates over non-empty stacks.
    pub fn iter(&self) -> impl Iterator<Item = (ItemId, u32)> + '_ {
        self.counts.iter().map(|(id, n)| (*id, *n))
    }

    pub fn restore(&mut self, id: ItemId, amount: u32) {
        self.add(id, amount);
    }
}

/// Order in which owned tools/placeables appear on the hotbar.
pub const HOTBAR_ORDER: [ItemId; 11] = [
    ItemId::Axe,
    ItemId::Pickaxe,
    ItemId::Sword,
    ItemId::Spear,
    ItemId::Torch,
    ItemId::Lantern,
    ItemId::Campfire,
    ItemId::Workbench,
    ItemId::Wall,
    ItemId::Floor,
    ItemId::Bedroll,
];

/// Owned tools and placeables, in hotbar order (max 10 slots).
pub fn hotbar_items(inv: &Inventory) -> Vec<ItemId> {
    HOTBAR_ORDER
        .iter()
        .filter(|id| inv.count(**id) > 0)
        .copied()
        .take(10)
        .collect()
}

/// Attack damage of the best weapon the player owns (fists otherwise).
pub fn best_weapon_damage(inv: &Inventory) -> f32 {
    let mut best: f32 = 6.0; // fists
    for (id, damage) in [
        (ItemId::Axe, 10.0),
        (ItemId::Pickaxe, 8.0),
        (ItemId::Sword, 15.0),
        (ItemId::Spear, 20.0),
    ] {
        if inv.count(id) > 0 {
            best = best.max(damage);
        }
    }
    best
}

// ---------------------------------------------------------------------------
// Crafting
// ---------------------------------------------------------------------------

/// One craftable item.
pub struct Recipe {
    pub output: ItemId,
    /// Ingredient list: item and required count.
    pub cost: &'static [(ItemId, u32)],
    pub needs_workbench: bool,
    pub needs_campfire: bool,
}

impl Recipe {
    /// Human-readable cost, e.g. "3 Kayu + 2 Batu".
    pub fn cost_text(&self) -> String {
        self.cost
            .iter()
            .map(|(id, n)| format!("{n} {}", id.name()))
            .collect::<Vec<_>>()
            .join(" + ")
    }
}

use ItemId as I;

/// All recipes, in display order.
pub const RECIPES: &[Recipe] = &[
    Recipe { output: I::Axe, cost: &[(I::Wood, 3)], needs_workbench: false, needs_campfire: false },
    Recipe { output: I::Pickaxe, cost: &[(I::Wood, 3), (I::Stone, 2)], needs_workbench: false, needs_campfire: false },
    Recipe { output: I::Sword, cost: &[(I::Wood, 2), (I::Stone, 3)], needs_workbench: false, needs_campfire: false },
    Recipe { output: I::Torch, cost: &[(I::Wood, 1), (I::Fiber, 2)], needs_workbench: false, needs_campfire: false },
    Recipe { output: I::Campfire, cost: &[(I::Wood, 5), (I::Stone, 5)], needs_workbench: false, needs_campfire: false },
    Recipe { output: I::Workbench, cost: &[(I::Wood, 8), (I::Stone, 4)], needs_workbench: false, needs_campfire: false },
    Recipe { output: I::Wall, cost: &[(I::Wood, 4)], needs_workbench: false, needs_campfire: false },
    Recipe { output: I::Floor, cost: &[(I::Wood, 2)], needs_workbench: false, needs_campfire: false },
    Recipe { output: I::Bedroll, cost: &[(I::Wood, 3), (I::Fiber, 4)], needs_workbench: false, needs_campfire: false },
    Recipe { output: I::Spear, cost: &[(I::Wood, 4), (I::Stone, 2), (I::Essence, 1)], needs_workbench: true, needs_campfire: false },
    Recipe { output: I::Lantern, cost: &[(I::Essence, 2), (I::Wood, 2), (I::Stone, 1)], needs_workbench: true, needs_campfire: false },
    Recipe { output: I::Stew, cost: &[(I::Berry, 3)], needs_workbench: false, needs_campfire: true },
    Recipe { output: I::Potion, cost: &[(I::Berry, 2), (I::Essence, 1)], needs_workbench: false, needs_campfire: false },
];

pub fn recipe_for(output: ItemId) -> Option<&'static Recipe> {
    RECIPES.iter().find(|r| r.output == output)
}

/// Whether the recipe's station requirements and materials are satisfied.
pub fn can_craft(
    recipe: &Recipe,
    inv: &Inventory,
    near_workbench: bool,
    near_campfire: bool,
) -> bool {
    (!recipe.needs_workbench || near_workbench)
        && (!recipe.needs_campfire || near_campfire)
        && recipe.cost.iter().all(|(id, n)| inv.count(*id) >= *n)
}

/// Crafts atomically: checks everything first, then consumes and adds.
/// Returns false (leaving the inventory untouched) on any failure.
pub fn craft(
    recipe: &Recipe,
    inv: &mut Inventory,
    near_workbench: bool,
    near_campfire: bool,
) -> bool {
    if !can_craft(recipe, inv, near_workbench, near_campfire) {
        return false;
    }
    for &(id, n) in recipe.cost {
        inv.remove(id, n);
    }
    inv.add(recipe.output, 1);
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn add_remove_count_roundtrip() {
        let mut inv = Inventory::default();
        inv.add(ItemId::Wood, 3);
        inv.add(ItemId::Wood, 2);
        assert_eq!(inv.count(ItemId::Wood), 5);
        assert!(inv.remove(ItemId::Wood, 2));
        assert_eq!(inv.count(ItemId::Wood), 3);
    }

    #[test]
    fn removing_more_than_held_fails_and_changes_nothing() {
        let mut inv = Inventory::default();
        inv.add(ItemId::Stone, 2);
        assert!(!inv.remove(ItemId::Stone, 3));
        assert_eq!(inv.count(ItemId::Stone), 2);
    }

    #[test]
    fn removing_everything_empties_the_stack_without_underflow() {
        let mut inv = Inventory::default();
        inv.add(ItemId::Berry, 4);
        assert!(inv.remove(ItemId::Berry, 4));
        assert_eq!(inv.count(ItemId::Berry), 0);
        assert!(!inv.remove(ItemId::Berry, 1));
    }

    #[test]
    fn item_ids_roundtrip_through_save_strings() {
        for item in ItemId::ALL {
            assert_eq!(ItemId::from_id_str(item.id_str()), Some(item));
        }
        assert_eq!(ItemId::from_id_str("nope"), None);
    }

    #[test]
    fn craft_with_exact_materials_succeeds() {
        let recipe = recipe_for(ItemId::Axe).unwrap();
        let mut inv = Inventory::default();
        inv.add(ItemId::Wood, 3);
        assert!(craft(recipe, &mut inv, false, false));
        assert_eq!(inv.count(ItemId::Axe), 1);
        assert_eq!(inv.count(ItemId::Wood), 0);
    }

    #[test]
    fn craft_without_materials_fails_and_changes_nothing() {
        let recipe = recipe_for(ItemId::Pickaxe).unwrap();
        let mut inv = Inventory::default();
        inv.add(ItemId::Wood, 2); // not enough wood, no stone
        assert!(!craft(recipe, &mut inv, false, false));
        assert_eq!(inv.count(ItemId::Wood), 2);
        assert_eq!(inv.count(ItemId::Pickaxe), 0);
    }

    #[test]
    fn station_gated_recipe_requires_station() {
        let recipe = recipe_for(ItemId::Stew).unwrap(); // needs a campfire
        let mut inv = Inventory::default();
        inv.add(ItemId::Berry, 3);
        assert!(!can_craft(recipe, &inv, true, false));
        assert!(!craft(recipe, &mut inv, true, false));
        assert_eq!(inv.count(ItemId::Berry), 3);
        assert!(craft(recipe, &mut inv, true, true));
        assert_eq!(inv.count(ItemId::Stew), 1);
    }

    #[test]
    fn hotbar_lists_only_owned_items_in_fixed_order() {
        let mut inv = Inventory::default();
        assert!(hotbar_items(&inv).is_empty());
        inv.add(ItemId::Wall, 2);
        inv.add(ItemId::Axe, 1);
        assert_eq!(hotbar_items(&inv), vec![ItemId::Axe, ItemId::Wall]);
        inv.add(ItemId::Pickaxe, 1);
        assert_eq!(
            hotbar_items(&inv),
            vec![ItemId::Axe, ItemId::Pickaxe, ItemId::Wall]
        );
    }

    #[test]
    fn best_weapon_scales_with_owned_gear() {
        let mut inv = Inventory::default();
        assert_eq!(best_weapon_damage(&inv), 6.0);
        inv.add(ItemId::Axe, 1);
        assert_eq!(best_weapon_damage(&inv), 10.0);
        inv.add(ItemId::Spear, 1);
        assert_eq!(best_weapon_damage(&inv), 20.0);
    }

    #[test]
    fn every_recipe_has_accessible_ingredients() {
        // Every cost item must be a raw resource, a consumable or itself craftable.
        for recipe in RECIPES {
            for (id, _) in recipe.cost {
                let raw = matches!(
                    id,
                    ItemId::Wood | ItemId::Stone | ItemId::Berry | ItemId::Fiber | ItemId::Essence
                );
                assert!(
                    raw || recipe_for(*id).is_some(),
                    "recipe {:?} needs {id:?} which cannot be obtained",
                    recipe.output
                );
            }
        }
    }
}
