//! Game-side glue for EnderStorage (frequency-linked ender chests and tanks).
//!
//! [`crate::runtime`] is the pure truth: the frequency, the per-frequency
//! [`Store`](crate::runtime::Store) and [`TankStore`](crate::runtime::TankStore), and the three-way
//! merge with its tests. This module is the only place that reads the game and writes it back: the
//! block entities' saved compounds and item slots, the store files beside the world, the dye click,
//! the bucket swap and the commands.
//!
//! Upstream keeps one inventory object per `Frequency` and every chest points at it. A Horizon mod
//! block entity owns its own slots, so the port keeps the store as the truth and **mirrors** it into
//! each chest once per block-entity tick, merging the two sides per slot (see `notes.md`).
//!
//! The 0.2.0 package replaced the retired `.hnmod` bundle; the mapping from the old hook helpers to
//! this module is in `notes.md` under `## Migration to the SDK format`.

use std::collections::{BTreeMap, HashMap};
use std::fmt::Write as _;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::sync::atomic::{AtomicU64, AtomicUsize, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use mod_api::{
    AnalogOutputEvent, BlockEntityPart, BlockEntityRef, BlockEntitySubmitEvent,
    BlockEntityTickEvent, BlockEntityTicksEvent, BlockEntityUpdateTagEvent, BlockPart, BlockState,
    ClientHost, CloneItemStackEvent, Command, CommandArgumentValue, CommandInvocation,
    CommandSource, Component, Compound, Config as ModConfig, ConfigFile, ConfigKind, CubeFace,
    FLUIDS, Flow, FluidBoxOptions, FluidIdentity, FluidResource, FluidStack, GameMode, Hand,
    HasAnalogOutputEvent, Host, HostSide, HostTransaction, Identifier, InstanceDirectory,
    InteractionResult, ItemKey, ItemPlace, ItemResource, ItemStack, LevelHost, LevelRef,
    MenuClickedEvent, MenuClosedEvent, MenuRef, MenuReplace, MenuSlotBacking, ModContainer,
    ModFluidTanks, NeighbourUpdate, PlayerRef, PrepareItemCraftResultEvent, RegisterConfigsEvent,
    Registrar, RegistrationContext, RunModCommandEvent, ServerHost, ServerTickEvent,
    ServerTickPhase, Tag, Text, Transaction, WorldLifecycleEvent, WorldPhase,
};

use crate::runtime::{
    BUCKET, Band, Colour, CraftCell, DEFAULT_PERSONAL_ITEM, Frequency, PouchMove, SLOTS, Slot,
    StackShape, Store, TANK_CAPACITY, Tank, TankStore, anarchy_mode, band_box,
    broken_drop_frequency, bucket_swap, chest_render, commit, commit_tank, dial_action,
    dial_arm_box, dial_base_box, dial_degrees, dial_label, eject_amount, gather_amounts, lid_x_rot,
    may_read, menu_name, menu_rows, outside_throw_amount, personal_action, personal_item,
    pick_block_frequency, pouch_bind_frequency, pouch_click, pouch_menu_title, recolour_craft,
    storage_size, switch, switch_tank, sync, sync_tank, tank_band_box, tank_comparator,
    tank_fluid_box, tank_pressure, tank_render, tank_write,
};

/// The chest block and its item; the tank block and its item (each pair shares one id).
const BLOCK: &str = "enderstorage:ender_chest";
const ITEM: &str = "enderstorage:ender_chest";
const TANK: &str = "enderstorage:ender_tank";
const TANK_ITEM: &str = "enderstorage:ender_tank";
/// The pouch item: one per player (`stacksTo(1)` upstream), carrying the same
/// frequency component as the chest and tank items.
const POUCH: &str = "enderstorage:ender_pouch";
/// Upstream's configured personal item (default `minecraft:diamond`): a
/// click with the item named by `personalItem` in
/// `config/enderstorage.cfg` on a chest or tank makes its frequency
/// personal, and sneaking with it detaches it again (and an anarchy break
/// drops one). The configured id is kept in `Core.personal` by
/// `config_loaded`; an id this game cannot resolve falls back to the
/// diamond (upstream's reset in `getPersonalItem`).
/// The registered config file (`config/enderstorage.cfg`, upstream's
/// `./config/EnderStorage.cfg` path): the game writes `DEFAULT_CONFIG`
/// there when it is missing and hands the text back at `config_loading`.
pub const CONFIG_FILE: &str = "enderstorage.cfg";
/// The config text written when the file is missing: upstream's defaults
/// for the keys this port carries (`anarchyMode=false`,
/// `personalItem=minecraft:diamond`, `item_storage_size=1`). The file syntax
/// is the port's `key=value` text, not upstream's CCL category format (the
/// parsers also accept the `B:`/`S:`/`I:` spellings); the remaining upstream
/// keys (`disableCreatorVisuals`, `useVanillaEnderChestsSounds`) have no
/// port features to switch.
const DEFAULT_CONFIG: &str = "\
# EnderStorage settings. anarchyMode: when true, chests and tanks lose
# their personal owner when broken (an extra personal item drops) and a
# pouch bound to another player's chest takes the public frequency.
# personalItem: the item that makes a frequency personal when clicked on
# a chest or tank (sneaking with it detaches again).
# item_storage_size: 0 = 3x3 (9 slots), 1 = 3x9 (27), 2 = 6x9 (54). Read at
# startup like upstream: changing it takes effect at the next launch.
anarchyMode=false
personalItem=minecraft:diamond
item_storage_size=1
";
/// `Inventory`'s off-hand slot (`player_inventory_slots`' numbers).
const OFF_HAND: u32 = 40;

/// The item component that carries a frequency (`component_types`).
pub const COMPONENT: &str = "enderstorage:frequency";
/// The store lives beside the world, so backups and the world travel together.
const STORE_DIR: &str = "enderstorage";
const STORE_FILE: &str = "frequencies.dat";
const TANK_FILE: &str = "tanks.dat";
/// Write at most once a second; a crash loses at most that much.
const SAVE_INTERVAL_TICKS: u64 = 20;
/// The vanilla chest menu for a declared slot count (`generic_9x1`/`9x3`/`9x6`
/// for 9/27/54), so hoppers, comparators and shift-clicks work through the
/// vanilla paths at every size.
fn menu_for(slots: usize) -> String {
    match slots {
        9 => "minecraft:generic_9x1",
        54 => "minecraft:generic_9x6",
        _ => "minecraft:generic_9x3",
    }
    .to_owned()
}

/// The chest size this launch declared at registration (upstream reads
/// `item_storage_size` once at load; the pin declares a container once, so a
/// mid-run file edit applies at the next launch). The default until
/// `declare` reads the config file from disk.
static DECLARED_SLOTS: AtomicUsize = AtomicUsize::new(SLOTS);

/// The declared chest size for this launch.
fn declared_slots() -> usize {
    DECLARED_SLOTS.load(Ordering::Relaxed)
}

/// The instance directory captured before registration, as a path (the game
/// folder the config lives under); none on a path this build cannot carry.
fn instance_path(context: &RegistrationContext) -> Option<PathBuf> {
    match context.instance_dir().ok()? {
        InstanceDirectory::Unix(bytes) => unix_path(bytes),
        _ => None,
    }
}

#[cfg(unix)]
fn unix_path(bytes: &[u8]) -> Option<PathBuf> {
    use std::os::unix::ffi::OsStringExt;
    Some(PathBuf::from(std::ffi::OsString::from_vec(bytes.to_vec())))
}

#[cfg(not(unix))]
fn unix_path(_bytes: &[u8]) -> Option<PathBuf> {
    None
}

/// The `item_storage_size` the config file on disk declares, read at
/// registration from `<instance>/config/enderstorage.cfg` (the same file the
/// registered config loads after registration; a missing file falls back to
/// the default, which the game then writes). Registration is the only place
/// the container declaration can learn the size: `config_loading` runs after
/// it, and a container cannot be redeclared mid-process.
fn declared_slots_from_disk(context: &RegistrationContext) -> usize {
    let mut candidates: Vec<PathBuf> = Vec::new();
    if let Some(path) = instance_path(context) {
        candidates.push(path);
    }
    if let Ok(cwd) = std::env::current_dir()
        && !candidates.contains(&cwd)
    {
        candidates.push(cwd);
    }
    for dir in candidates {
        if let Ok(text) = fs::read_to_string(dir.join("config").join(CONFIG_FILE)) {
            return storage_size(&text);
        }
    }
    SLOTS
}
/// The water and lava buckets the tank swaps with.
const BUCKET_ITEM: &str = "minecraft:bucket";

// ---------------------------------------------------------------------------
// The store's slot: one item, with the id a stack is and the saved compound it carries
// ---------------------------------------------------------------------------

/// One stored item: the id the game showed, the count, and the stack's saved compound (components
/// and damage included), exactly as `ItemStack.CODEC` writes it.
///
/// [`Slot::encode`] and [`Slot::decode`] are part of the pure store and take no host, so the text is
/// the stack's **network NBT** in hex: the only lossless, host-free form the SDK offers (a saved item
/// compound, read back with `Tag::try_from`). The `i <slot> hex:<bytes>` lines are the port's own
/// format, as the notes say; the `f <frequency>` lines stay readable.
#[derive(Clone, Debug, PartialEq)]
pub struct StoredItem {
    id: String,
    count: u32,
    nbt: Compound,
}

impl StoredItem {
    /// The store's value for a real stack; `None` for an item whose id this game does not know.
    fn of(host: &dyn Host, stack: &ItemStack) -> Option<Self> {
        let nbt = stack.to_nbt(host)?;
        Some(Self {
            id: stack.item().id(host),
            count: stack.count(),
            nbt,
        })
    }

    /// The stack a stored item stands for, including its components and damage.
    fn to_stack(&self, host: &dyn Host) -> Option<ItemStack> {
        if let Some(stack) = ItemStack::from_nbt(host, &self.nbt) {
            return Some(stack);
        }
        // A compound the game refuses falls back to the bare item and count, so a stored item is
        // never lost to a component this build does not know.
        let key: ItemKey = host.item_key(&Identifier::parse(&self.id).ok()?)?;
        ItemStack::new(key, self.count)
    }
}

impl Slot for StoredItem {
    fn encode(&self) -> String {
        let tag = Tag::from(&self.nbt);
        match Vec::<u8>::try_from(&tag) {
            Ok(bytes) => {
                let mut text = String::with_capacity(4 + bytes.len() * 2);
                text.push_str("hex:");
                for byte in bytes {
                    let _ = write!(text, "{byte:02x}");
                }
                text
            }
            // A compound past the network limits cannot be written; an empty slot is better than a
            // half-written file. `Store::encode` still produces a line, which drops the item.
            Err(_) => "hex:".to_owned(),
        }
    }

    fn decode(text: &str) -> Option<Self> {
        let bytes = unhex(text.strip_prefix("hex:")?)?;
        let Tag::Compound(nbt) = Tag::try_from(bytes).ok()? else {
            return None;
        };
        let id = match nbt.get(&"id".into()) {
            Some(Tag::String(id)) => id.to_string_lossy(),
            _ => return None,
        };
        let count = match nbt.get(&"count".into()) {
            Some(Tag::Int(count)) => u32::try_from(*count).ok()?,
            Some(Tag::Long(count)) => u32::try_from(*count).ok()?,
            None => 1,
            _ => return None,
        };
        (count > 0).then_some(Self { id, count, nbt })
    }

    fn key(&self) -> &str {
        &self.id
    }

    fn count(&self) -> u32 {
        self.count
    }

    fn with_count(&self, count: u32) -> Option<Self> {
        if count == 0 {
            return None;
        }
        let mut nbt = self.nbt.clone();
        nbt.insert("count".into(), Tag::Int(i32::try_from(count).ok()?));
        Some(Self {
            id: self.id.clone(),
            count,
            nbt,
        })
    }
}

fn unhex(text: &str) -> Option<Vec<u8>> {
    if !text.len().is_multiple_of(2) {
        return None;
    }
    let digits = text.as_bytes();
    let mut bytes = Vec::with_capacity(text.len() / 2);
    for pair in digits.chunks(2) {
        let high = hex_digit(pair[0])?;
        let low = hex_digit(pair[1])?;
        bytes.push((high << 4) | low);
    }
    Some(bytes)
}

fn hex_digit(digit: u8) -> Option<u8> {
    match digit {
        b'0'..=b'9' => Some(digit - b'0'),
        b'a'..=b'f' => Some(digit - b'a' + 10),
        b'A'..=b'F' => Some(digit - b'A' + 10),
        _ => None,
    }
}

/// A chest's slots as the store keeps them; a stack the game cannot name is dropped (it is not
/// reachable through any id, so it cannot be shared).
fn stored_slots(host: &dyn Host, items: &[Option<ItemStack>]) -> Vec<Option<StoredItem>> {
    items
        .iter()
        .map(|slot| slot.as_ref().and_then(|stack| StoredItem::of(host, stack)))
        .collect()
}

/// The store's slots as a chest's item slots, the declared size long.
fn stacks(host: &dyn Host, items: &[Option<StoredItem>]) -> Vec<Option<ItemStack>> {
    let mut out: Vec<Option<ItemStack>> = items
        .iter()
        .map(|slot| slot.as_ref().and_then(|item| item.to_stack(host)))
        .collect();
    out.resize(declared_slots(), None);
    out.truncate(declared_slots());
    out
}

// ---------------------------------------------------------------------------
// The frequency component
// ---------------------------------------------------------------------------

/// The `enderstorage:frequency` component: the three colours as
/// `left,middle,right`, plus `@<owner uuid>` for a personal frequency.
struct FrequencyTag;

impl Component for FrequencyTag {
    type Value = Tag;

    fn id(&self) -> &str {
        COMPONENT
    }

    /// A value that is not the frequency string is not this component: the stack reads as a
    /// default-frequency item rather than being guessed at.
    fn decode(&self, value: &Tag) -> Option<Tag> {
        match value {
            Tag::String(_) => Some(value.clone()),
            _ => None,
        }
    }

    fn encode(&self, value: Tag) -> Tag {
        value
    }
}

/// The frequency a stack carries, if any.
fn stack_frequency(stack: &ItemStack) -> Option<Frequency> {
    match stack.get(&FrequencyTag)? {
        Tag::String(text) => Frequency::parse(&text.to_string_lossy()),
        _ => None,
    }
}

/// Write a frequency into a stack's component patch; whether the stack took it.
fn write_stack_frequency(stack: &mut ItemStack, frequency: Frequency) -> bool {
    stack
        .set(&FrequencyTag, Tag::String(frequency.text().as_str().into()))
        .is_ok()
}

// ---------------------------------------------------------------------------
// The port's state
// ---------------------------------------------------------------------------

/// How many sibling chests one access aligns.
const SYNC_MIRRORS_PER_ACCESS: usize = 16;

/// One open pouch menu: the frequency it shows, and the slots it last
/// committed to that frequency's store (its merge snapshot).
#[derive(Clone, Debug)]
struct PouchMenu {
    frequency: Frequency,
    snapshot: Vec<Option<StoredItem>>,
}

/// One loaded chest of a frequency: where it is, and the server tick it last ticked in.
#[derive(Clone, Debug)]
struct Mirror {
    tick: u64,
    dimension: String,
    pos: [i32; 3],
}

thread_local! {
    /// Set while one access is being pushed into the other mirrors, so those mirrors' own notices
    /// do not push it back: without it two chests of one frequency would notify each other forever
    /// on the server thread.
    static SYNCING: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

/// Commit one chest's access to the store and align every other loaded mirror of the frequency.
fn on_contents_changed(host: &mut dyn ServerHost, pos: mod_api::BlockPos) {
    if SYNCING.with(std::cell::Cell::get) {
        return;
    }
    SYNCING.with(|flag| flag.set(true));
    push_access(host, pos);
    SYNCING.with(|flag| flag.set(false));
}

/// The body of [`on_contents_changed`], under the re-entrancy guard.
fn push_access(host: &mut dyn ServerHost, pos: mod_api::BlockPos) {
    let pos = [pos.x, pos.y, pos.z];
    let Some(level) = host.level(host.dimension()) else {
        return;
    };
    let Some(entity) = our_entity(&*host, level, pos, BLOCK) else {
        return;
    };
    let Some(mut data) = entity.data(&*host) else {
        return;
    };
    let frequency = be_frequency(&mut data);
    let uid = be_uid(&mut data);
    let current = stored_slots(&*host, &read_slots(&*host, entity));
    {
        let mut guard = core();
        let Some(state) = guard.as_mut() else {
            return;
        };
        let snapshot = state.snapshots.get(&uid).cloned();
        let committed = commit(&current, snapshot.as_deref(), &mut state.store, frequency);
        if committed {
            state.dirty = true;
        }
        state.snapshots.insert(uid, state.store.slots(frequency));
    }
    publish_store(host, frequency, Some(uid));
}

/// Write the store's slots for `frequency` into every registered loaded chest
/// of that frequency (except `except`, the chest the change came from), and
/// move those chests' snapshots with them. Shared by a chest access and by a
/// pouch-menu commit, so a pouch deposit reads back in a chest at once.
fn publish_store(host: &mut dyn ServerHost, frequency: Frequency, except: Option<u64>) {
    let seats: Vec<(u64, String, [i32; 3])> = {
        let guard = core();
        let Some(state) = guard.as_ref() else {
            return;
        };
        state
            .mirrors
            .get(&frequency)
            .map(|mirrors| {
                mirrors
                    .iter()
                    .filter(|(other, _)| Some(**other) != except)
                    .take(SYNC_MIRRORS_PER_ACCESS)
                    .map(|(id, mirror)| (*id, mirror.dimension.clone(), mirror.pos))
                    .collect()
            })
            .unwrap_or_default()
    };
    if seats.is_empty() {
        return;
    }
    let slots = {
        let guard = core();
        guard
            .as_ref()
            .map(|state| state.store.slots(frequency))
            .unwrap_or_default()
    };
    let stacks = stacks(&*host, &slots);
    for (other, dimension, at) in seats {
        if dimension != host.dimension() {
            continue;
        }
        let Some(level) = host.level(&dimension) else {
            continue;
        };
        let Some(entity) = our_entity(&*host, level, at, BLOCK) else {
            continue;
        };
        let _ = host.transaction(|host, tx| -> Result<(), ()> {
            for (slot, stack) in stacks.iter().enumerate() {
                let _ = entity.set_item_slot(
                    host,
                    tx,
                    u32::try_from(slot).unwrap_or(u32::MAX),
                    stack.clone(),
                );
            }
            Ok(())
        });
        let mut guard = core();
        if let Some(state) = guard.as_mut() {
            state.snapshots.insert(other, slots.clone());
        }
    }
}

/// Register this chest as a loaded mirror of `frequency` for the current tick.
///
/// Every loaded chest ticks every tick, so a uid that has not ticked for two ticks is unloaded,
/// broken or retuned. The registry is what lets an access on one chest push the store's state into
/// its siblings at once; Horizon gives each block entity its own inventory, so without that push a
/// sibling keeps a stale copy between ticks and can hand out items the store no longer holds.
fn register_mirror(
    state: &mut Core,
    frequency: Frequency,
    uid: u64,
    dimension: &str,
    pos: [i32; 3],
) {
    let tick = state.ticks;
    let mirrors = state.mirrors.entry(frequency).or_default();
    mirrors.retain(|_, seen| tick.saturating_sub(seen.tick) <= 1);
    mirrors.insert(
        uid,
        Mirror {
            tick,
            dimension: dimension.to_owned(),
            pos,
        },
    );
}

/// The port's state: the store, each chest's last synced slots, and the work a hook defers.
struct Core {
    world: Option<PathBuf>,
    store: Store<StoredItem>,
    /// Each frequency's tank, the world's truth.
    tanks: TankStore,
    /// Each tank block entity's last synced fluid, by its own uid.
    tank_snapshots: HashMap<u64, Tank>,
    /// Each chest's last synced slots, by its own uid (it moves with the block entity, so a piston
    /// move does not confuse the merge).
    snapshots: HashMap<u64, Vec<Option<StoredItem>>>,
    /// Frequencies a chest must take: from its item on placement, or a command.
    pending: Vec<(String, [i32; 3], Frequency)>,
    /// The loaded chests of each frequency, by uid: where each is, and the server tick it last
    /// ticked in. An access on one chest pushes the store's slots into these siblings at once, so
    /// none of them can hand out contents the store no longer holds.
    mirrors: BTreeMap<Frequency, BTreeMap<u64, Mirror>>,
    /// The frequency of a chest that just broke, for its item's drop.
    broken: HashMap<(String, [i32; 3]), Frequency>,
    /// Open pouch menus by `(player uuid, window)`: the frequency they show and
    /// the menu's last committed slots (the snapshot its next commit merges
    /// against, as a chest's tick does).
    pouches: HashMap<(u128, i32), PouchMenu>,
    /// Anarchy mode from `config/enderstorage.cfg` (upstream default false,
    /// until `config_loading` hands the file back).
    anarchy: bool,
    /// The configured personal item id from the same file (upstream default
    /// `minecraft:diamond`, until `config_loading` hands the file back).
    personal: String,
    /// Each tank block's comparator value, by (dimension, position): a
    /// `LevelHost` cannot read a block entity, so the tank's tick publishes
    /// what a comparator beside it must read (`analog_output`).
    tank_analog: HashMap<(String, [i32; 3]), i32>,
    /// Each chest's lid animation, by position: vanilla's `ChestLidController`
    /// state (the openness before and after the last tick) advanced from the
    /// render frame's animation clock.
    chests: HashMap<[i32; 3], LidAnim>,
    dirty: bool,
    tanks_dirty: bool,
    ticks: u64,
    last_save: u64,
}

impl Default for Core {
    fn default() -> Self {
        Core {
            world: None,
            store: Store::with_slots(declared_slots()),
            tanks: TankStore::new(),
            tank_snapshots: HashMap::new(),
            snapshots: HashMap::new(),
            pending: Vec::new(),
            mirrors: BTreeMap::new(),
            broken: HashMap::new(),
            pouches: HashMap::new(),
            anarchy: false,
            personal: DEFAULT_PERSONAL_ITEM.to_owned(),
            tank_analog: HashMap::new(),
            chests: HashMap::new(),
            dirty: false,
            tanks_dirty: false,
            ticks: 0,
            last_save: 0,
        }
    }
}

/// The store is world-global (one per frequency, shared by every chest in every dimension), so it is
/// process state rather than a field of one block entity. `Hooks` is `Send + Sync`, and a `static`
/// `Mutex` is the smallest way to keep the one store the game needs.
static CORE: Mutex<Option<Core>> = Mutex::new(None);

fn core() -> std::sync::MutexGuard<'static, Option<Core>> {
    CORE.lock().unwrap_or_else(|poison| poison.into_inner())
}

/// Declare `config/enderstorage.cfg` as this mod's COMMON config (upstream's
/// single `./config/EnderStorage.cfg`): the game writes the defaults there
/// when the file is missing (NeoForge's `registerConfig`).
pub fn register_config(event: &mut RegisterConfigsEvent<'_>) {
    event
        .configs
        .push(ModConfig::new("enderstorage", ConfigKind::Common, DEFAULT_CONFIG).file(CONFIG_FILE));
}

/// A registered config was read or re-read: keep this mod's file switches.
/// Every mod hears every config, so check both the mod id and the file.
/// `item_storage_size` is deliberately not applied here: the container was
/// declared at registration (see `declared_slots_from_disk`), and upstream
/// reads the key once at load too, so a mid-run edit applies at the next
/// launch with the new declaration.
pub fn config_loaded(file: &ConfigFile) {
    if file.mod_id != "enderstorage" || file.file != CONFIG_FILE {
        return;
    }
    let parsed_anarchy = anarchy_mode(&file.text);
    let parsed_personal = personal_item(&file.text);
    let mut guard = core();
    let state = guard.get_or_insert_with(Core::default);
    state.anarchy = parsed_anarchy;
    state.personal = parsed_personal;
}

/// Whether anarchy mode is currently in force (the upstream default, false,
/// until the game hands the config file back).
fn anarchy() -> bool {
    core().as_ref().is_some_and(|state| state.anarchy)
}

/// The personal item in force: the configured `personalItem` id when this
/// game can resolve it, else the diamond (upstream's reset of an
/// unresolvable id in `getPersonalItem`). The shape check lives in
/// `runtime::personal_item`; the registry check lives here, at the host.
fn personal_item_id(host: &mut dyn ServerHost) -> String {
    let configured = core().as_ref().map_or_else(
        || DEFAULT_PERSONAL_ITEM.to_owned(),
        |state| state.personal.clone(),
    );
    let resolved = Identifier::parse(&configured)
        .ok()
        .and_then(|id| host.item_key(&id))
        .is_some();
    if resolved {
        configured
    } else {
        DEFAULT_PERSONAL_ITEM.to_owned()
    }
}

/// A uid for a block entity, unique across a save: the time and a counter.
fn fresh_uid() -> u64 {
    static NEXT: AtomicU64 = AtomicU64::new(0);
    let count = NEXT.fetch_add(1, Ordering::Relaxed);
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |elapsed| elapsed.as_nanos() as u64);
    now.rotate_left(17) ^ count.wrapping_mul(0x9E37_79B9_7F4A_7C15)
}

