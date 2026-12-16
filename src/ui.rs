//! In-game HUD built from Fyrox UI widgets: survival bars and hints.

use fyrox::{
    core::{algebra::Vector2, color::Color, pool::Handle},
    gui::{
        brush::Brush, button::ButtonBuilder, canvas::Canvas, canvas::CanvasBuilder,
        message::UiMessage, text::Text, text::TextBuilder, text::TextMessage,
        widget::WidgetBuilder, widget::WidgetMessage, BuildContext, UiNode,
    },
};

use crate::inventory::{self, Inventory, ItemId, RECIPES};
use crate::player::Stats;

pub const BAR_WIDTH: f32 = 220.0;
pub const BAR_HEIGHT: f32 = 14.0;

/// Handles of the HUD widgets that change at runtime.
#[derive(Debug)]
pub struct Hud {
    root: Handle<UiNode>,
    hp_fill: Handle<UiNode>,
    hunger_fill: Handle<UiNode>,
    stamina_fill: Handle<UiNode>,
    prompt: Handle<UiNode>,
    clock: Handle<UiNode>,
    xp_fill: Handle<UiNode>,
    level_text: Handle<UiNode>,
    quest_text: Handle<UiNode>,
    vignette: Handle<UiNode>,
    gather_bg: Handle<UiNode>,
    gather_fill: Handle<UiNode>,
}

/// Width of the gathering progress bar.
pub const GATHER_WIDTH: f32 = 180.0;

/// Builds a bar (dark background + colored fill child). Returns (bg, fill).
fn bar(
    ctx: &mut BuildContext,
    position: Vector2<f32>,
    color: Color,
) -> (Handle<UiNode>, Handle<UiNode>) {
    let fill: Handle<UiNode> = CanvasBuilder::new(
        WidgetBuilder::new()
            .with_width(BAR_WIDTH)
            .with_height(BAR_HEIGHT)
            .with_background(Brush::Solid(color).into()),
    )
    .build(ctx)
    .transmute();

    let background: Handle<UiNode> = CanvasBuilder::new(
        WidgetBuilder::new()
            .with_desired_position(position)
            .with_width(BAR_WIDTH)
            .with_height(BAR_HEIGHT)
            .with_child(fill)
            .with_background(Brush::Solid(Color::opaque(12, 12, 18)).into()),
    )
    .build(ctx)
    .transmute();

    (background, fill)
}

impl Hud {
    /// Builds the HUD widgets; the caller links [`Hud::root`] under the UI root.
    pub fn build(ctx: &mut BuildContext) -> Self {
        let (hp_bg, hp_fill) = bar(ctx, Vector2::new(0.0, 0.0), Color::opaque(220, 70, 80));
        let (hunger_bg, hunger_fill) =
            bar(ctx, Vector2::new(0.0, 22.0), Color::opaque(230, 160, 60));
        let (stamina_bg, stamina_fill) =
            bar(ctx, Vector2::new(0.0, 44.0), Color::opaque(240, 210, 90));
        let (xp_bg, xp_fill) = bar(ctx, Vector2::new(0.0, 66.0), Color::opaque(170, 120, 255));

        let hint: Handle<UiNode> = TextBuilder::new(
            WidgetBuilder::new()
                .with_desired_position(Vector2::new(0.0, 68.0))
                .with_width(420.0)
                .with_height(44.0),
        )
        .with_text("WASD gerak · E ambil · Klik kiri serang · C craft · Q makan · R bangkit")
        .build(ctx)
        .transmute();

        let level_text: Handle<UiNode> = TextBuilder::new(
            WidgetBuilder::new()
                .with_desired_position(Vector2::new(232.0, 22.0))
                .with_width(120.0)
                .with_height(20.0),
        )
        .with_text("Lv 1")
        .build(ctx)
        .transmute();

        let quest_text: Handle<UiNode> = TextBuilder::new(
            WidgetBuilder::new()
                .with_desired_position(Vector2::new(0.0, 144.0))
                .with_width(460.0)
                .with_height(22.0),
        )
        .with_text("")
        .build(ctx)
        .transmute();

        // Full-screen red flash shown briefly when the player is hit.
        let vignette: Handle<UiNode> = CanvasBuilder::new(
            WidgetBuilder::new()
                .with_width(100.0)
                .with_height(100.0)
                .with_visibility(false)
                .with_background(Brush::Solid(Color::from_rgba(255, 40, 40, 90)).into()),
        )
        .build(ctx)
        .transmute();

        let clock: Handle<UiNode> = TextBuilder::new(
            WidgetBuilder::new()
                .with_desired_position(Vector2::new(232.0, 0.0))
                .with_width(180.0)
                .with_height(20.0),
        )
        .with_text("")
        .build(ctx)
        .transmute();

        let prompt: Handle<UiNode> = TextBuilder::new(
            WidgetBuilder::new()
                .with_desired_position(Vector2::new(0.0, 96.0))
                .with_width(420.0)
                .with_height(22.0),
        )
        .with_text("")
        .build(ctx)
        .transmute();

        let gather_fill: Handle<UiNode> = CanvasBuilder::new(
            WidgetBuilder::new()
                .with_width(0.0)
                .with_height(8.0)
                .with_background(Brush::Solid(Color::opaque(160, 230, 120)).into()),
        )
        .build(ctx)
        .transmute();

        let gather_bg: Handle<UiNode> = CanvasBuilder::new(
            WidgetBuilder::new()
                .with_desired_position(Vector2::new(0.0, 122.0))
                .with_width(GATHER_WIDTH)
                .with_height(8.0)
                .with_visibility(false)
                .with_child(gather_fill)
                .with_background(Brush::Solid(Color::opaque(12, 12, 18)).into()),
        )
        .build(ctx)
        .transmute();

        let root: Handle<UiNode> = CanvasBuilder::new(
            WidgetBuilder::new()
                .with_desired_position(Vector2::new(16.0, 16.0))
                .with_width(420.0)
                .with_height(170.0)
                .with_child(vignette)
                .with_children([
                    hp_bg, hunger_bg, stamina_bg, xp_bg, hint, prompt, gather_bg, clock, level_text,
                    quest_text,
                ]),
        )
        .build(ctx)
        .transmute();

        Self {
            root,
            hp_fill,
            hunger_fill,
            stamina_fill,
            prompt,
            clock,
            xp_fill,
            level_text,
            quest_text,
            vignette,
            gather_bg,
            gather_fill,
        }
    }

