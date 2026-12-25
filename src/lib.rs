//! EnderStorage for Horizon — frequency-linked ender chests and ender tanks.
//!
//! Ported from EnderStorage 2.13.0 (`TheCBProject/EnderStorage`, MIT). [`runtime`] is the pure
//! truth — the frequency, the per-frequency store and tank store, and the three-way merge with its
//! tests — and is byte-identical to the retired `.hnmod` port's file. [`support`] is the glue: block
//! entities, store files, clicks, buckets and commands. This file is the one `impl Hooks`.
//!
//! # Where the retired container's hooks went
//!
//! The 2026-11-17 mod-API merge (#16941, launcher ≥ 0.2.70) retired `.hnmod`: the plan, the injection
//! points and the per-hook helper files are gone. A hook is a typed method here, and a moment that
//! belongs to one block or one item is a **Part** attached to it.
//!
//! | `.hnmod` hook (API) | here |
//! |---|---|
//! | the `content_root` injection (AE2 pattern) | gone: one flat `.hmod` carries `assets/` and `data/` itself |
//! | `component_types` (65) | [`Mod::component_types`] → `support::declare_component` |
//! | `block_entity` (15) | the block entity **types** declared in [`Mod::register`] |
//! | `block_entity_ticks` (15) | `support::Chest`/`support::TankPart` (`BlockEntityPart::block_entity_ticks`) |
//! | `block_entity_container` (16/17) | `Registrar::block_container` in [`Mod::register`] |
//! | `block_entity_fluids` (54) | `Registrar::block_fluids` in [`Mod::register`] |
//! | `block_entity_tick` (17) | `BlockEntityPart::block_entity_tick` on both Parts |
//! | custom chest renderer (`block_entity_submit`, NeoForge `EntityRenderersEvent.RegisterRenderers`) | `BlockEntityPart::block_entity_submit` on `support::ChestEntity` (the chest model, the frequency's wool bands, the lid turned by the `open` state) |
//! | `block_entity_update_tag` (the client's copy of a block entity) | `BlockEntityPart::block_entity_update_tag` on `support::ChestEntity` (the frequency the renderer draws) |
//! | `right_click_block` (21) | [`Mod::right_click_block`] |
//! | `bucket_empty` (179) | [`Mod::fill_bucket`] |
//! | `place_block` (14) | `ItemPart::on_block_placed_by` on `support::Placed` |
//! | `destroy_block` (14) | [`Mod::break_block`] |
//! | `loot_drops` (75) | [`Mod::loot_drops`] |
//! | pick-block (`getCloneItemStack`) | `BlockPart::clone_item_stack` on `support::Chest`/`support::TankPart` |
//! | `explosion_detonate` (22) | [`Mod::explosion_detonate`] |
//! | `world_lifecycle` (v1) | [`Mod::world_lifecycle`] |
//! | `server_tick` (4) | [`Mod::server_tick`] |
//! | `server_stopping` (v1) | [`Mod::server_stopping`] |
//! | `world_saved` (306) | [`Mod::world_saved`] |
//! | `register_commands` (8) | [`Mod::register_commands`] |
//! | `perform_command` (8) | [`Mod::run_mod_command`] |
//! | config file (gap 9, anarchyMode + personalItem + item_storage_size) | `register_configs` + `config_loading`/`config_reloading` → `support::register_config` / `support::config_loaded`; the size is read from disk at `register` (the container declaration cannot wait for `config_loading`) |
//! | `mod_container_viewers` (the opener count) | [`Mod::mod_container_viewers`] → `support::container_viewers` (the chest's `open` state, which swings its lid) |
pub mod runtime;
pub mod support;

use mod_api::{
    self, ComponentTypesEvent, ConfigLoadingEvent, ConfigReloadingEvent, Flow, Hooks,
    RegisterCommandsEvent, RegisterConfigsEvent, Registrar, RegistrationContext,
    RunModCommandEvent, ServerHost, ServerStoppingEvent, ServerTickEvent, WorldLifecycleEvent,
};

/// The mod keeps its state in the shared store, not in this struct: one store serves every chest in
/// every dimension (see `support`).
#[derive(Default)]
struct Mod;

#[mod_api::horizon_mod]
impl Hooks for Mod {
    /// Declare what the game answers for the two blocks (`EntityBlock` plus NeoForge's
    /// `RegisterCapabilitiesEvent`): a block entity type each, the chest's container at the
    /// size `item_storage_size` in the config file declares for this launch, the tank's
    /// 16-bucket tank, and the item Parts that carry a frequency to a placed block.
    fn register(&self, r: &mut dyn Registrar, cx: &RegistrationContext) {
        support::declare(r, cx);
    }

    /// The item component that carries a frequency, registered before content (and so the item's
    /// stack codec) loads.
    fn component_types(&self, _context: &RegistrationContext, event: &mut ComponentTypesEvent<'_>) {
        support::declare_component(event.types);
    }