/// The chest's frequency from its saved compound; the default when absent or unreadable. Inserts
/// the default so the chest keeps it.
fn be_frequency(nbt: &mut Compound) -> Frequency {
    if let Some(Tag::String(text)) = nbt.get(&"frequency".into())
        && let Some(frequency) = Frequency::parse(&text.to_string_lossy())
    {
        return frequency;
    }
    let frequency = Frequency::DEFAULT;
    set_be_frequency(nbt, frequency);
    frequency
}

/// The chest's frequency, read-only (the default when absent).
fn read_frequency(nbt: &Compound) -> Frequency {
    nbt.get(&"frequency".into())
        .and_then(|tag| match tag {
            Tag::String(text) => Frequency::parse(&text.to_string_lossy()),
            _ => None,
        })
        .unwrap_or(Frequency::DEFAULT)
}

fn set_be_frequency(nbt: &mut Compound, frequency: Frequency) {
    nbt.insert(
        "frequency".into(),
        Tag::String(frequency.text().as_str().into()),
    );
}

/// What a client gets of a chest: its frequency, so the renderer draws the
/// right bands. The pin sends no tag of a mod block entity unless the mod
/// answers `block_entity_update_tag` (`BlockEntity.getUpdateTag` is the mod's).
pub fn update_tag(event: &mut BlockEntityUpdateTagEvent<'_>) -> Option<Compound> {
    Some(frequency_tag(read_frequency(&event.entity.nbt)))
}

/// What a client gets of a tank: its frequency, its tank and the dial's
/// invert flag, so the renderer draws the right rings, fluid level and dial
/// swing. The tank compound is sent in the declaration's own `fluids` shape,
/// which the client's copy reads back with `read_be_tank` exactly as the
/// server's does; the flag is upstream's own `invert_redstone` key.
pub fn update_tank_tag(event: &mut BlockEntityUpdateTagEvent<'_>) -> Option<Compound> {
    let mut tag = frequency_tag(read_frequency(&event.entity.nbt));
    write_be_tank(&mut tag, &read_be_tank(&event.entity.nbt));
    set_be_invert(&mut tag, be_invert(&event.entity.nbt));
    Some(tag)
}

/// One frequency as the client tag carries it: the same `frequency` string the
/// saved compound holds, so the client's merge reads it back unchanged.
fn frequency_tag(frequency: Frequency) -> Compound {
    let mut tag = Compound::new();
    tag.insert(
        "frequency".into(),
        Tag::String(frequency.text().as_str().into()),
    );
    tag
}

/// The chest's uid, made and kept on first use.
fn be_uid(nbt: &mut Compound) -> u64 {
    if let Some(Tag::Long(uid)) = nbt.get(&"uid".into()) {
        return *uid as u64;
    }
    let uid = fresh_uid();
    nbt.insert("uid".into(), Tag::Long(uid as i64));
    uid
}

/// The band the next dye click sets (left, middle, right, left...).
fn be_band(nbt: &Compound) -> Band {
    match nbt.get(&"band".into()) {
        Some(Tag::Byte(index)) => Band::from_index(*index as u8),
        _ => Band::Left,
    }
}

fn set_be_band(nbt: &mut Compound, band: Band) {
    nbt.insert("band".into(), Tag::Byte(band.index() as i8));
}

/// The dial's invert flag, under upstream's own NBT key (`invert_redstone`).
fn be_invert(nbt: &Compound) -> bool {
    matches!(nbt.get(&"invert_redstone".into()), Some(Tag::Byte(1)))
}

fn set_be_invert(nbt: &mut Compound, invert: bool) {
    nbt.insert("invert_redstone".into(), Tag::Byte(i8::from(invert)));
}

/// The entity's first tank, as the fluid declaration keeps it under `fluids`.
fn read_be_tank(nbt: &Compound) -> Tank {
    let Some(Tag::List(list)) = nbt.get(&"fluids".into()) else {
        return Tank::EMPTY;
    };
    let Some(Tag::Compound(entry)) = list.first() else {
        return Tank::EMPTY;
    };
    let fluid = match entry.get(&"Fluid".into()) {
        Some(Tag::String(fluid)) if fluid.to_string_lossy() != "minecraft:empty" => {
            fluid.to_string_lossy()
        }
        _ => return Tank::EMPTY,
    };
    let amount = match entry.get(&"Amount".into()) {
        Some(Tag::Int(amount)) => *amount,
        _ => 0,
    };
    Tank::new(&fluid, amount)
}

/// Write the first tank back in the declaration's `fluids` shape.
fn write_be_tank(nbt: &mut Compound, tank: &Tank) {
    let mut entry = Compound::new();
    entry.insert(
        "Fluid".into(),
        Tag::String(tank.fluid.as_deref().unwrap_or("minecraft:empty").into()),
    );
    entry.insert("Amount".into(), Tag::Int(tank.amount));
    nbt.insert("fluids".into(), Tag::List(vec![Tag::Compound(entry)]));
}

// ---------------------------------------------------------------------------
// The store files
// ---------------------------------------------------------------------------

fn store_path(world: &Path) -> PathBuf {
    world.join(STORE_DIR).join(STORE_FILE)
}

fn tank_path(world: &Path) -> PathBuf {
    world.join(STORE_DIR).join(TANK_FILE)
}

fn load_store(world: &Path) -> Store<StoredItem> {
    let path = store_path(world);
    let Ok(text) = fs::read_to_string(&path) else {
        return Store::new();
    };
    // A corrupt line is skipped by the decoder; its warning has no route to the player at this pin
    // (the SDK exports no logger, and a native mod may not add a crate), and the rest still loads.
    let (store, _warnings) = Store::<StoredItem>::decode(&text);
    store
}

fn load_tanks(world: &Path) -> TankStore {
    let path = tank_path(world);
    let Ok(text) = fs::read_to_string(&path) else {
        return TankStore::new();
    };
    let (tanks, _warnings) = TankStore::decode(&text);
    tanks
}

/// Write the store atomically: a `.tmp` beside it, then a rename.
fn save_store(world: &Path) {
    let text = {
        let guard = core();
        let Some(state) = guard.as_ref() else {
            return;
        };
        if !state.dirty {
            return;
        }
        state.store.encode()
    };
    if write_file(&world.join(STORE_DIR), STORE_FILE, &text) {
        let mut guard = core();
        if let Some(state) = guard.as_mut() {
            state.dirty = false;
            state.last_save = state.ticks;
        }
    }
}

/// Write the tank store atomically, like the item store.
fn save_tanks(world: &Path) {
    let text = {
        let guard = core();
        let Some(state) = guard.as_ref() else {
            return;
        };
        if !state.tanks_dirty {
            return;
        }
        state.tanks.encode()
    };
    if write_file(&world.join(STORE_DIR), TANK_FILE, &text) {
        let mut guard = core();
        if let Some(state) = guard.as_mut() {
            state.tanks_dirty = false;
        }
    }
}

/// Write both store files now if they hold unsaved changes. The world save
/// and a closing pouch menu call it, so a crash right after either cannot lose
/// what they already committed; the one-second debounce in [`server_tick`]
/// stays as the backstop for everything else.
fn flush_store() {
    let world = {
        let guard = core();
        guard.as_ref().and_then(|state| state.world.clone())
    };
    if let Some(world) = world {
        save_store(&world);
        save_tanks(&world);
    }
}