    pub fn root(&self) -> Handle<UiNode> {
        self.root
    }
}

fn set_fill_width(ctx: &mut BuildContext, handle: Handle<UiNode>, fraction: f32) {
    set_width_fraction(ctx, handle, fraction, BAR_WIDTH);
}

fn set_width_fraction(ctx: &mut BuildContext, handle: Handle<UiNode>, fraction: f32, max: f32) {
    if let Ok(node) = ctx.try_get_node_mut(handle) {
        if let Some(canvas) = node.cast_mut::<Canvas>() {
            canvas.widget.set_width(max * fraction.clamp(0.0, 1.0));
        }
    }
}

/// Refreshes the HUD from the current player stats.
pub fn update(ctx: &mut BuildContext, hud: &Hud, stats: &Stats) {
    set_fill_width(ctx, hud.hp_fill, stats.hp / stats.max_hp);
    set_fill_width(ctx, hud.hunger_fill, stats.hunger / crate::player::MAX_HUNGER);
    set_fill_width(ctx, hud.stamina_fill, stats.stamina / crate::player::MAX_STAMINA);
}

/// Updates the interaction prompt text.
pub fn set_prompt(ctx: &mut BuildContext, hud: &Hud, text: &str) {
    ctx.send_message(UiMessage::for_widget(
        hud.prompt,
        TextMessage::Text(text.to_string()),
    ));
}

/// Shows/hides the gathering progress bar.
pub fn set_gather(ctx: &mut BuildContext, hud: &Hud, progress: Option<f32>) {
    match progress {
        Some(p) => {
            ctx.send_message(UiMessage::for_widget(
                hud.gather_bg,
                WidgetMessage::Visibility(true),
            ));
            if let Ok(node) = ctx.try_get_node_mut(hud.gather_fill) {
                if let Some(canvas) = node.cast_mut::<Canvas>() {
                    canvas.widget.set_width(GATHER_WIDTH * p.clamp(0.0, 1.0));
                }
            }
        }
        None => {
            ctx.send_message(UiMessage::for_widget(
                hud.gather_bg,
                WidgetMessage::Visibility(false),
            ));
        }
    }
}

// ---------------------------------------------------------------------------
// Crafting panel
// ---------------------------------------------------------------------------

/// A clickable recipe row.
#[derive(Debug)]
struct CraftRow {
    button: Handle<UiNode>,
    text: Handle<UiNode>,
    output: ItemId,
}

/// Toggleable crafting panel listing every recipe.
#[derive(Debug)]
pub struct CraftPanel {
    root: Handle<UiNode>,
    rows: Vec<CraftRow>,
    open: bool,
}