    /// Colour-carrying grid crafting (the jar's `recolour_ender_*.json` recipes):
    /// at ee172b7 the hook finally exposes the grid inputs in row order.
    fn prepare_item_craft_result(
        &self,
        host: &mut dyn ServerHost,
        event: &mut mod_api::PrepareItemCraftResultEvent<'_>,
    ) {
        support::prepare_craft_result(host, event);
    }

    /// `/enderstorage freq|info` (upstream's own command file is commented out in 1.21.1).
    fn register_commands(&self, _host: &mut dyn ServerHost, event: &mut RegisterCommandsEvent<'_>) {
        support::declare_commands(event.commands);
    }

    /// Run one of the commands above and take it.
    fn run_mod_command(
        &self,
        host: &mut dyn ServerHost,
        event: &mut RunModCommandEvent<'_>,
    ) -> Flow {
        support::run_command(host, event)
    }

    /// A right click: a dye sets the chest's next colour band, a bucket fills or drains the tank.
    fn right_click_block(
        &self,
        host: mod_api::HostSide<'_>,
        event: &mut mod_api::RightClickBlockEvent<'_>,
    ) -> Flow {
        support::right_click(host, event)
    }

    /// A bucket aimed at the tank: one bucket in, and nothing poured into the world.
    fn fill_bucket(
        &self,
        host: &mut dyn ServerHost,
        event: &mut mod_api::FillBucketEvent<'_>,
    ) -> Flow {
        support::fill_bucket(host, event)
    }

    /// A player broke a chest or a tank: commit its contents to the store and remember the
    /// frequency for the drop.
    fn break_block(
        &self,
        host: &mut dyn ServerHost,
        event: &mut mod_api::BreakBlockEvent<'_>,
    ) -> Flow {
        support::break_block(host, event)
    }

    /// The broken block's item drop carries its frequency.
    fn loot_drops(&self, host: &mut dyn ServerHost, event: &mut mod_api::LootDropsEvent<'_>) {
        support::loot_drops(host, event);
    }

    /// An explosion about to break chests or tanks: the store keeps their contents.
    fn explosion_detonate(
        &self,
        host: &mut dyn ServerHost,
        event: &mut mod_api::ExplosionDetonateEvent<'_>,
    ) {
        support::explosion_detonate(host, event);
    }

    /// The world opened or closed: load the store lazily, save and forget it on a close.
    fn world_lifecycle(&self, host: &mut dyn ServerHost, event: &mut WorldLifecycleEvent<'_>) {
        support::world_lifecycle(host, event);
    }

    /// End of a running tick: the first tick loads the world, then the store write is debounced.
    fn server_tick(&self, host: &mut dyn ServerHost, event: &mut ServerTickEvent<'_>) {
        support::server_tick(host, event);
    }

    /// The server is stopping: flush the store.
    fn server_stopping(&self, host: &mut dyn ServerHost, _event: &mut ServerStoppingEvent) {
        support::server_stopping(host, _event);
    }

    /// The world finished a save: flush the store beside it.
    fn world_saved(&self, host: &mut dyn ServerHost, event: &mut mod_api::WorldSavedEvent) {
        support::world_saved(host, event);
    }

    /// A click in a menu a mod opened: execute it in this mod's pouch menu
    /// (the pin's menus move nothing themselves).
    fn menu_clicked(&self, host: &mut dyn ServerHost, event: &mut mod_api::MenuClickedEvent) {
        support::on_menu_clicked(host, event);
    }

    /// A pouch menu closed: forget its window.
    fn menu_closed(&self, host: &mut dyn ServerHost, event: &mut mod_api::MenuClosedEvent) {
        support::on_menu_closed(host, event);
    }

    /// The number of players with a chest's container open changed: the chest
    /// shows itself open (its lid swings) while any has it, like a barrel.
    fn mod_container_viewers(
        &self,
        host: &mut dyn ServerHost,
        event: &mut mod_api::ModContainerViewersEvent<'_>,
    ) {
        support::container_viewers(host, event);
    }

    /// Declare `config/enderstorage.cfg` (upstream's `./config/EnderStorage.cfg`):
    /// the game writes the defaults when the file is missing. `anarchyMode`,
    /// `personalItem` and `item_storage_size` are carried; the size takes
    /// effect at the next launch (the container is declared at `register`).
    fn register_configs(&self, _host: mod_api::HostSide<'_>, event: &mut RegisterConfigsEvent<'_>) {
        support::register_config(event);
    }

    /// The registered config was read: keep its switches.
    fn config_loading(&self, _host: mod_api::HostSide<'_>, event: &mut ConfigLoadingEvent<'_>) {
        support::config_loaded(event.config);
    }

    /// The config file changed on disk: apply the new switches.
    fn config_reloading(&self, _host: mod_api::HostSide<'_>, event: &mut ConfigReloadingEvent<'_>) {
        support::config_loaded(event.config);
    }
}