/// `<dir>/<name>` written through a temporary and a rename; whether it landed. A failed write keeps
/// the store dirty, so the next tick tries again; the SDK has no logger to tell the player with.
fn write_file(dir: &Path, name: &str, text: &str) -> bool {
    if fs::create_dir_all(dir).is_err() {
        return false;
    }
    let temporary = dir.join(format!("{name}.tmp"));
    if fs::write(&temporary, text.as_bytes()).is_err() {
        return false;
    }
    fs::rename(&temporary, dir.join(name)).is_ok()
}

/// Load the store of the open world, once per world: the open phase is not a hook at this pin, so
/// the first server tick (or the first chest tick) of a world does it, and every close phase clears
/// it so the next world loads its own.
fn ensure_world(host: &mut dyn ServerHost) {
    let loaded = {
        let guard = core();
        guard.as_ref().is_some_and(|state| state.world.is_some())
    };
    if loaded {
        return;
    }
    let dir = host.world_dir();
    let Some(dir) = dir else {
        return;
    };
    let mut guard = core();
    let state = guard.get_or_insert_with(Core::default);
    if state.world.as_deref() == Some(dir.as_path()) {
        return;
    }
    let mut store = load_store(&dir);
    // Align a store written at another size to this launch's declaration
    // (upstream `alignSize` on load: grow pads, shrink compacts).
    store.set_slots(declared_slots());
    state.store = store;
    state.tanks = load_tanks(&dir);
    state.snapshots.clear();
    state.tank_snapshots.clear();
    state.pending.clear();
    state.broken.clear();
    state.pouches.clear();
    state.dirty = false;
    state.tanks_dirty = false;
    state.ticks = 0;
    state.last_save = 0;
    state.world = Some(dir);
}

/// Forget the open world, saving it first when asked.
fn close_world(save: bool) {
    let world = {
        let guard = core();
        guard.as_ref().and_then(|state| state.world.clone())
    };
    if save && let Some(world) = world {
        save_store(&world);
        save_tanks(&world);
    }
    let mut guard = core();
    if let Some(state) = guard.as_mut() {
        state.world = None;
        state.store = Store::with_slots(declared_slots());
        state.tanks = TankStore::new();
        state.snapshots.clear();
        state.tank_snapshots.clear();
        state.pending.clear();
        state.broken.clear();
        state.pouches.clear();
        state.tank_analog.clear();
        state.chests.clear();
        state.dirty = false;
        state.tanks_dirty = false;
    }
}

// ---------------------------------------------------------------------------
// Declarations
// ---------------------------------------------------------------------------

/// Declare the chest and the tank: one block entity type each, the chest's
/// container at the size the config file on disk declares for this launch
/// (see `declared_slots_from_disk`), the tank's 16-bucket tank, and the item
/// Parts that carry a frequency to a placed block.
pub fn declare(r: &mut dyn Registrar, context: &RegistrationContext) {
    let declared = declared_slots_from_disk(context);
    DECLARED_SLOTS.store(declared, Ordering::Relaxed);
    let chest = r.block_key(BLOCK);
    let tank = r.block_key(TANK);
    let chest_kind = r
        .block_entity_type("ender_chest")
        .blocks(&["ender_chest"])
        .build();
    let tank_kind = r
        .block_entity_type("ender_tank")
        .blocks(&["ender_tank"])
        .build();
    // The same Part answers both what the game asks the *block* (whether it ticks) and what it asks
    // the *block entity type* (each server tick).
    r.block_part(chest, Chest);
    r.block_part(tank, TankPart);
    r.block_entity_part(&chest_kind, ChestEntity)
        .expect("the chest's Part attaches to the type this mod just declared");
    r.block_entity_part(&tank_kind, TankEntity)
        .expect("the tank's Part attaches to the type this mod just declared");
    r.block_container(&chest, container());
    r.block_fluids(&tank, tanks());
    let chest_item = r.item_key(ITEM);
    r.item_part(chest_item, Placed);
    let tank_item = r.item_key(TANK_ITEM);
    r.item_part(tank_item, Placed);
    let pouch_item = r.item_key(POUCH);
    r.item_part(pouch_item, Pouch);
}

/// The declared size's slots reachable from every side, shown as the vanilla
/// chest menu for that size.
fn container() -> ModContainer {
    container_for(declared_slots())
}

fn container_for(slots: usize) -> ModContainer {
    let all: Vec<usize> = (0..slots).collect();
    ModContainer {
        slots,
        faces: [
            all.clone(),
            all.clone(),
            all.clone(),
            all.clone(),
            all.clone(),
            all,
        ],
        inputs: (0..slots).collect(),
        outputs: (0..slots).collect(),
        menu: Some(menu_for(slots)),
    }
}

/// One 16-bucket tank, reachable from every side.
fn tanks() -> ModFluidTanks {
    let mut tanks = ModFluidTanks::default();
    tanks.tanks = vec![TANK_CAPACITY];
    tanks.faces = std::array::from_fn(|_| vec![0]);
    tanks.inputs = vec![0];
    tanks.outputs = vec![0];
    tanks
}

/// Register the component that carries a frequency, before content (and so the item's stack codec)
/// loads.
pub fn declare_component(types: &mut Vec<String>) {
    types.push(COMPONENT.to_owned());
}

/// The jar's `recolour_ender_chest.json` / `recolour_ender_tank.json` /
/// `recolour_ender_pouch.json` (`enderstorage:recolour_recipe`) through ee172b7's
/// `prepare_item_craft_result` hook. `inputs` is the crafting grid in row order
/// and `result` starts as the recipe output (or `None` when no recipe matched).
/// Their JSON files are not carried: a code mod's unregistered recipe serializer
/// is a load error, so the hook supplies the same result from the grid.
pub fn prepare_craft_result(
    host: &mut dyn ServerHost,
    event: &mut PrepareItemCraftResultEvent<'_>,
) {
    let cells: Vec<CraftCell> = event
        .inputs
        .iter()
        .map(|slot| {
            let Some(stack) = slot else {
                return CraftCell::Empty;
            };
            let id = stack.item().id(&*host);
            if id == ITEM || id == TANK_ITEM || id == POUCH {
                CraftCell::Ender(stack_frequency(stack).unwrap_or(Frequency::DEFAULT))
            } else if let Some(colour) = Colour::from_dye(&id) {
                CraftCell::Dye(colour)
            } else {
                CraftCell::Other
            }
        })
        .collect();
    let Some(frequency) = recolour_craft(&cells) else {
        return;
    };
    let Some(id) = event.inputs.iter().flatten().find_map(|stack| {
        let id = stack.item().id(&*host);
        (id == ITEM || id == TANK_ITEM || id == POUCH).then_some(id)
    }) else {
        return;
    };
    let Some(key) = Identifier::parse(&id)
        .ok()
        .and_then(|id| host.item_key(&id))
    else {
        return;
    };
    let Some(mut result) = ItemStack::new(key, 1) else {
        return;
    };
    if write_stack_frequency(&mut result, frequency) {
        *event.result = Some(result);
    }
}

/// `/enderstorage freq|info`.
pub fn declare_commands(commands: &mut Vec<Command>) {
    commands.push(Command::new(
        "enderstorage freq held <left:word> <middle:word> <right:word>",
    ));
    commands.push(Command::op(
        "enderstorage freq <pos:block_pos> <left:word> <middle:word> <right:word>",
        2,
    ));
    commands.push(Command::new("enderstorage info <pos:block_pos>"));
}

/// The pick-block item for the block at `event.pos` (upstream
/// `BlockEnderStorage.getCloneItemStack` → `createItem`): one of the block's
/// own item carrying its frequency, colours-only in anarchy mode
/// (`runtime::pick_block_frequency`). No block entity there keeps the game's
/// item (upstream answers empty; unreachable for this mod's blocks, which
/// always carry their entity).
fn clone_pick(
    host: &dyn Host,
    event: &CloneItemStackEvent<'_>,
    block_id: &str,
    item_id: &str,
) -> Option<ItemStack> {
    let level = host.level(event.dimension.key().id())?;
    let entity = our_entity(
        host,
        level,
        [event.pos.x, event.pos.y, event.pos.z],
        block_id,
    )?;
    let frequency = pick_block_frequency(read_frequency(&entity.data(host)?), anarchy());
    let key = Identifier::parse(item_id)
        .ok()
        .and_then(|id| host.item_key(&id))?;
    let mut stack = ItemStack::new(key, 1)?;
    write_stack_frequency(&mut stack, frequency).then_some(stack)
}

/// The chest's Part: it ticks, and each server tick merges its slots with the shared store.
pub struct Chest;

/// One chest's lid animation: vanilla's `ChestLidController` state
/// (`oOpenness` before the last tick, `openness` after it), advanced once per
/// client tick from the render frame's animation clock.
#[derive(Clone, Copy, Debug)]
struct LidAnim {
    openness: f32,
    o_openness: f32,
    tick: i64,
}

impl LidAnim {
    /// The state a chest starts at: the lid already where its open state says,
    /// so a chunk that loads with an open chest does not swing once.
    fn seeded(open: bool, tick: i64) -> Self {
        let openness = if open { 1.0 } else { 0.0 };
        Self {
            openness,
            o_openness: openness,
            tick,
        }
    }

    /// Advance to `tick` (the animation clock's whole ticks): one
    /// `ChestLidController.tickLid` step per elapsed tick toward `open`. A
    /// clock that went back (a reloaded world) re-seeds instead of running
    /// backwards.
    fn advance(&mut self, tick: i64, open: bool) {
        if tick < self.tick {
            *self = Self::seeded(open, tick);
            return;
        }
        while self.tick < tick {
            self.o_openness = self.openness;
            self.openness = crate::runtime::lid_step(self.openness, open);
            self.tick += 1;
        }
    }

    /// The frame's lid angle: the two ticks' openness interpolated by the
    /// frame's partial tick, through the vanilla cubic.
    fn angle(&self, partial: f32) -> f32 {
        crate::runtime::lid_x_rot_at(self.o_openness + (self.openness - self.o_openness) * partial)
    }
}

/// The chest lid's angle for this frame at `pos`, from the open state the block
/// carries and the frame's animation clock and partial tick. The server's
/// opener count sets the state ([`container_viewers`], as a barrel keeps its
/// `open`), and the swing is the client's own (`ChestLidController`), so it
/// advances from the animation clock, never from the server's time.
fn lid_angle(pos: [i32; 3], open: bool, animation_time: f64, partial: f32) -> f32 {
    let tick = animation_time.floor() as i64;
    let mut guard = core();
    let Some(state) = guard.as_mut() else {
        return lid_x_rot(open);
    };
    let lid = state
        .chests
        .entry(pos)
        .or_insert_with(|| LidAnim::seeded(open, tick));
    lid.advance(tick, open);
    lid.angle(partial)
}

/// The number of players with a chest's container open changed: the chest shows
/// itself open while any has it, as a barrel sets its `open` property from its
/// `ContainerOpenersCounter` (`mod_container_viewers`, counted every tick so a
/// player who leaves without closing is heard too).
pub fn container_viewers(host: &mut dyn ServerHost, event: &mod_api::ModContainerViewersEvent<'_>) {
    let open = if event.viewers > 0 { "true" } else { "false" };
    host.set_block_property(event.pos, "open", open);
}

#[mod_api::horizon_part]
impl BlockPart for Chest {
    /// A chest's inventory changed outside its tick: a player's menu or a hopper. Commit the change
    /// to the shared store **at once** and push the result into every other loaded chest of the
    /// frequency, so no sibling can hand out contents the store no longer holds between ticks.
    fn contents_changed(
        &self,
        host: &mut dyn ServerHost,
        event: &mut mod_api::ContentsChangedEvent,
    ) {
        on_contents_changed(host, event.pos);
    }

    /// Pick-block (upstream `getCloneItemStack`): the picked chest item
    /// carries this chest's frequency (colours-only in anarchy mode).
    fn clone_item_stack(
        &self,
        host: &dyn Host,
        event: &mut CloneItemStackEvent<'_>,
    ) -> Option<ItemStack> {
        clone_pick(host, event, BLOCK, ITEM)
    }
}

/// The chest's block-entity Part: a **separate type** from the block Part, because the engine
/// refuses one part type attached to a block id twice and a block-entity part registers against
/// the block it belongs to.
pub struct ChestEntity;

#[mod_api::horizon_part]
impl BlockPart for ChestEntity {}

#[mod_api::horizon_part]
impl BlockEntityPart for ChestEntity {
    /// The chest ticks on the server (`EntityBlock.getTicker`).
    fn block_entity_ticks(&self, _host: &dyn Host, event: &mut BlockEntityTicksEvent<'_>) {
        event.ticks = true;
    }

    fn block_entity_tick(&self, host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
        tick_chest(host, event);
    }

    /// What a client gets of the chest: its frequency, so the renderer can draw
    /// its bands (`BlockEntity.getUpdateTag`).
    fn block_entity_update_tag(
        &self,
        event: &mut BlockEntityUpdateTagEvent<'_>,
    ) -> Option<Compound> {
        update_tag(event)
    }

    /// The custom chest renderer (notes gap 5): the chest model with the ender
    /// chest texture, its lid turned by the `open` state, and the frequency's
    /// three wool bands across the body. Upstream draws the chest with its own
    /// renderer (a `ChestRenderer` subclass); the pin's
    /// `BlockEntityRenderer.submit` is this hook, and it is handed the block
    /// entity the server sent (its frequency lives in `entity.nbt`) and the
    /// block state (`facing`, `open`). The chest's block model is empty - a
    /// chest has always been drawn by its block entity renderer - so this Part
    /// draws the whole chest: vanilla's chest model layer, turned as the vanilla
    /// chest renderer turns it, and the bands in their wool colours.
    fn block_entity_submit(&self, host: &dyn ClientHost, event: &mut BlockEntitySubmitEvent<'_>) {
        let frequency = read_frequency(&event.entity.nbt);
        let state = host.block_state_string(event.state).unwrap_or_default();
        let render = chest_render(frequency, &state);
        let light = event.draw.light();
        event.draw.push();
        // Full bright (sky 15, block 15): the bands are a readout, so the frame's
        // light - the End's is dim - must not decide their pixel colour.
        event.draw.set_light(0xFFF0);
        // The vanilla chest renderer's frame: the model turned about the block's
        // centre by the facing's y rotation (`ChestRenderer.render`).
        event
            .draw
            .rotate_about([0.0, 1.0, 0.0], -render.facing.y_rot(), [0.5, 0.0, 0.5]);
        if let Some(mut model) = host.bake_layer("minecraft:chest#main") {
            let lid = lid_angle(
                event.pos,
                render.open,
                event.draw.animation_time(),
                event.draw.partial(),
            );
            for name in ["lid", "lock"] {
                if let Some(part) = model.get_child_mut(name) {
                    part.x_rot = lid;
                }
            }
            let _ = event
                .draw
                .model_part(&model, "entity/chest/ender", 0xFFFFFF);
        }
        // The frequency bands across the body, in their wool colours (vanilla
        // sprites are named without a namespace, as the hook's doc shows:
        // `block/stone`).
        let face = CubeFace::new("block/white_wool");
        for (band, colour) in render.bands.iter().enumerate() {
            let (from, to) = band_box(band);
            let _ = event.draw.cube(from, to, [Some(face); 6], *colour);
        }
        event.draw.set_light(light);
        event.draw.pop();
    }
}