impl CraftPanel {
    pub fn build(ctx: &mut BuildContext) -> Self {
        let mut rows = Vec::new();
        let mut children: Vec<Handle<UiNode>> = Vec::new();

        children.push(
            TextBuilder::new(
                WidgetBuilder::new()
                    .with_desired_position(Vector2::new(8.0, 4.0))
                    .with_width(340.0)
                    .with_height(24.0),
            )
            .with_text("Crafting · tekan C untuk tutup")
            .build(ctx)
            .transmute(),
        );

        for (i, recipe) in RECIPES.iter().enumerate() {
            let text: Handle<UiNode> = TextBuilder::new(
                WidgetBuilder::new()
                    .with_desired_position(Vector2::new(10.0, 3.0))
                    .with_width(320.0)
                    .with_height(20.0),
            )
            .with_text("")
            .build(ctx)
            .transmute();
            let button: Handle<UiNode> = ButtonBuilder::new(
                WidgetBuilder::new()
                    .with_desired_position(Vector2::new(4.0, 30.0 + i as f32 * 30.0))
                    .with_width(344.0)
                    .with_height(26.0),
            )
            .with_content(text)
            .build(ctx)
            .transmute();
            rows.push(CraftRow {
                button,
                text,
                output: recipe.output,
            });
            children.push(button);
        }

        let root: Handle<UiNode> = CanvasBuilder::new(
            WidgetBuilder::new()
                .with_desired_position(Vector2::new(16.0, 150.0))
                .with_width(356.0)
                .with_height(40.0 + RECIPES.len() as f32 * 30.0)
                .with_visibility(false)
                .with_children(children)
                .with_background(Brush::Solid(Color::opaque(14, 14, 22)).into()),
        )
        .build(ctx)
        .transmute();

        Self {
            root,
            rows,
            open: false,
        }
    }

    pub fn root(&self) -> Handle<UiNode> {
        self.root
    }

    pub fn is_open(&self) -> bool {
        self.open
    }

    pub fn set_open(&mut self, ctx: &mut BuildContext, open: bool) {
        self.open = open;
        ctx.send_message(UiMessage::for_widget(
            self.root,
            WidgetMessage::Visibility(open),
        ));
    }

    pub fn toggle(&mut self, ctx: &mut BuildContext) {
        self.set_open(ctx, !self.open);
    }

    /// Maps a clicked button handle back to the item it crafts.
    pub fn output_for(&self, destination: Handle<UiNode>) -> Option<ItemId> {
        self.rows
            .iter()
            .find(|row| row.button == destination)
            .map(|row| row.output)
    }