/// The tank's renderer (notes gap 5, tank half): the frequency's three wool
/// rings around the cauldron's body and the fluid's level in its bowl, read
/// from the client copy the update tag sent. Unlike the chest's empty model,
/// the tank's block model is the cauldron template and draws itself; this adds
/// to it. Upstream's `RenderTileEnderTank` draws the tank model, its three
/// wool buttons and the synced fluid, which is the same readout.
fn submit_tank(host: &dyn ClientHost, event: &mut BlockEntitySubmitEvent<'_>) {
    let tank = read_be_tank(&event.entity.nbt);
    let render = tank_render(read_frequency(&event.entity.nbt), tank.amount);
    let invert = be_invert(&event.entity.nbt);
    let light = event.draw.light();
    event.draw.push();
    // Full bright (sky 15, block 15): the rings and the fluid are a readout,
    // so the frame's light - the End's is dim - must not decide their colour.
    event.draw.set_light(0xFFF0);
    let face = CubeFace::new("block/white_wool");
    for (band, colour) in render.bands.iter().enumerate() {
        let (from, to) = tank_band_box(band);
        // Side faces only: a ring's top face would be a solid plate over the bowl.
        let _ = event.draw.cube(
            from,
            to,
            [None, None, Some(face), Some(face), Some(face), Some(face)],
            *colour,
        );
    }
    if let Some(bounds) = tank_fluid_box(render.level)
        && let Some(fluid) = tank.fluid.as_deref()
        && let Some(key) = host.fluid_key(fluid)
    {
        let stack = FluidStack::new(key, tank.amount.unsigned_abs());
        // The sum of every face is the tank's contents; the bottom sits on the
        // bowl's floor (never drawn), and the sprite's own UV shrink ratio is
        // not asked of the host here - 0.0 draws the still fluid unshrunk
        // (recorded simplification).
        let _ = event
            .draw
            .fluid_box(&stack, bounds, FluidBoxOptions::new(false, 0.0));
    }
    // The dial (the 0.2.19 table's `not ported` row): the fixed hub and the arm
    // swung by the invert flag the update tag carries, on the cauldron's south
    // wall (the template has no facing, so the dial keeps one side - a
    // recorded simplification). The arm is drawn upright and the pose turns
    // it a quarter when inverted, as upstream's valve turns.
    let (base_from, base_to) = dial_base_box();
    let _ = event
        .draw
        .cube(base_from, base_to, [Some(face); 6], 0x303030);
    event.draw.push();
    event
        .draw
        .rotate_about([0.0, 0.0, 1.0], dial_degrees(invert), [0.5, 0.5, 1.0]);
    let (arm_from, arm_to) = dial_arm_box();
    let _ = event.draw.cube(arm_from, arm_to, [Some(face); 6], 0xFF2020);
    event.draw.pop();
    event.draw.set_light(light);
    event.draw.pop();
}

/// The tank's Part: the same, for the shared fluid.
pub struct TankPart;

#[mod_api::horizon_part]
impl BlockPart for TankPart {
    /// Pick-block (upstream `getCloneItemStack`): the picked tank item
    /// carries this tank's frequency (colours-only in anarchy mode).
    fn clone_item_stack(
        &self,
        host: &dyn Host,
        event: &mut CloneItemStackEvent<'_>,
    ) -> Option<ItemStack> {
        clone_pick(host, event, TANK, TANK_ITEM)
    }

    /// Upstream `BlockEnderStorage.hasAnalogOutputSignal`: every ender storage
    /// block feeds a comparator. This Part is only on the tank block.
    fn has_analog_output(&self, _level: &dyn LevelHost, event: &mut HasAnalogOutputEvent) {
        event.output = true;
    }

    /// Upstream `TileEnderTank.comparatorOutput`: the tank's fill as a
    /// comparator signal (`runtime::tank_comparator`). A `LevelHost` cannot
    /// read the block entity, so the tank's tick publishes its value by
    /// position and this reads that map.
    fn analog_output(&self, _level: &dyn LevelHost, event: &mut AnalogOutputEvent) {
        let pos = [event.pos.x, event.pos.y, event.pos.z];
        let dimension = event.dimension.key().id().to_owned();
        event.output = core()
            .as_ref()
            .and_then(|state| state.tank_analog.get(&(dimension, pos)).copied())
            .unwrap_or(0);
    }
}

/// The tank's block-entity Part, separate from its block Part for the same reason.
pub struct TankEntity;

#[mod_api::horizon_part]
impl BlockPart for TankEntity {}

#[mod_api::horizon_part]
impl BlockEntityPart for TankEntity {
    fn block_entity_ticks(&self, _host: &dyn Host, event: &mut BlockEntityTicksEvent<'_>) {
        event.ticks = true;
    }

    fn block_entity_tick(&self, host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
        tick_tank(host, event);
    }

    /// What a client gets of the tank: its frequency and its tank, so the
    /// renderer draws the right rings and fluid level (`BlockEntity.getUpdateTag`).
    fn block_entity_update_tag(
        &self,
        event: &mut BlockEntityUpdateTagEvent<'_>,
    ) -> Option<Compound> {
        update_tank_tag(event)
    }

    /// The custom tank renderer: the frequency's wool rings and the fluid level,
    /// drawn over the cauldron template the block model already draws.
    fn block_entity_submit(&self, host: &dyn ClientHost, event: &mut BlockEntitySubmitEvent<'_>) {
        submit_tank(host, event);
    }
}

/// The pouch's item Part: upstream `ItemEnderPouch.use` (open its frequency's
/// inventory, unless sneaking) and `onItemUseFirst` (sneak-use on an ender
/// chest binds the pouch to that chest's frequency; in anarchy mode another
/// player's owner is stripped first, `runtime::pouch_bind_frequency`).
pub struct Pouch;

#[mod_api::horizon_part]
impl mod_api::ItemPart for Pouch {
    fn use_item(
        &self,
        host: HostSide,
        event: &mut mod_api::UseItemEvent<'_>,
    ) -> Option<InteractionResult> {
        let HostSide::Server(server) = host else {
            return None;
        };
        let player = server.player(event.player)?;
        if player.is_secondary_use_active(&*server).unwrap_or(false) {
            return None;
        }
        ensure_world(server);
        let frequency = stack_frequency(event.stack).unwrap_or(Frequency::DEFAULT);
        let slots = {
            let guard = core();
            guard
                .as_ref()
                .map(|state| state.store.slots(frequency))
                .unwrap_or_default()
        };
        let items = stacks(&*server, &slots);
        let window = server
            .open_menu(
                event.player,
                u8::try_from(menu_rows(declared_slots())).unwrap_or(3),
                Text::literal(pouch_menu_title(frequency)),
                items,
                MenuReplace::CloseFirst,
            )
            .ok()
            .flatten()?;
        let mut guard = core();
        if let Some(state) = guard.as_mut() {
            state.pouches.insert(
                (event.player, window),
                PouchMenu {
                    frequency,
                    snapshot: slots,
                },
            );
        }
        Some(InteractionResult::Consume)
    }

    fn on_item_use_first(
        &self,
        host: &mut dyn ServerHost,
        event: &mut mod_api::OnItemUseFirstEvent<'_>,
    ) -> Option<InteractionResult> {
        let player = host.player(event.click.player)?;
        if !player.is_secondary_use_active(&*host).unwrap_or(false) {
            return None;
        }
        let level = host.level(host.dimension())?;
        let pos = event.click.pos;
        let here = level
            .block_state(&*host, pos)
            .and_then(|state| block_kind(&*host, state));
        if here != Some(Kind::Chest) {
            return None;
        }
        let entity = our_entity(&*host, level, pos, BLOCK)?;
        let data = entity.data(&*host)?;
        let frequency = pouch_bind_frequency(read_frequency(&data), anarchy(), event.click.player);
        let (slot, mut stack) = holding_stack(host, player, POUCH)?;
        if !write_stack_frequency(&mut stack, frequency) {
            return None;
        }
        player.set_inventory_slot(host, slot, Some(stack)).ok()?;
        Some(InteractionResult::Success)
    }
}

/// The chest's and the tank's item Part: a placed block takes the item's frequency.
pub struct Placed;

#[mod_api::horizon_part]
impl mod_api::ItemPart for Placed {
    fn on_block_placed_by(
        &self,
        host: &mut dyn ServerHost,
        event: &mut mod_api::OnBlockPlacedByEvent<'_>,
    ) {
        block_placed(host, event);
    }
}

// ---------------------------------------------------------------------------
// The pouch menu: open on use, clicks executed by the mod
// ---------------------------------------------------------------------------

/// The shape of a stack for the click plan (`runtime::pouch_click`).
fn shape_of(host: &dyn Host, stack: &Option<ItemStack>) -> Option<StackShape> {
    stack.as_ref().map(|stack| StackShape {
        item: stack.item().id(host),
        count: stack.count(),
    })
}

/// Move up to `amount` of the source's resource from `from` to `to`, inside
/// `tx`; how much moved. What does not fit goes back to the source.
fn move_between(
    host: &mut dyn ServerHost,
    tx: &Transaction,
    from: &ItemPlace,
    to: &ItemPlace,
    amount: u32,
) -> u32 {
    if amount == 0 {
        return 0;
    }
    let Some(resource) = from.resource(host) else {
        return 0;
    };
    let got = from.extract(host, tx, &resource, amount);
    if got == 0 {
        return 0;
    }
    let went = to.insert(host, tx, &resource, got);
    if went < got {
        let _ = from.insert(host, tx, &resource, got - went);
    }
    went
}

/// Exchange two places' stacks inside `tx`; how much of the second place's
/// stack landed in the first.
fn swap_between(
    host: &mut dyn ServerHost,
    tx: &Transaction,
    first: &ItemPlace,
    second: &ItemPlace,
) -> u32 {
    let Some(second_resource) = second.resource(host) else {
        // The second place is empty: this is a plain move of what it faces.
        return move_between(host, tx, first, second, u32::MAX);
    };
    let from_second = second.extract(host, tx, &second_resource, u32::MAX);
    if from_second == 0 {
        return 0;
    }
    let first_resource = first.resource(host);
    let from_first = match &first_resource {
        Some(resource) => first.extract(host, tx, resource, u32::MAX),
        None => 0,
    };
    let mut back = 0;
    if let Some(resource) = &first_resource {
        back = second.insert(host, tx, resource, from_first);
    }
    let into_first = first.insert(host, tx, &second_resource, from_second);
    if back < from_first
        && let Some(resource) = &first_resource
    {
        let _ = first.insert(host, tx, resource, from_first - back);
    }
    into_first
}

/// Run one pouch-menu move in a transaction; whether anything moved.
fn run_move(
    host: &mut dyn ServerHost,
    f: impl FnOnce(&mut dyn ServerHost, &Transaction) -> u32,
) -> bool {
    host.transaction(|host, tx| Ok::<u32, ()>(f(host, tx)))
        .is_ok_and(|amount| amount > 0)
}

/// Commit an open pouch menu's slots to its frequency's store (the same
/// per-slot delta merge a chest tick uses), then publish the store into the
/// loaded chests of the frequency, so a deposit made through the pouch reads
/// back in a chest at once.
fn commit_pouch_menu(host: &mut dyn ServerHost, uuid: u128, window: i32) {
    let record = {
        let guard = core();
        guard
            .as_ref()
            .and_then(|state| state.pouches.get(&(uuid, window)).cloned())
    };
    let Some(record) = record else {
        return;
    };
    let Some(menu) = host.menu(uuid, window) else {
        return;
    };
    let items: Vec<Option<ItemStack>> = (0..declared_slots())
        .map(|slot| menu.slot(&*host, slot).flatten())
        .collect();
    let current = stored_slots(&*host, &items);
    {
        let mut guard = core();
        let Some(state) = guard.as_mut() else {
            return;
        };
        if commit(
            &current,
            Some(&record.snapshot),
            &mut state.store,
            record.frequency,
        ) {
            state.dirty = true;
        }
        let stored = state.store.slots(record.frequency);
        if let Some(open) = state.pouches.get_mut(&(uuid, window)) {
            open.snapshot = stored;
        }
    }
    publish_store(host, record.frequency, None);
}

/// A click in a pouch menu (`menu_clicked` moves nothing itself): execute the
/// vanilla click between the menu's slots, the player's inventory slots and
/// the cursor, then commit the touched menu to the frequency store. Clicks in
/// any other menu, and quick-craft drags, do nothing (recorded gap).
pub fn on_menu_clicked(host: &mut dyn ServerHost, event: &mut MenuClickedEvent) {
    let uuid = event.uuid;
    let window = event.window;
    let record = {
        let guard = core();
        guard
            .as_ref()
            .and_then(|state| state.pouches.get(&(uuid, window)).cloned())
    };
    let Some(record) = record else {
        return;
    };
    let _ = record;
    let Some(menu) = host.menu(uuid, window) else {
        return;
    };
    let cursor_place = menu.cursor();
    let carried = menu.carried(&*host).flatten();
    // A click outside the menu throws part of the cursor into the world.
    if event.slot < 0 {
        if event.mode == 0
            && let Some(stack) = carried.clone()
        {
            let amount = outside_throw_amount(stack.count(), event.button == 1);
            throw_amount(host, uuid, &cursor_place, &stack, amount);
        }
        return;
    }
    let Ok(slot_idx) = usize::try_from(event.slot) else {
        return;
    };
    let in_menu = matches!(
        menu.slot_backing(&*host, slot_idx),
        Some(MenuSlotBacking::Native(index)) if index < declared_slots()
    );
    let in_player = matches!(
        menu.slot_backing(&*host, slot_idx),
        Some(MenuSlotBacking::Player(_))
    );
    if !in_menu && !in_player {
        return;
    }
    let slot_place = ItemPlace::MenuSlot {
        menu,
        slot: slot_idx,
    };
    let slot_stack = menu.slot(&*host, slot_idx).flatten();
    let slot_shape = shape_of(&*host, &slot_stack);
    let cursor_shape = shape_of(&*host, &carried);
    let max_stack = match (&slot_stack, &carried) {
        (Some(stack), _) => host.max_stack_size(stack.item()).unwrap_or(64),
        (None, Some(stack)) => host.max_stack_size(stack.item()).unwrap_or(64),
        (None, None) => 64,
    };
    let creative = host
        .player(uuid)
        .and_then(|player| player.is_creative(&*host))
        .unwrap_or(false);
    let plan = pouch_click(
        slot_shape.as_ref(),
        cursor_shape.as_ref(),
        event.button == 1,
        event.mode,
        creative,
        max_stack,
    );
    let mut touched_menu = false;
    match plan {
        PouchMove::Nothing => {}
        PouchMove::Take { amount } => {
            touched_menu = in_menu;
            let _ = run_move(host, |host, tx| {
                move_between(host, tx, &slot_place, &cursor_place, amount)
            });
        }
        PouchMove::Place { amount } => {
            touched_menu = in_menu;
            let _ = run_move(host, |host, tx| {
                move_between(host, tx, &cursor_place, &slot_place, amount)
            });
        }
        PouchMove::Swap => {
            touched_menu = in_menu;
            if event.mode == 2 {
                // Number-key swap with the hotbar slot (or off hand) named by
                // the button.
                if let Ok(wanted) = usize::try_from(event.button)
                    && let Some(other) = player_slot_place(&*host, menu, wanted)
                {
                    touched_menu = in_menu || slot_is_menu_place(&*host, menu, &other);
                    let _ = run_move(host, |host, tx| swap_between(host, tx, &slot_place, &other));
                }
            } else {
                let _ = run_move(host, |host, tx| {
                    swap_between(host, tx, &cursor_place, &slot_place)
                });
            }
        }
        PouchMove::QuickMove => {
            touched_menu = true;
            if in_menu {
                quick_move_to_player(host, menu, slot_idx, &slot_place, max_stack);
            } else {
                quick_move_to_menu(host, menu, slot_idx, &slot_place, max_stack);
            }
        }
        PouchMove::Throw { amount } => {
            if let Some(stack) = slot_stack.clone() {
                touched_menu = in_menu;
                throw_amount(host, uuid, &slot_place, &stack, amount);
                if in_menu {
                    // The menu slot changed through its place; refresh it from
                    // the commit below by re-reading the menu's slots.
                }
            }
        }
        PouchMove::Clone { amount } => {
            if let Some(stack) = slot_stack.clone() {
                let resource = ItemResource::of(&stack);
                let _ = run_move(host, |host, tx| {
                    cursor_place.insert(host, tx, &resource, amount)
                });
            }
        }
        PouchMove::Gather => {
            touched_menu = in_menu;
            gather_to_cursor(host, menu, &carried, &slot_stack, max_stack);
        }
    }
    if touched_menu {
        commit_pouch_menu(host, uuid, window);
    }
}

/// The menu-slot index whose backing is the player's inventory slot `wanted`.
fn player_slot_place(host: &dyn Host, menu: MenuRef, wanted: usize) -> Option<ItemPlace> {
    for slot in 0..declared_slots() + 36 {
        if matches!(
            menu.slot_backing(host, slot),
            Some(MenuSlotBacking::Player(index)) if index == wanted
        ) {
            return Some(ItemPlace::MenuSlot { menu, slot });
        }
    }
    None
}

/// Whether `place` is one of the menu's own slots.
fn slot_is_menu_place(host: &dyn Host, menu: MenuRef, place: &ItemPlace) -> bool {
    if let ItemPlace::MenuSlot {
        menu: placed_menu,
        slot,
    } = place
    {
        return *placed_menu == menu
            && matches!(
                menu.slot_backing(host, *slot),
                Some(MenuSlotBacking::Native(index)) if index < declared_slots()
            );
    }
    false
}

/// Quick-move targets for a stack of `item` moving into `range`: matching
/// stacks first (up to their room), then the first empty slot. `shapes` are
/// the slots' current shapes, in the same order.
fn quick_targets(
    item: &str,
    count: u32,
    max_stack: u32,
    range: std::ops::Range<usize>,
    shapes: &[Option<StackShape>],
) -> Vec<(usize, u32)> {
    let mut left = count;
    let mut targets = Vec::new();
    for index in range.clone() {
        if left == 0 {
            break;
        }
        if let Some(shape) = &shapes[index]
            && shape.item == item
        {
            let room = max_stack.saturating_sub(shape.count).min(left);
            if room > 0 {
                targets.push((index, room));
                left -= room;
            }
        }
    }
    if left > 0 {
        for index in range {
            if shapes[index].is_none() {
                targets.push((index, left.min(max_stack)));
                break;
            }
        }
    }
    targets
}

/// Shift-click on a menu slot: its stack moves into the player's inventory.
fn quick_move_to_player(
    host: &mut dyn ServerHost,
    menu: MenuRef,
    slot_idx: usize,
    slot_place: &ItemPlace,
    max_stack: u32,
) {
    let Some(stack) = slot_place.stack(&mut *host) else {
        return;
    };
    let item = stack.item().id(&*host);
    let shapes: Vec<Option<StackShape>> = (0..declared_slots() + 36)
        .map(|slot| shape_of(&*host, &menu.slot(&*host, slot).flatten()))
        .collect();
    let targets = quick_targets(
        &item,
        stack.count(),
        max_stack,
        declared_slots()..declared_slots() + 36,
        &shapes,
    );
    for (index, amount) in targets {
        let target = ItemPlace::MenuSlot { menu, slot: index };
        let _ = run_move(host, |host, tx| {
            move_between(host, tx, slot_place, &target, amount)
        });
        if slot_place.stack(&mut *host).is_none() {
            break;
        }
    }
    let _ = slot_idx;
}

/// Shift-click on an inventory slot: its stack deposits into the menu (and
/// from there into the frequency's store, by the caller's commit).
fn quick_move_to_menu(
    host: &mut dyn ServerHost,
    menu: MenuRef,
    _slot_idx: usize,
    slot_place: &ItemPlace,
    max_stack: u32,
) {
    let Some(stack) = slot_place.stack(&mut *host) else {
        return;
    };
    let item = stack.item().id(&*host);
    let shapes: Vec<Option<StackShape>> = (0..declared_slots() + 36)
        .map(|slot| shape_of(&*host, &menu.slot(&*host, slot).flatten()))
        .collect();
    let targets = quick_targets(
        &item,
        stack.count(),
        max_stack,
        0..declared_slots(),
        &shapes,
    );
    for (index, amount) in targets {
        let target = ItemPlace::MenuSlot { menu, slot: index };
        let _ = run_move(host, |host, tx| {
            move_between(host, tx, slot_place, &target, amount)
        });
        if slot_place.stack(&mut *host).is_none() {
            break;
        }
    }
}

/// Double-click gather: matching stacks from the whole menu move onto the
/// cursor, in menu order, up to its room.
fn gather_to_cursor(
    host: &mut dyn ServerHost,
    menu: MenuRef,
    carried: &Option<ItemStack>,
    slot_stack: &Option<ItemStack>,
    max_stack: u32,
) {
    let Some(reference) = carried.as_ref().or(slot_stack.as_ref()) else {
        return;
    };
    let item = reference.item().id(&*host);
    let room = max_stack.saturating_sub(carried.as_ref().map_or(0, ItemStack::count));
    let shapes: Vec<Option<StackShape>> = (0..declared_slots() + 36)
        .map(|slot| shape_of(&*host, &menu.slot(&*host, slot).flatten()))
        .collect();
    let cursor_place = menu.cursor();
    for (index, amount) in gather_amounts(&item, room, &shapes).into_iter().enumerate() {
        if amount == 0 {
            continue;
        }
        let source = ItemPlace::MenuSlot { menu, slot: index };
        let _ = run_move(host, |host, tx| {
            move_between(host, tx, &source, &cursor_place, amount)
        });
    }
}

/// Take `amount` of `stack` out of `place` and throw it from the player's
/// eyes; a refused toss puts it back. The caller commits the menu afterwards
/// when the slot was one of its own.
fn throw_amount(
    host: &mut dyn ServerHost,
    uuid: u128,
    place: &ItemPlace,
    stack: &ItemStack,
    amount: u32,
) {
    if amount == 0 {
        return;
    }
    let Some(player) = host.player(uuid) else {
        return;
    };
    let mut thrown = stack.clone();
    if thrown.set_count(amount).is_err() {
        return;
    }
    let resource = ItemResource::of(stack);
    let taken = host.transaction(|host, tx| {
        if place.extract(host, tx, &resource, amount) == amount {
            Ok::<(), ()>(())
        } else {
            Err(())
        }
    });
    if taken.is_err() {
        return;
    }
    if !matches!(player.drop_stack(host, thrown.clone(), true), Ok(None)) {
        let _ = host.transaction(|host, tx| {
            if place.insert(host, tx, &resource, amount) == amount {
                Ok::<(), ()>(())
            } else {
                Err(())
            }
        });
    }
}

/// The pouch menu closed: forget its window so a later menu that reuses the
/// id is not mistaken for it, and write the store, so the menu's last clicks
/// are on the disk at once instead of at the next debounce.
pub fn on_menu_closed(_host: &mut dyn ServerHost, event: &mut MenuClosedEvent) {
    let closed = {
        let mut guard = core();
        guard
            .as_mut()
            .and_then(|state| state.pouches.remove(&(event.uuid, event.window)))
    };
    if closed.is_some() {
        flush_store();
    }
}

// ---------------------------------------------------------------------------
// One server tick of a chest or a tank
// ---------------------------------------------------------------------------

/// One server tick of a chest: apply a queued frequency, then merge its slots with the store.
fn tick_chest(host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
    ensure_world(host);
    let pos = event.pos;
    let dimension = host.dimension().to_owned();
    let mut frequency = be_frequency(&mut event.entity.nbt);
    let uid = be_uid(&mut event.entity.nbt);
    let current = stored_slots(&*host, &event.entity.items);
    let mut out = current.clone();
    let mut resync = false;
    {
        let mut guard = core();
        let state = guard.get_or_insert_with(Core::default);
        if let Some(index) = state
            .pending
            .iter()
            .position(|(dim, at, _)| dim == &dimension && *at == pos)
        {
            let (_, _, wanted) = state.pending.remove(index);
            if wanted != frequency {
                let snapshot = state.snapshots.get(&uid).cloned();
                let (items, changed) = switch(
                    &current,
                    snapshot.as_deref(),
                    &mut state.store,
                    frequency,
                    wanted,
                );
                if changed {
                    state.dirty = true;
                }
                state.snapshots.insert(uid, items.clone());
                out = items;
                set_be_frequency(&mut event.entity.nbt, wanted);
                frequency = wanted;
                // The renderer reads the frequency from the client's copy, and a
                // block entity write alone sends nothing: re-send the block and
                // its update tag, as `Level.sendBlockUpdated` does.
                resync = true;
            }
        }
        register_mirror(state, frequency, uid, &dimension, pos);
        let snapshot = state.snapshots.get(&uid).cloned();
        let synced = sync(&out, snapshot.as_deref(), &mut state.store, frequency);
        if synced.store_changed {
            state.dirty = true;
        }
        state.snapshots.insert(uid, synced.items.clone());
        out = synced.items;
    }
    if out != current {
        event.entity.items = stacks(&*host, &out);
    }
    if resync {
        host.block_entity_sync(pos);
    }
}

/// One tick of a tank: a queued frequency first, then the fluid merge with the shared tank store
/// (the declaration keeps the tank in the entity's `fluids`).
fn tick_tank(host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
    ensure_world(host);
    let pos = event.pos;
    let dimension = host.dimension().to_owned();
    let mut frequency = be_frequency(&mut event.entity.nbt);
    let uid = be_uid(&mut event.entity.nbt);
    // What the entity holds before this tick. It is the value the next tick reads, so the
    // snapshot kept below is only honest once the entity takes the merged tank.
    let held = read_be_tank(&event.entity.nbt);
    let mut current = held.clone();
    let mut switched: Option<Tank> = None;
    // What the tank holds once this tick is done (the merge, then any eject):
    // the value a comparator beside it must read.
    let mut displayed;
    let resync;
    {
        let mut guard = core();
        let state = guard.get_or_insert_with(Core::default);
        if let Some(index) = state
            .pending
            .iter()
            .position(|(dim, at, _)| dim == &dimension && *at == pos)
        {
            let (_, _, wanted) = state.pending.remove(index);
            if wanted != frequency {
                let snapshot = state.tank_snapshots.get(&uid).cloned();
                let (tank, changed) = switch_tank(
                    &current,
                    snapshot.as_ref(),
                    &mut state.tanks,
                    frequency,
                    wanted,
                );
                if changed {
                    state.tanks_dirty = true;
                }
                current = tank.clone();
                switched = Some(tank);
                set_be_frequency(&mut event.entity.nbt, wanted);
                frequency = wanted;
            }
        }
        // The switched tank belongs to the new frequency and is not merged against the old
        // frequency's snapshot; it is shown as it stands.
        let snapshot = switched.as_ref().or_else(|| state.tank_snapshots.get(&uid));
        let synced = sync_tank(&current, snapshot, &mut state.tanks, frequency);
        if synced.store_changed {
            state.tanks_dirty = true;
        }
        let written = tank_write(&held, synced.tank);
        if written.write {
            write_be_tank(&mut event.entity.nbt, &written.tank);
        }
        // The client copy holds the last tag sent: re-send the block when the
        // switch or the merge changed what it should draw (the rings follow the
        // frequency, the level the fluid). The first tick after a chunk load has
        // no previous snapshot and needs no resend - the chunk send carried it.
        let changed = switched.is_some()
            || state
                .tank_snapshots
                .get(&uid)
                .is_some_and(|old| *old != written.tank);
        state.tank_snapshots.insert(uid, written.tank.clone());
        displayed = written.tank;
        resync = changed;
    }
    if resync {
        host.block_entity_sync(pos);
    }
    // Redstone control (upstream `PressureState` + `ejectLiquid`): the tank is
    // pressed while its neighbour signal is non-zero (the dial inverts that),
    // and a pressed tank pushes up to 100 mB per tick from the shared tank
    // into every adjacent fluid handler.
    let invert = be_invert(&event.entity.nbt);
    if let Some(level) = host.level(host.dimension()) {
        let signal = level.best_neighbor_signal(&*host, pos).unwrap_or(0);
        if tank_pressure(signal, invert) && eject_to_neighbours(host, level, pos, frequency) {
            let tank = {
                let mut guard = core();
                match guard.as_mut() {
                    Some(state) => {
                        let tank = state.tanks.tank(frequency);
                        // The entity now holds the store's tank, so its snapshot must be
                        // the same value: a stale snapshot would read the eject as a local
                        // change and subtract it from the store a second time.
                        state.tank_snapshots.insert(uid, tank.clone());
                        tank
                    }
                    None => Tank::EMPTY,
                }
            };
            write_be_tank(&mut event.entity.nbt, &tank);
            displayed = tank;
        }
        publish_tank_analog(host, pos, &displayed);
    }
}

/// Keep a comparator beside the tank current: a `LevelHost` cannot read the
/// block entity, so the tank's tick records the analog value by position in
/// `Core.tank_analog` and, when it changes, tells the neighbours with
/// `OutputSignal` (`Level.updateNeighbourForOutputSignal`, as vanilla's
/// container does when its contents change).
fn publish_tank_analog(host: &mut dyn ServerHost, pos: [i32; 3], tank: &Tank) {
    let value = tank_comparator(tank);
    let dimension = host.dimension().to_owned();
    let changed = {
        let mut guard = core();
        let state = guard.get_or_insert_with(Core::default);
        state.tank_analog.insert((dimension, pos), value) != Some(value)
    };
    if !changed {
        return;
    }
    let Some(level) = host.level(host.dimension()) else {
        return;
    };
    let Some(state) = level.block_state(&*host, pos) else {
        return;
    };
    let _ = level.update_neighbors(host, pos, state, NeighbourUpdate::OutputSignal);
}

/// Push up to 100 mB of the frequency's fluid into every adjacent fluid
/// handler (upstream `ejectLiquid`: per direction, drain 100 mB from the
/// shared storage, fill the neighbour and keep what it filled). Answers
/// whether any fluid left.
fn eject_to_neighbours(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    frequency: Frequency,
) -> bool {
    let mut moved = false;
    for direction in mod_api::Direction::ALL {
        let [dx, dy, dz] = direction.normal();
        let target = [pos[0] + dx, pos[1] + dy, pos[2] + dz];
        let Some(fluid) = core()
            .as_ref()
            .and_then(|state| state.tanks.tank(frequency).fluid)
        else {
            return moved;
        };
        let Some(key) = host.fluid_key(&fluid) else {
            continue;
        };
        let resource = FluidResource::of(&FluidStack::new(key, 1));
        let accepted = host
            .transaction(|host, tx| {
                let side = Some(direction.opposite());
                let Some(tanks) = level.capability(host, &FLUIDS, target, side) else {
                    return Ok::<u32, ()>(0);
                };
                let room = tanks
                    .capacity(host, 0, &resource)
                    .saturating_sub(tanks.amount(host, 0));
                let room = i32::try_from(room).unwrap_or(i32::MAX);
                let want = {
                    let guard = core();
                    let tank = guard
                        .as_ref()
                        .map_or(Tank::EMPTY, |s| s.tanks.tank(frequency));
                    eject_amount(&tank, room)
                };
                Ok(tanks.insert(host, tx, 0, &resource, u32::try_from(want).unwrap_or(0)))
            })
            .unwrap_or(0);
        if accepted > 0 {
            let mut guard = core();
            if let Some(state) = guard.as_mut() {
                let mut tank = state.tanks.tank(frequency);
                tank.take(i32::try_from(accepted).unwrap_or(i32::MAX));
                state.tanks.set(frequency, tank);
                state.tanks_dirty = true;
            }
            moved = true;
        }
    }
    moved
}

// ---------------------------------------------------------------------------
// The world's lifecycle and the server tick
// ---------------------------------------------------------------------------

/// The world closed: save the store, then forget it.
pub fn world_lifecycle(host: &mut dyn ServerHost, event: &mut WorldLifecycleEvent<'_>) {
    match event.phase {
        WorldPhase::WorldCloseFinal | WorldPhase::WorldCloseFailed => close_world(true),
        WorldPhase::WorldOpenFailed => close_world(false),
        // `WorldPhase` is non-exhaustive: an open phase this pin adds later needs no handling, as
        // `ensure_world` loads lazily.
        _ => {
            let _ = host;
        }
    }
}

/// End of a running tick: load the world on the first tick, then debounce the store writes.
pub fn server_tick(host: &mut dyn ServerHost, event: &mut ServerTickEvent<'_>) {
    let ServerTickPhase::ServerTickEnd { world_running } = event.phase else {
        return;
    };
    if !world_running {
        return;
    }
    ensure_world(host);
    let (due, world) = {
        let mut guard = core();
        let state = guard.get_or_insert_with(Core::default);
        state.ticks += 1;
        let due = (state.dirty || state.tanks_dirty)
            && state.ticks.saturating_sub(state.last_save) >= SAVE_INTERVAL_TICKS;
        (due, state.world.clone())
    };
    if due && let Some(world) = world {
        save_store(&world);
        save_tanks(&world);
        let mut guard = core();
        if let Some(state) = guard.as_mut() {
            state.last_save = state.ticks;
        }
    }
}

/// The server is stopping: flush the store.
pub fn server_stopping(_host: &mut dyn ServerHost, _event: &mut mod_api::ServerStoppingEvent) {
    close_world(true);
}