    /// Refreshes row labels and availability colors.
    pub fn refresh(
        &self,
        ctx: &mut BuildContext,
        inv: &Inventory,
        near_workbench: bool,
        near_campfire: bool,
    ) {
        for (row, recipe) in self.rows.iter().zip(RECIPES) {
            let craftable = inventory::can_craft(recipe, inv, near_workbench, near_campfire);
            let label = format!(
                "{} {} · {}",
                recipe.output.icon(),
                recipe.output.name(),
                recipe.cost_text()
            );
            ctx.send_message(UiMessage::for_widget(
                row.text,
                TextMessage::Text(label),
            ));
            if let Ok(node) = ctx.try_get_node_mut(row.text) {
                if let Some(text) = node.cast_mut::<Text>() {
                    text.widget.set_foreground(Brush::Solid(if craftable {
                        Color::opaque(205, 240, 185)
                    } else {
                        Color::opaque(125, 125, 140)
                    }));
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Hotbar
// ---------------------------------------------------------------------------

pub const SLOT_SIZE: f32 = 44.0;
pub const SLOT_GAP: f32 = 4.0;
pub const HOTBAR_SLOTS: usize = 10;

#[derive(Debug)]
struct HotbarSlot {
    bg: Handle<UiNode>,
    icon: Handle<UiNode>,
    count: Handle<UiNode>,
}

/// Bottom-center hotbar showing owned tools/placeables.
#[derive(Debug)]
pub struct Hotbar {
    root: Handle<UiNode>,
    slots: Vec<HotbarSlot>,
}

impl Hotbar {
    pub fn build(ctx: &mut BuildContext) -> Self {
        let mut slots = Vec::new();
        let mut children = Vec::new();
        for i in 0..HOTBAR_SLOTS {
            let icon: Handle<UiNode> = TextBuilder::new(
                WidgetBuilder::new()
                    .with_desired_position(Vector2::new(7.0, 2.0))
                    .with_width(32.0)
                    .with_height(24.0),
            )
            .with_text("")
            .build(ctx)
            .transmute();
            let count: Handle<UiNode> = TextBuilder::new(
                WidgetBuilder::new()
                    .with_desired_position(Vector2::new(26.0, 24.0))
                    .with_width(18.0)
                    .with_height(16.0),
            )
            .with_text("")
            .build(ctx)
            .transmute();
            let bg: Handle<UiNode> = CanvasBuilder::new(
                WidgetBuilder::new()
                    .with_desired_position(Vector2::new(
                        i as f32 * (SLOT_SIZE + SLOT_GAP),
                        0.0,
                    ))
                    .with_width(SLOT_SIZE)
                    .with_height(SLOT_SIZE)
                    .with_children([icon, count])
                    .with_background(Brush::Solid(Color::opaque(20, 20, 28)).into()),
            )
            .build(ctx)
            .transmute();
            children.push(bg);
            slots.push(HotbarSlot { bg, icon, count });
        }

        let root: Handle<UiNode> = CanvasBuilder::new(
            WidgetBuilder::new()
                .with_width(HOTBAR_SLOTS as f32 * (SLOT_SIZE + SLOT_GAP))
                .with_height(SLOT_SIZE)
                .with_children(children),
        )
        .build(ctx)
        .transmute();

        Self { root, slots }
    }

    pub fn root(&self) -> Handle<UiNode> {
        self.root
    }

    /// Repositions the bar and refreshes icons/counts/selection.
    pub fn refresh(
        &self,
        ctx: &mut BuildContext,
        items: &[ItemId],
        selected: usize,
        inv: &Inventory,
        screen: Vector2<f32>,
    ) {
        let width = HOTBAR_SLOTS as f32 * (SLOT_SIZE + SLOT_GAP);
        ctx.send_message(UiMessage::for_widget(
            self.root,
            WidgetMessage::DesiredPosition(Vector2::new(
                screen.x / 2.0 - width / 2.0,
                screen.y - 72.0,
            )),
        ));
        for (i, slot) in self.slots.iter().enumerate() {
            let item = items.get(i).copied();
            let icon_text = item.map(|it| it.icon().to_string()).unwrap_or_default();
            let count_text = match item {
                Some(it) if it.is_placeable() => inv.count(it).to_string(),
                _ => String::new(),
            };
            ctx.send_message(UiMessage::for_widget(
                slot.icon,
                TextMessage::Text(icon_text),
            ));
            ctx.send_message(UiMessage::for_widget(
                slot.count,
                TextMessage::Text(count_text),
            ));
            if let Ok(node) = ctx.try_get_node_mut(slot.bg) {
                if let Some(canvas) = node.cast_mut::<Canvas>() {
                    let highlight = i == selected && item.is_some();
                    canvas.widget.set_background(Brush::Solid(if highlight {
                        Color::opaque(90, 78, 34)
                    } else {
                        Color::opaque(20, 20, 28)
                    }));
                }
            }
        }
    }
}

/// Updates the day/night clock label.
pub fn set_clock(ctx: &mut BuildContext, hud: &Hud, text: &str) {
    ctx.send_message(UiMessage::for_widget(
        hud.clock,
        TextMessage::Text(text.to_string()),
    ));
}

/// Updates the XP bar and level label.
pub fn set_xp(ctx: &mut BuildContext, hud: &Hud, level: &crate::progression::Level) {
    set_width_fraction(ctx, hud.xp_fill, level.fraction(), BAR_WIDTH);
    ctx.send_message(UiMessage::for_widget(
        hud.level_text,
        TextMessage::Text(format!("Lv {}", level.level)),
    ));
}

/// Updates the quest tracker line.
pub fn set_quest(ctx: &mut BuildContext, hud: &Hud, text: &str) {
    ctx.send_message(UiMessage::for_widget(
        hud.quest_text,
        TextMessage::Text(text.to_string()),
    ));
}

/// Shows/hides the damage vignette, sized to the screen.
pub fn set_vignette(ctx: &mut BuildContext, hud: &Hud, screen: Vector2<f32>, visible: bool) {
    ctx.send_message(UiMessage::for_widget(
        hud.vignette,
        WidgetMessage::Width(screen.x),
    ));
    ctx.send_message(UiMessage::for_widget(
        hud.vignette,
        WidgetMessage::Height(screen.y),
    ));
    ctx.send_message(UiMessage::for_widget(
        hud.vignette,
        WidgetMessage::Visibility(visible),
    ));
}