/// The world finished a save: write the store beside it, so a crash after the
/// save cannot lose what the world already has.
pub fn world_saved(_host: &mut dyn ServerHost, _event: &mut mod_api::WorldSavedEvent) {
    flush_store();
}

// ---------------------------------------------------------------------------
// The blocks
// ---------------------------------------------------------------------------

/// Which of the mod's two blocks a state is.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Kind {
    Chest,
    Tank,
}

fn block_kind(host: &dyn Host, state: BlockState) -> Option<Kind> {
    let block = state.block();
    if host.block_key(BLOCK) == Some(block) {
        Some(Kind::Chest)
    } else if host.block_key(TANK) == Some(block) {
        Some(Kind::Tank)
    } else {
        None
    }
}

/// The mod block entity at `pos`, when the block there is this mod's block.
fn our_entity(
    host: &dyn Host,
    level: LevelRef,
    pos: [i32; 3],
    block: &str,
) -> Option<BlockEntityRef> {
    let key = host.block_key(block)?;
    if level.block(host, pos) != Some(key) {
        return None;
    }
    host.block_entity(level, pos)
}

/// Commit a chest's or a tank's last changes to the store, empty its slots (so a break never spills
/// a second copy of what the store keeps), and remember its frequency for the item drop.
fn commit_and_empty(host: &mut dyn ServerHost, dimension: &str, pos: [i32; 3], kind: Kind) {
    let Some(level) = host.level(host.dimension()) else {
        return;
    };
    let block = match kind {
        Kind::Chest => BLOCK,
        Kind::Tank => TANK,
    };
    let Some(entity) = our_entity(&*host, level, pos, block) else {
        return;
    };
    let Some(mut nbt) = entity.data(&*host) else {
        return;
    };
    let frequency = read_frequency(&nbt);
    let uid = be_uid(&mut nbt);
    let mut guard = core();
    let state = guard.get_or_insert_with(Core::default);
    match kind {
        Kind::Tank => {
            let tank = read_be_tank(&nbt);
            let snapshot = state.tank_snapshots.get(&uid).cloned();
            if commit_tank(&tank, snapshot.as_ref(), &mut state.tanks, frequency) {
                state.tanks_dirty = true;
            }
            state.tank_snapshots.remove(&uid);
        }
        Kind::Chest => {
            let items = read_slots(&*host, entity);
            let current = stored_slots(&*host, &items);
            let snapshot = state.snapshots.get(&uid).cloned();
            if commit(&current, snapshot.as_deref(), &mut state.store, frequency) {
                state.dirty = true;
            }
            state.snapshots.remove(&uid);
        }
    }
    state.broken.insert((dimension.to_owned(), pos), frequency);
    if state.broken.len() > 64 {
        state.broken.clear();
    }
    drop(guard);
    // Empty the block entity before it goes: the store already keeps everything, so a slot left
    // filled would be a second copy of it. The tank's fluid lives in its saved compound, the
    // chest's items in the entity's slots (the SDK keeps the two apart).
    match kind {
        Kind::Tank => {
            let mut patch = Compound::new();
            write_be_tank(&mut patch, &Tank::EMPTY);
            let _ = entity.merge_data(host, patch);
        }
        Kind::Chest => {
            let _ = host.transaction(|host, tx| {
                for slot in 0..declared_slots() {
                    let _ = entity.set_item_slot(host, tx, slot as u32, None);
                }
                Ok::<(), ()>(())
            });
        }
    }
}

/// A chest's slots as the game holds them.
fn read_slots(host: &dyn Host, entity: BlockEntityRef) -> Vec<Option<ItemStack>> {
    (0..declared_slots())
        .map(|slot| entity.item_slot(host, slot as u32).unwrap_or_default())
        .collect()
}

/// A player broke a chest or a tank: commit, empty, and keep the frequency for the drop.
pub fn break_block(host: &mut dyn ServerHost, event: &mut mod_api::BreakBlockEvent<'_>) -> Flow {
    if !event.cancelled
        && let Some(kind) = block_kind(&*host, event.state)
    {
        let dimension = host.dimension().to_owned();
        commit_and_empty(host, &dimension, event.pos, kind);
    }
    Flow::Continue
}

/// An explosion about to break chests or tanks: same commit and empty, so the store keeps the
/// contents and each block drops its frequency.
pub fn explosion_detonate(
    host: &mut dyn ServerHost,
    event: &mut mod_api::ExplosionDetonateEvent<'_>,
) {
    let dimension = event.dimension.to_owned();
    let Some(level) = host.level(host.dimension()) else {
        return;
    };
    let found: Vec<([i32; 3], Kind)> = event
        .blocks
        .iter()
        .filter_map(|pos| {
            let state = level.block_state(&*host, *pos)?;
            block_kind(&*host, state).map(|kind| (*pos, kind))
        })
        .collect();
    for (pos, kind) in found {
        commit_and_empty(host, &dimension, pos, kind);
    }
}

/// The broken chest's or tank's item drop carries its frequency.
pub fn loot_drops(host: &mut dyn ServerHost, event: &mut mod_api::LootDropsEvent<'_>) {
    let Some((pos, state)) = event.context.block else {
        return;
    };
    let Some(kind) = block_kind(&*host, state) else {
        return;
    };
    let dimension = event.context.dimension.to_owned();
    let block_id = match kind {
        Kind::Chest => BLOCK,
        Kind::Tank => TANK,
    };
    let item_id = match kind {
        Kind::Chest => ITEM,
        Kind::Tank => TANK_ITEM,
    };
    let frequency = {
        let mut guard = core();
        guard
            .get_or_insert_with(Core::default)
            .broken
            .remove(&(dimension, pos))
    }
    .or_else(|| {
        let level = host.level(host.dimension())?;
        let entity = our_entity(&*host, level, pos, block_id)?;
        Some(read_frequency(&entity.data(&*host)?))
    });
    let Some(frequency) = frequency else {
        return;
    };
    // Anarchy mode (upstream `createItem`/`getDrops`): the item carries the
    // colours only, and an owned frequency drops one personal item beside it.
    let (frequency, drop_personal) = broken_drop_frequency(frequency, anarchy());
    let Some(key) = Identifier::parse(item_id)
        .ok()
        .and_then(|id| host.item_key(&id))
    else {
        return;
    };
    let mut stack = ItemStack::of(key);
    if !write_stack_frequency(&mut stack, frequency) {
        return;
    }
    // The content's loot table drops the bare item on a build where it loads; replacing that drop
    // rather than adding to it keeps one chest per broken block.
    let name = stack.item().id(&*host);
    event.drops.retain(|drop| drop.item().id(&*host) != name);
    event.drops.push(stack);
    let personal_id = personal_item_id(host);
    if drop_personal
        && let Some(key) = Identifier::parse(&personal_id)
            .ok()
            .and_then(|id| host.item_key(&id))
        && let Some(personal) = ItemStack::new(key, 1)
    {
        event.drops.push(personal);
    }
}

/// A chest or tank placed from an item takes that item's frequency; the block entity's first tick
/// applies it.
pub fn block_placed(host: &mut dyn ServerHost, event: &mut mod_api::OnBlockPlacedByEvent<'_>) {
    if block_kind(&*host, event.state).is_none() {
        return;
    }
    let Some(frequency) = stack_frequency(event.stack) else {
        return;
    };
    queue_frequency(host, event.pos, frequency);
}

/// Queue a frequency for the block at `pos` (placement, or a command).
fn queue_frequency(host: &mut dyn ServerHost, pos: [i32; 3], frequency: Frequency) {
    let dimension = host.dimension().to_owned();
    let mut guard = core();
    let state = guard.get_or_insert_with(Core::default);
    state
        .pending
        .retain(|(dim, at, _)| !(dim == &dimension && *at == pos));
    state.pending.push((dimension, pos, frequency));
}

// ---------------------------------------------------------------------------
// Clicks: the dye band, and the bucket
// ---------------------------------------------------------------------------

/// Keep the chest's custom name on its frequency: the menu title is the
/// container's name (`BaseContainerBlockEntity.getName`), so the vanilla
/// `generic_9x3` menu opens titled with the three colours and every
/// slot/hopper/comparator path stays vanilla. The default frequency keeps the
/// block's own name (no custom name).
fn sync_menu_name(host: &mut dyn ServerHost, level: LevelRef, pos: [i32; 3]) {
    let Some(entity) = our_entity(&*host, level, pos, BLOCK) else {
        return;
    };
    let Some(nbt) = entity.data(&*host) else {
        return;
    };
    let wanted = menu_name(read_frequency(&nbt));
    if entity.name(&*host).as_deref() != wanted.as_deref() {
        let _ = entity.set_name(host, wanted.as_deref());
    }
}

/// A right click with a dye sets the chest's next colour band and consumes one dye; a right click
/// with a bucket belongs to the tank. Both claim the click, so no menu opens and no fluid is poured
/// into the world. The bucket's exchange is not done here: the bucket's own use (`fill_bucket`)
/// runs one phase later, and swapping the hand in both places produced two buckets per click.
pub fn right_click(host: HostSide<'_>, event: &mut mod_api::RightClickBlockEvent<'_>) -> Flow {
    if event.cancelled || event.click.hand != Hand::Main {
        return Flow::Continue;
    }
    let click = event.click;
    let pos = click.pos;
    let HostSide::Server(server) = host else {
        return Flow::Continue;
    };
    let Some(level) = server.level(server.dimension()) else {
        return Flow::Continue;
    };
    let here = level
        .block_state(&*server, pos)
        .and_then(|state| block_kind(&*server, state));
    // Before the menu opens: its title is read from the container's name.
    if here == Some(Kind::Chest) {
        sync_menu_name(server, level, pos);
    }
    let Some(player) = server.player(click.player) else {
        return Flow::Continue;
    };
    let Some(held) = click.stack.cloned() else {
        // The dial (upstream's sub-hit 4) toggles the tank's redstone invert;
        // the pin has no sub-hit region, so a sneaking click with an empty
        // hand stands in.
        if here == Some(Kind::Tank) && dial_click(server, player, level, pos) {
            *event.cancellation_result = InteractionResult::Success;
            return Flow::Cancel;
        }
        return Flow::Continue;
    };
    let claimed = match here {
        // The bucket's own use (`fill_bucket`) swaps it; this click only claims the tank so no
        // menu opens and nothing is poured. The personal item is the tank's
        // personal click instead (assign/detach), never a bucket claim.
        Some(Kind::Tank) => {
            bucket_click(&*server, &held)
                || personal_click(server, player, level, pos, &held, click.player, TANK)
        }
        Some(Kind::Chest) => {
            personal_click(server, player, level, pos, &held, click.player, BLOCK)
                || dye_click(server, player, level, pos, &held)
        }
        None => false,
    };
    if claimed {
        *event.cancellation_result = InteractionResult::Success;
        Flow::Cancel
    } else {
        Flow::Continue
    }
}

/// A server player uses a bucket at the tank: an empty bucket draws one whole bucket out of the
/// shared tank and a full bucket puts one in, the held stack gives up (or gains) exactly one item,
/// and nothing is poured beside the block. The swap lives here, in the click's item phase, so the
/// engine's own one item use cannot repeat it. The hook carries the fluid target, not the clicked
/// face, so the tank is reached through the `up` side (its table takes every side).
pub fn fill_bucket(host: &mut dyn ServerHost, event: &mut mod_api::FillBucketEvent<'_>) -> Flow {
    if event.cancelled {
        return Flow::Continue;
    }
    let Some(level) = host.level(host.dimension()) else {
        return Flow::Continue;
    };
    // At 7ec3f5b the engine's bucket target for this mod block is the cell
    // beside the clicked face (its `bucket_target` only stops at a liquid
    // container the behaviours accept, which a mod cauldron-template block
    // no longer is), so this hook hears the air above the tank instead of
    // the tank it was aimed at; resolve the tank next to the heard cell.
    let is_tank = |p: [i32; 3]| {
        level
            .block_state(&*host, p)
            .and_then(|state| block_kind(&*host, state))
            == Some(Kind::Tank)
    };
    let Some(pos) = resolve_tank_pos(event.pos, is_tank) else {
        return Flow::Continue;
    };
    let fluid = bucket_fluid(&*host, event.stack);
    let empty = event.stack.item().id(&*host) == BUCKET_ITEM;
    let player = host.players().acting_player();
    if let Some(player) = player {
        // The fluid and the hand exchange are one change: a failed bucket swap aborts the
        // transaction, so a tank is never mutated without the player's bucket changing with it.
        let _ = host.transaction(|host, tx| {
            let done = if let Some(fluid) = fluid {
                event.stack.item().id(&*host) == fluid_bucket(fluid).unwrap_or_default()
                    && fill_tank(host, tx, level, pos, fluid, player)
            } else if empty {
                drain_tank(host, tx, level, pos, None, player)
            } else {
                false
            };
            if done { Ok::<bool, ()>(true) } else { Err(()) }
        });
    }
    // The tank owns the pour either way, so a full tank never empties the bucket beside the block.
    Flow::Cancel
}

/// The tank a bucket use belongs to: the heard cell itself when it is a
/// tank, else a tank beside it (below first — a top-face click pours into
/// the cell above the tank).
fn resolve_tank_pos(pos: [i32; 3], mut is_tank: impl FnMut([i32; 3]) -> bool) -> Option<[i32; 3]> {
    if is_tank(pos) {
        return Some(pos);
    }
    for [dx, dy, dz] in [
        [0, -1, 0],
        [1, 0, 0],
        [-1, 0, 0],
        [0, 0, 1],
        [0, 0, -1],
        [0, 1, 0],
    ] {
        let neighbour = [pos[0] + dx, pos[1] + dy, pos[2] + dz];
        if is_tank(neighbour) {
            return Some(neighbour);
        }
    }
    None
}

/// The fluid a filled bucket holds.
fn bucket_fluid(host: &dyn Host, stack: &ItemStack) -> Option<&'static str> {
    match stack.item().id(host).as_str() {
        "minecraft:water_bucket" => Some("minecraft:water"),
        "minecraft:lava_bucket" => Some("minecraft:lava"),
        _ => None,
    }
}

/// The bucket a fluid fills.
fn fluid_bucket(fluid: &str) -> Option<&'static str> {
    match fluid {
        "minecraft:water" => Some("minecraft:water_bucket"),
        "minecraft:lava" => Some("minecraft:lava_bucket"),
        _ => None,
    }
}

/// Whether a right click on a tank with `held` is the tank's: a bucket of either kind is.
fn bucket_click(host: &dyn Host, held: &ItemStack) -> bool {
    held.item().id(host) == BUCKET_ITEM || bucket_fluid(host, held).is_some()
}

/// Put one bucket of `fluid` into the tank at `pos` and turn one held bucket into an empty one;
/// whether it went in. At 7ec3f5b the declared tank keeps the insert (at the older pins it did
/// not, and the caller's transaction rolled the swap back with the missing fluid).
fn fill_tank(
    host: &mut dyn ServerHost,
    tx: &Transaction,
    level: LevelRef,
    pos: [i32; 3],
    fluid: &'static str,
    player: PlayerRef,
) -> bool {
    let Some(key) = host.fluid_key(fluid) else {
        return false;
    };
    let Some(tanks) = level.capability(host, &FLUIDS, pos, Some(mod_api::Direction::Up)) else {
        return false;
    };
    let resource = FluidResource::of(&FluidStack::new(key, 1));
    let want = bucket_volume();
    // The tank holds one fluid at a time, and a bucket needs room for all of it: a part-filled or
    // foreign tank leaves the bucket alone rather than creating or losing fluid.
    if let Some(current) = tanks.resource(host, 0)
        && !current.matches(&resource.to_stack(1))
    {
        return false;
    }
    let held = tanks.amount(host, 0);
    if tanks.capacity(host, 0, &resource).saturating_sub(held) < want {
        return false;
    }
    let inserted = tanks.insert(host, tx, 0, &resource, want);
    if inserted < want {
        if inserted > 0 {
            let _ = tanks.extract(host, tx, 0, &resource, inserted);
        }
        return false;
    }
    // The bucket swap is part of the same change: if the player's hand does not take the empty
    // bucket, the fill is rolled back by the caller instead of leaving fluid behind for free.
    match fluid_bucket(fluid) {
        Some(bucket) => swap_held(host, player, bucket, BUCKET_ITEM),
        None => false,
    }
}

/// Take one whole bucket out of the tank at `pos` into the held empty bucket — the stack keeps its
/// other items (`runtime::bucket_swap`); whether the draw came out. A partial draw is put back,
/// because an empty bucket holds no fraction.
fn drain_tank(
    host: &mut dyn ServerHost,
    tx: &Transaction,
    level: LevelRef,
    pos: [i32; 3],
    face: Option<mod_api::Direction>,
    player: PlayerRef,
) -> bool {
    let Some(tanks) = level.capability(host, &FLUIDS, pos, face) else {
        return false;
    };
    let Some(resource) = tanks.resource(host, 0) else {
        return false;
    };
    let want = bucket_volume();
    if tanks.amount(host, 0) < want {
        return false;
    }
    let taken = tanks.extract(host, tx, 0, &resource, want);
    if taken < want {
        if taken > 0 {
            let _ = tanks.insert(host, tx, 0, &resource, taken);
        }
        return false;
    }
    let name = match resource.fluid() {
        FluidIdentity::Resolved(key) => key.id(&*host),
        FluidIdentity::Unresolved(fluid) => fluid.id(&*host),
        // `FluidIdentity` is non-exhaustive: a fluid this build cannot name is not a bucket.
        _ => String::new(),
    };
    match fluid_bucket(&name) {
        Some(bucket) => swap_held(host, player, BUCKET_ITEM, bucket),
        None => false,
    }
}

/// One bucket, in millibuckets.
fn bucket_volume() -> u32 {
    u32::try_from(BUCKET).unwrap_or(1_000)
}

/// Replace one held `from` with one `to` (a bucket swap) in the hand that holds it, and answer
/// whether the write succeeded.
///
/// The hand is read from the inventory, not assumed: the selected hotbar slot first, then the off
/// hand (`Inventory`'s 40), then any other slot still holding the item. `fill_bucket` has no hand
/// in its event, so an off-hand fill used to edit the main hand — leaving the off-hand bucket
/// unchanged and the main-hand item destroyed. The swap fails (rather than silently doing
/// nothing) when the item is not there or the write is refused, so the caller rolls the fluid
/// change back.
///
/// A stack gives up **one** item: eight empty buckets drained at a tank leave seven empty buckets
/// and one full bucket in the inventory (`runtime::bucket_swap`), as vanilla's
/// `ItemUtils.createFilledResult` fills one. Only the last item lets the produced bucket take the
/// hand's slot; a stack that merely replaced its whole slot lost the other seven buckets.
fn swap_held(host: &mut dyn ServerHost, player: PlayerRef, from: &str, to: &str) -> bool {
    let Some((slot, stack)) = holding_stack(host, player, from) else {
        return false;
    };
    let Some(swap) = bucket_swap(stack.count()) else {
        return false;
    };
    let Some(key) = Identifier::parse(to).ok().and_then(|id| host.item_key(&id)) else {
        return false;
    };
    if swap.into_hand {
        let Some(produced) = ItemStack::new(key, 1) else {
            return false;
        };
        return player
            .set_inventory_slot(host, slot, Some(produced))
            .is_ok();
    }
    let mut rest = stack.clone();
    if rest.set_count(swap.kept).is_err() {
        return false;
    }
    if player.set_inventory_slot(host, slot, Some(rest)).is_err() {
        return false;
    }
    let Some(produced) = ItemStack::new(key, 1) else {
        return false;
    };
    if player.give_stack(host, produced).is_err() {
        // The hand is put back so the caller's transaction leaves it as it was: no fluid for a
        // bucket that was never produced.
        let _ = player.set_inventory_slot(host, slot, Some(stack));
        return false;
    }
    true
}

/// The slot and the stack holding `item`: the selected slot, then the off hand, then any other
/// slot.
fn holding_stack(host: &dyn ServerHost, player: PlayerRef, item: &str) -> Option<(u32, ItemStack)> {
    let selected = u32::try_from(player.selected_slot(host)?).ok();
    let slots = player.inventory_slots(host)?;
    let holds = |slot: u32| {
        slots
            .iter()
            .find(|(at, stack)| *at == slot && stack.item().id(host) == item)
            .map(|(_, stack)| stack.clone())
    };
    if let Some(slot) = selected
        && let Some(stack) = holds(slot)
    {
        return Some((slot, stack));
    }
    if let Some(stack) = holds(OFF_HAND) {
        return Some((OFF_HAND, stack));
    }
    slots
        .iter()
        .find(|(_, stack)| stack.item().id(host) == item)
        .map(|(slot, stack)| (*slot, stack.clone()))
}

/// The player's main-hand stack and the slot it is in.
fn held(host: &dyn ServerHost, player: PlayerRef) -> Option<(u32, ItemStack)> {
    let slot = u32::try_from(player.selected_slot(host)?).ok()?;
    player
        .inventory_slots(host)?
        .into_iter()
        .find(|(at, _)| *at == slot)
        .map(|(_, stack)| (slot, stack))
}

/// A click with the configured personal item on a chest or tank: assign the
/// frequency to the clicking player, or — sneaking — detach it back to the
/// public frequency, returning one personal item. The change is queued for
/// the block entity's next tick, which commits the old frequency and adopts
/// the new one's store (the placement path). Whether the click is the
/// button's. Upstream this is the selection-button sub-hit; the pin has no
/// sub-hit, so the whole-block personal-item click stands in (and the
/// personal item is required for detach too, so a sneaking pouch bind can
/// never detach by accident).
fn personal_click(
    host: &mut dyn ServerHost,
    player: PlayerRef,
    level: LevelRef,
    pos: [i32; 3],
    held_stack: &ItemStack,
    owner: u128,
    block_id: &str,
) -> bool {
    if held_stack.item().id(&*host) != personal_item_id(host) {
        return false;
    }
    let Some(entity) = our_entity(&*host, level, pos, block_id) else {
        return false;
    };
    let Some(data) = entity.data(&*host) else {
        return false;
    };
    let frequency = read_frequency(&data);
    let sneaking = player.is_secondary_use_active(&*host).unwrap_or(false);
    let Some(updated) = personal_action(frequency, true, sneaking, owner) else {
        return false;
    };
    queue_frequency(host, pos, updated);
    if updated.has_owner() {
        consume_held(host, player);
        let _ = player.action_bar(
            host,
            Text::literal(format!("EnderStorage: {} (personal)", updated.label())),
        );
    } else {
        give_personal_item(host, player);
        let _ = player.action_bar(
            host,
            Text::literal(format!(
                "EnderStorage: {} (personal detached)",
                updated.label()
            )),
        );
    }
    true
}

/// Give the player one personal item back (a detach returns it).
/// `give_stack` is vanilla's add (a matching stack, an empty slot, then the
/// player's feet), so the item is never lost even with a full inventory.
fn give_personal_item(host: &mut dyn ServerHost, player: PlayerRef) -> bool {
    let personal_id = personal_item_id(host);
    let Some(key) = Identifier::parse(&personal_id)
        .ok()
        .and_then(|id| host.item_key(&id))
    else {
        return false;
    };
    let Some(stack) = ItemStack::new(key, 1) else {
        return false;
    };
    player.give_stack(host, stack).is_ok()
}

/// The dial: a sneaking click with an empty hand toggles the tank's redstone
/// invert (upstream's sub-hit 4 button, `PressureState.invert`), saved on the
/// entity under upstream's key and shown on the action bar. Whether it was
/// the dial.
fn dial_click(
    host: &mut dyn ServerHost,
    player: PlayerRef,
    level: LevelRef,
    pos: [i32; 3],
) -> bool {
    let sneaking = player.is_secondary_use_active(&*host).unwrap_or(false);
    if !dial_action(true, sneaking) {
        return false;
    }
    let Some(entity) = our_entity(&*host, level, pos, TANK) else {
        return false;
    };
    let Some(data) = entity.data(&*host) else {
        return false;
    };
    let invert = !be_invert(&data);
    let mut tag = Compound::new();
    set_be_invert(&mut tag, invert);
    if entity.merge_data(host, tag).is_err() {
        return false;
    }
    // A raw block-entity write sends nothing: re-send the block and its update
    // tag so the client copy (and the dial's drawn swing) follows at once.
    host.block_entity_sync(pos);
    let _ = player.action_bar(host, Text::literal(dial_label(invert)));
    true
}

/// A dye click on a chest: commit what it held to the old frequency, take the new one, set the next
/// band, consume one dye and show the colours. Whether the click is the chest's.
fn dye_click(
    host: &mut dyn ServerHost,
    player: PlayerRef,
    level: LevelRef,
    pos: [i32; 3],
    held_stack: &ItemStack,
) -> bool {
    let Some(colour) = Colour::from_dye(&held_stack.item().id(&*host)) else {
        return false;
    };
    let Some(entity) = our_entity(&*host, level, pos, BLOCK) else {
        return false;
    };
    let Some(data) = entity.data(&*host) else {
        return false;
    };
    let mut nbt = data;
    let frequency = be_frequency(&mut nbt);
    let band = be_band(&nbt);
    let previous = frequency.band(band);
    let updated = frequency.with(band, colour);
    let uid = be_uid(&mut nbt);
    let items = read_slots(&*host, entity);
    let current = stored_slots(&*host, &items);
    let next = {
        let mut guard = core();
        let state = guard.get_or_insert_with(Core::default);
        let snapshot = state.snapshots.get(&uid).cloned();
        let (next, changed) = switch(
            &current,
            snapshot.as_deref(),
            &mut state.store,
            frequency,
            updated,
        );
        if changed {
            state.dirty = true;
        }
        next
    };
    let stacks_back = stacks(&*host, &next);
    let mut patch = Compound::new();
    set_be_frequency(&mut patch, updated);
    set_be_band(&mut patch, band.next());
    patch.insert("uid".into(), Tag::Long(uid as i64));
    let written = host
        .transaction(|host, tx| -> Result<bool, ()> {
            for (slot, stack) in stacks_back.iter().enumerate() {
                if stack.is_some() || items.get(slot).is_some_and(Option::is_some) {
                    let _ = entity.set_item_slot(host, tx, slot as u32, stack.clone());
                }
            }
            Ok(entity.merge_data(host, patch.clone()).unwrap_or(false))
        })
        .unwrap_or(false);
    if written {
        // The chest now shows the new frequency's slots, so its snapshot moves with it; the next
        // tick's merge then starts from what the chest really holds.
        {
            let mut guard = core();
            if let Some(state) = guard.as_mut() {
                state.snapshots.insert(uid, next);
            }
        }
        let _ = entity.set_changed(host);
        consume_held(host, player);
        let line = format!(
            "EnderStorage: {} ({} {} -> {}; next click sets {})",
            updated.label(),
            band.name(),
            previous.name(),
            colour.name(),
            band.next().name()
        );
        let _ = player.action_bar(host, Text::literal(line));
    }
    true
}

/// Take one of the held dyes (a creative player keeps them).
fn consume_held(host: &mut dyn ServerHost, player: PlayerRef) {
    if player.game_mode(host) == Some(GameMode::Creative) {
        return;
    }
    let Some((slot, stack)) = held(host, player) else {
        return;
    };
    match stack.shrink(1) {
        Some(rest) => {
            let _ = player.set_inventory_slot(host, slot, Some(rest));
        }
        None => {
            let _ = player.set_inventory_slot(host, slot, None);
        }
    }
}

// ---------------------------------------------------------------------------
// The commands
// ---------------------------------------------------------------------------

/// `/enderstorage freq held <left> <middle> <right>`, `/enderstorage freq <pos> <l> <m> <r>` and
/// `/enderstorage info <pos>`. The position form queues the change for the chest's next tick, as
/// the block entity is not in the world here.
pub fn run_command(host: &mut dyn ServerHost, event: &mut RunModCommandEvent<'_>) -> Flow {
    let invocation = event.command;
    let Some(root) = invocation.literals.first().map(String::as_str) else {
        return Flow::Continue;
    };
    if root != "enderstorage" {
        return Flow::Continue;
    }
    let sub: Vec<&str> = invocation.literals.iter().map(String::as_str).collect();
    match sub.as_slice() {
        ["enderstorage", "freq", "held"] => {
            let (Some(left), Some(middle), Some(right)) = (
                word(invocation, "left"),
                word(invocation, "middle"),
                word(invocation, "right"),
            ) else {
                say(
                    host,
                    "usage: /enderstorage freq held <left> <middle> <right>",
                );
                return Flow::Cancel;
            };
            let Some(frequency) = parse_colours(left, middle, right) else {
                say(
                    host,
                    "Unknown colour: use a wool colour name (white, red, light_blue...).",
                );
                return Flow::Cancel;
            };
            let Some(player) = source_player(event.source) else {
                say(
                    host,
                    "Hold an Ender Chest or Ender Tank to set its frequency.",
                );
                return Flow::Cancel;
            };
            let Some((slot, mut stack)) = held(host, player) else {
                say(
                    host,
                    "Hold an Ender Chest or Ender Tank to set its frequency.",
                );
                return Flow::Cancel;
            };
            let id = stack.item().id(&*host);
            if id != ITEM && id != TANK_ITEM && id != POUCH {
                say(
                    host,
                    "Hold an Ender Chest, Ender Tank or Ender Pouch to set its frequency.",
                );
                return Flow::Cancel;
            }
            // A recolour keeps the owner (upstream withColours): only the
            // colours of an owned stack's frequency change.
            let frequency = stack_frequency(&stack).map_or(frequency, |current| {
                current.with_colours(frequency.left, frequency.middle, frequency.right)
            });
            if !write_stack_frequency(&mut stack, frequency) {
                say(host, "Could not set the frequency.");
                return Flow::Cancel;
            }
            let _ = player.set_inventory_slot(host, slot, Some(stack));
            say(
                host,
                &format!("Ender Chest frequency: {}", frequency.label()),
            );
        }
        ["enderstorage", "freq"] => {
            let Some(pos) = block_pos(invocation, "pos") else {
                say(
                    host,
                    "Usage: /enderstorage freq <x> <y> <z> <left> <middle> <right>",
                );
                return Flow::Cancel;
            };
            let (Some(left), Some(middle), Some(right)) = (
                word(invocation, "left"),
                word(invocation, "middle"),
                word(invocation, "right"),
            ) else {
                say(
                    host,
                    "Usage: /enderstorage freq <x> <y> <z> <left> <middle> <right>",
                );
                return Flow::Cancel;
            };
            let Some(frequency) = parse_colours(left, middle, right) else {
                say(
                    host,
                    "Unknown colour: use a wool colour name (white, red, light_blue...).",
                );
                return Flow::Cancel;
            };
            let Some(level) = host.level(host.dimension()) else {
                say(host, "No Ender Chest or Ender Tank there.");
                return Flow::Cancel;
            };
            let here = level
                .block_state(&*host, pos)
                .and_then(|state| block_kind(&*host, state));
            if here.is_none() {
                say(host, "No Ender Chest or Ender Tank there.");
                return Flow::Cancel;
            }
            // A recolour keeps the block's owner (upstream withColours, as
            // the dye pads do); detach is the sneaking personal-item click.
            let current = our_entity(&*host, level, pos, BLOCK)
                .or_else(|| our_entity(&*host, level, pos, TANK))
                .and_then(|entity| entity.data(&*host))
                .map(|data| read_frequency(&data));
            let frequency = current.map_or(frequency, |current| {
                current.with_colours(frequency.left, frequency.middle, frequency.right)
            });
            queue_frequency(host, pos, frequency);
            say(
                host,
                &format!("Ender Chest frequency: {}", frequency.label()),
            );
        }
        ["enderstorage", "info"] => {
            let Some(pos) = block_pos(invocation, "pos") else {
                say(host, "Usage: /enderstorage info <x> <y> <z>");
                return Flow::Cancel;
            };
            // The readout names the block's frequency and its occupancy. The frequency is enough
            // to join a public linked store, so it is not a remote read for an ordinary player:
            // an operator reads any block, a player only one within reach, and any other
            // non-operator source nothing.
            let (operator, reader) = reader(&*host, event.source);
            if !may_read(operator, reader, pos) {
                say(host, "That block is out of reach.");
                return Flow::Cancel;
            }
            let readout = readout(host, pos);
            say(host, &readout);
        }
        _ => {
            say(
                host,
                "usage: /enderstorage freq held|freq <pos>|info <pos> ...",
            );
        }
    }
    Flow::Cancel
}

/// The frequency three colour names stand for.
fn parse_colours(left: &str, middle: &str, right: &str) -> Option<Frequency> {
    Some(Frequency::new(
        Colour::from_name(left)?,
        Colour::from_name(middle)?,
        Colour::from_name(right)?,
    ))
}

/// The `left`/`middle`/`right` word argument.
fn word<'a>(invocation: &'a CommandInvocation, name: &str) -> Option<&'a str> {
    match invocation.argument(name)? {
        CommandArgumentValue::String(word) => Some(word.as_str()),
        _ => None,
    }
}

/// The `pos` block-position argument.
fn block_pos(invocation: &CommandInvocation, name: &str) -> Option<[i32; 3]> {
    match invocation.argument(name)? {
        CommandArgumentValue::BlockPos(pos) => Some(*pos),
        _ => None,
    }
}

/// The source's right to read a block: whether its permission reaches the operator level (2, the
/// level the frequency-changing command requires) and the player's position when it is a player.
fn reader(host: &dyn ServerHost, source: &CommandSource) -> (bool, Option<[f64; 3]>) {
    let operator = source.permission().level() >= 2;
    let player = match source {
        CommandSource::Player { player, .. } => player.entity().position(host),
        _ => None,
    };
    (operator, player)
}

/// The player a command came from.
fn source_player(source: &CommandSource) -> Option<PlayerRef> {
    match source {
        CommandSource::Player { player, .. } => Some(*player),
        _ => None,
    }
}

/// One feedback line to the command's source, vanilla's silence and track-output rules included.
fn say(host: &mut dyn ServerHost, line: &str) {
    let _ = host.commands().feedback(Text::literal(line));
}

/// The chest's or the tank's state, as `/enderstorage info` prints it.
fn readout(host: &mut dyn ServerHost, pos: [i32; 3]) -> String {
    let Some(level) = host.level(host.dimension()) else {
        return "No Ender Chest or Ender Tank there.".to_owned();
    };
    let Some(entity) =
        our_entity(&*host, level, pos, BLOCK).or_else(|| our_entity(&*host, level, pos, TANK))
    else {
        return "No Ender Chest or Ender Tank there.".to_owned();
    };
    let Some(data) = entity.data(&*host) else {
        return "No Ender Chest or Ender Tank there.".to_owned();
    };
    let frequency = read_frequency(&data);
    if level.block(&*host, pos) == host.block_key(TANK) {
        let tank = read_be_tank(&data);
        let stored = {
            let guard = core();
            guard
                .as_ref()
                .map_or(Tank::EMPTY, |state| state.tanks.tank(frequency))
        };
        let signal = level.best_neighbor_signal(&*host, pos).unwrap_or(0);
        let invert = be_invert(&data);
        return format!(
            "Ender Tank: {} ({} {} mB, {} mB in the store, signal {}, pressure {}, dial {})",
            frequency.label(),
            tank.fluid.as_deref().unwrap_or("empty"),
            tank.amount,
            stored.amount,
            signal,
            if tank_pressure(signal, invert) {
                "on"
            } else {
                "off"
            },
            if invert { "inverted" } else { "normal" }
        );
    }
    let items = read_slots(&*host, entity);
    let used = items.iter().filter(|slot| slot.is_some()).count();
    let stored = {
        let guard = core();
        guard
            .as_ref()
            .map_or(0, |state| state.store.count(frequency))
    };
    format!(
        "Ender Chest: {} ({used} slots used, {stored} in the store)",
        frequency.label()
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A saved item compound in the shape `ItemStack.CODEC` writes.
    fn item(id: &str, count: i32) -> Compound {
        let mut nbt = Compound::new();
        nbt.insert("count".into(), Tag::Int(count));
        nbt.insert("id".into(), Tag::String(id.into()));
        nbt
    }

    #[test]
    fn the_client_tag_carries_the_frequency_the_renderer_draws() {
        let frequency = Frequency::new(Colour::Blue, Colour::White, Colour::Red).with_owner(7);
        let tag = frequency_tag(frequency);
        match tag.get(&"frequency".into()) {
            Some(Tag::String(text)) => assert_eq!(
                text.to_string_lossy(),
                "blue,white,red@00000000000000000000000000000007"
            ),
            _ => panic!("the client tag has no frequency string"),
        }
        assert_eq!(read_frequency(&tag), frequency, "the client reads it back");
    }

    fn stored(id: &str, count: u32) -> StoredItem {
        StoredItem {
            id: id.to_owned(),
            count,
            nbt: item(id, i32::try_from(count).unwrap_or(1)),
        }
    }

    #[test]
    fn a_stored_item_survives_the_store_file() {
        let item = stored("minecraft:diamond", 5);
        let text = item.encode();
        assert!(
            text.starts_with("hex:"),
            "the slot text is the port's own: {text}"
        );
        assert_eq!(StoredItem::decode(&text), Some(item));
    }

    #[test]
    fn a_stored_item_keeps_its_components_and_damage() {
        let mut patch = Compound::new();
        patch.insert("minecraft:damage".into(), Tag::Int(17));
        let mut nested = Compound::new();
        nested.insert("levels".into(), Tag::Compound(Compound::new()));
        patch.insert(
            "minecraft:stored_enchantments".into(),
            Tag::Compound(nested),
        );
        let mut nbt = item("minecraft:enchanted_book", 1);
        nbt.insert("components".into(), Tag::Compound(patch));
        let item = StoredItem {
            id: "minecraft:enchanted_book".to_owned(),
            count: 1,
            nbt,
        };
        assert_eq!(StoredItem::decode(&item.encode()), Some(item));
    }

    #[test]
    fn a_slot_text_that_is_not_ours_reads_empty() {
        assert_eq!(StoredItem::decode("hex:"), None);
        assert_eq!(StoredItem::decode("hex:zz"), None);
        assert_eq!(StoredItem::decode("hex:0"), None);
        assert_eq!(StoredItem::decode("{id:\"minecraft:stone\"}"), None);
    }

    #[test]
    fn a_stored_item_is_keyed_by_its_id_and_sized_by_its_count() {
        let item = stored("minecraft:diamond", 5);
        assert_eq!(item.key(), "minecraft:diamond");
        assert_eq!(item.count(), 5);
        let more = item.with_count(12).expect("12 is a stack");
        assert_eq!((more.count(), more.key()), (12, "minecraft:diamond"));
        assert_eq!(more.nbt.get(&"count".into()), Some(&Tag::Int(12)));
        assert_eq!(
            item.with_count(0),
            None,
            "an empty slot is None, not a 0-count item"
        );
    }

    #[test]
    fn the_store_file_round_trips_a_whole_frequency() {
        let mut store: Store<StoredItem> = Store::new();
        let mut slots = vec![None; SLOTS];
        slots[0] = Some(stored("minecraft:diamond", 5));
        slots[26] = Some(stored("minecraft:emerald", 64));
        let frequency = Frequency::new(Colour::Blue, Colour::Blue, Colour::Blue);
        store.set(frequency, slots.clone());
        let text = store.encode();
        assert!(text.contains("f blue,blue,blue"), "{text}");
        let (back, warnings) = Store::<StoredItem>::decode(&text);
        assert!(warnings.is_empty(), "{warnings:?}");
        assert_eq!(back.slots(frequency), slots);
    }

    #[test]
    fn a_flush_writes_the_dirty_store_now_and_leaves_a_clean_one_alone() {
        // A world of this test's own, so nothing of the campaign is touched.
        let world = std::env::temp_dir().join(format!("enderstorage-flush-{}", fresh_uid()));
        let frequency = Frequency::new(Colour::Gray, Colour::Gray, Colour::Gray);
        {
            let mut guard = core();
            let state = guard.get_or_insert_with(Core::default);
            state.world = Some(world.clone());
            state.store = Store::with_slots(declared_slots());
            let mut slots = vec![None; declared_slots()];
            slots[0] = Some(stored("minecraft:diamond", 5));
            state.store.set(frequency, slots);
            state.dirty = true;
        }
        flush_store();
        let path = store_path(&world);
        let text = std::fs::read_to_string(&path).expect("the flush wrote the store");
        assert!(text.contains("f gray,gray,gray"), "{text}");
        assert!(text.contains("i 0 "), "{text}");
        assert!(
            !core().as_ref().expect("a core").dirty,
            "a flushed store is clean"
        );
        // A clean store is not rewritten: an in-memory change nobody marked
        // dirty stays off the disk until the next flush of a dirty store.
        {
            let mut guard = core();
            let state = guard.as_mut().expect("a core");
            let mut slots = state.store.slots(frequency);
            slots[1] = Some(stored("minecraft:emerald", 2));
            state.store.set(frequency, slots);
        }
        flush_store();
        let text = std::fs::read_to_string(&path).expect("the store file");
        assert!(
            !text.contains("i 1 "),
            "a clean store is not rewritten: {text}"
        );
        {
            let mut guard = core();
            guard.as_mut().expect("a core").dirty = true;
        }
        flush_store();
        let text = std::fs::read_to_string(&path).expect("the store file");
        assert!(
            text.contains("i 1 "),
            "the next dirty flush writes it: {text}"
        );
        // Leave the one store as the next test found it.
        *core() = None;
        let _ = std::fs::remove_dir_all(&world);
    }

    #[test]
    fn the_chest_declares_the_vanilla_nine_by_three_menu() {
        let container = container();
        assert_eq!(container.slots, SLOTS);
        assert_eq!(container.slots, 27);
        for face in &container.faces {
            assert_eq!(
                face,
                &(0..SLOTS).collect::<Vec<_>>(),
                "every side reaches every slot"
            );
        }
        assert_eq!(container.inputs.len(), SLOTS);
        assert_eq!(container.outputs.len(), SLOTS);
        assert_eq!(container.menu.as_deref(), Some("minecraft:generic_9x3"));
    }

    #[test]
    fn a_declared_size_changes_the_container_and_its_menu() {
        // Upstream modes: 0 = 3x3 (9, generic_9x1), 1 = 3x9 (27, generic_9x3),
        // 2 = 6x9 (54, generic_9x6); every face reaches every slot.
        for (slots, menu) in [
            (9, "minecraft:generic_9x1"),
            (27, "minecraft:generic_9x3"),
            (54, "minecraft:generic_9x6"),
        ] {
            let container = container_for(slots);
            assert_eq!(container.slots, slots);
            assert_eq!(container.menu.as_deref(), Some(menu));
            assert_eq!(container.inputs.len(), slots);
            assert_eq!(container.outputs.len(), slots);
            for face in &container.faces {
                assert_eq!(face.len(), slots, "every side reaches every slot");
            }
        }
    }

    #[test]
    fn the_tank_declares_one_sixteen_bucket_tank_on_every_side() {
        let tanks = tanks();
        assert_eq!(tanks.tanks, vec![TANK_CAPACITY]);
        assert_eq!(TANK_CAPACITY, 16_000);
        for face in &tanks.faces {
            assert_eq!(face, &vec![0]);
        }
        assert_eq!(tanks.inputs, vec![0]);
        assert_eq!(tanks.outputs, vec![0]);
    }

    #[test]
    fn a_chest_keeps_its_frequency_and_the_default_is_written_once() {
        let mut nbt = Compound::new();
        assert_eq!(be_frequency(&mut nbt), Frequency::DEFAULT);
        assert_eq!(
            nbt.get(&"frequency".into()),
            Some(&Tag::String("white,white,white".into())),
            "the chest keeps the default it started from"
        );
        let red = Frequency::new(Colour::Red, Colour::White, Colour::White);
        set_be_frequency(&mut nbt, red);
        assert_eq!(be_frequency(&mut nbt), red);
        assert_eq!(read_frequency(&nbt), red);
        assert_eq!(
            read_frequency(&Compound::new()),
            Frequency::DEFAULT,
            "an unread chest reads the default"
        );
    }

    #[test]
    fn a_chest_keeps_one_uid_across_calls() {
        let mut nbt = Compound::new();
        let first = be_uid(&mut nbt);
        assert_eq!(be_uid(&mut nbt), first, "a chest keeps the uid it made");
        assert_ne!(be_uid(&mut Compound::new()), first, "two new chests differ");
    }

    #[test]
    fn the_dye_click_band_cycles_left_middle_right() {
        let mut nbt = Compound::new();
        assert_eq!(
            be_band(&nbt),
            Band::Left,
            "a new chest starts at the left band"
        );
        for band in [Band::Left, Band::Middle, Band::Right] {
            set_be_band(&mut nbt, band.next());
            assert_eq!(be_band(&nbt), band.next());
        }
        assert_eq!(Band::Right.next(), Band::Left);
    }

    #[test]
    fn a_bucket_heard_beside_the_tank_resolves_to_the_tank() {
        // At 7ec3f5b the engine's bucket target for this mod block is the cell
        // beside the clicked face, so `fill_bucket` hears the air above the
        // tank (18,65,0), not the tank (18,64,0) it was aimed at.
        let is_tank = |p: [i32; 3]| p == [18, 64, 0];
        assert_eq!(resolve_tank_pos([18, 64, 0], is_tank), Some([18, 64, 0]));
        assert_eq!(resolve_tank_pos([18, 65, 0], is_tank), Some([18, 64, 0]));
        assert_eq!(resolve_tank_pos([19, 64, 0], is_tank), Some([18, 64, 0]));
        assert_eq!(resolve_tank_pos([30, 64, 0], is_tank), None);
    }

    #[test]
    fn the_tank_round_trips_through_the_saved_fluids() {
        let mut nbt = Compound::new();
        assert_eq!(read_be_tank(&nbt), Tank::EMPTY);
        let water = Tank::new("minecraft:water", 4_000);
        write_be_tank(&mut nbt, &water);
        assert_eq!(read_be_tank(&nbt), water);
        write_be_tank(&mut nbt, &Tank::EMPTY);
        assert_eq!(read_be_tank(&nbt), Tank::EMPTY);
        assert_eq!(
            nbt.get(&"fluids".into()),
            Some(&Tag::List(vec![Tag::Compound({
                let mut entry = Compound::new();
                entry.insert("Amount".into(), Tag::Int(0));
                entry.insert("Fluid".into(), Tag::String("minecraft:empty".into()));
                entry
            })])),
            "the declaration's shape is kept, one entry per tank"
        );
    }

    #[test]
    fn a_bucket_is_a_thousand_millibuckets_both_ways() {
        assert_eq!(bucket_volume(), 1_000);
        assert_eq!(
            fluid_bucket("minecraft:water"),
            Some("minecraft:water_bucket")
        );
        assert_eq!(
            fluid_bucket("minecraft:lava"),
            Some("minecraft:lava_bucket")
        );
        assert_eq!(fluid_bucket("minecraft:milk"), None);
    }

    #[test]
    fn the_commands_are_the_three_this_port_documents() {
        let mut commands: Vec<Command> = Vec::new();
        declare_commands(&mut commands);
        let usages: Vec<&str> = commands
            .iter()
            .map(|command| command.usage.as_str())
            .collect();
        assert_eq!(
            usages,
            vec![
                "enderstorage freq held <left:word> <middle:word> <right:word>",
                "enderstorage freq <pos:block_pos> <left:word> <middle:word> <right:word>",
                "enderstorage info <pos:block_pos>",
            ]
        );
        assert_eq!(
            commands[1].level, 2,
            "re-colouring a block a player cannot reach is an op command"
        );
        assert_eq!(commands[0].level, 0);
    }

    #[test]
    fn the_frequency_component_is_the_ports_own_id() {
        let mut types: Vec<String> = Vec::new();
        declare_component(&mut types);
        assert_eq!(types, vec!["enderstorage:frequency".to_owned()]);
        assert_eq!(FrequencyTag.id(), COMPONENT);
    }

    #[test]
    fn the_lid_animation_steps_with_the_frame_clock() {
        let mut lid = LidAnim::seeded(false, 10);
        lid.advance(13, true);
        assert_eq!(lid.tick, 13);
        assert!((lid.openness - 0.3).abs() < 1e-5);
        assert!((lid.o_openness - 0.2).abs() < 1e-5);
        // The frame between the two ticks reads between their angles.
        assert!(lid.angle(0.0) > lid.angle(0.5));
        // A clock that went back re-seeds at the state instead of unwinding.
        lid.advance(5, false);
        assert_eq!((lid.tick, lid.openness), (5, 0.0));
    }
}
