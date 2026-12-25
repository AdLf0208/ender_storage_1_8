// EnderStorage for Horizon — the frequency store and its merge (pure).
//
// Ported from EnderStorage 2.13.0 (TheCBProject/EnderStorage, MIT) for
// Minecraft Java 1.21.1 NeoForge. Upstream source read for behaviour only;
// this is a clean-room Rust rewrite.
//
// Upstream keeps one `EnderItemStorage` per `Frequency` (three wool colours)
// in a world-global manager, and every chest with that frequency holds the
// same `Container`. Horizon gives a mod block entity its own item slots, so
// this port keeps the frequency store here (the truth) and mirrors it into
// each chest's slots once per block-entity tick. A per-chest snapshot makes
// the mirror a three-way merge: local edits (a player, a hopper) are written
// to the store, remote edits (another chest, another dimension) are adopted,
// and a slot changed on both sides keeps the local value.
//
// Slice 1 is the ender chest. The tank, the pouch, personal (owned)
// frequencies, the lid animation and the custom renderer are deferred; see
// ../notes.md.

use std::collections::BTreeMap;

/// The chest's slots at upstream's default `item_storage_size = 1`: 3x9.
pub const SLOTS: usize = 27;

/// The largest chest: upstream's `item_storage_size = 2` (6x9). A store file
/// written at this size keeps every index until the load-time align compacts
/// it to the size this launch declared.
pub const MAX_SLOTS: usize = 54;

/// Upstream's 16 wool colours, in vanilla's dye order.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Colour {
    White,
    Orange,
    Magenta,
    LightBlue,
    Yellow,
    Lime,
    Pink,
    Gray,
    LightGray,
    Cyan,
    Purple,
    Blue,
    Brown,
    Green,
    Red,
    Black,
}

impl Colour {
    pub const ALL: [Colour; 16] = [
        Colour::White,
        Colour::Orange,
        Colour::Magenta,
        Colour::LightBlue,
        Colour::Yellow,
        Colour::Lime,
        Colour::Pink,
        Colour::Gray,
        Colour::LightGray,
        Colour::Cyan,
        Colour::Purple,
        Colour::Blue,
        Colour::Brown,
        Colour::Green,
        Colour::Red,
        Colour::Black,
    ];

    /// The name upstream's `EnumColour` serialises as (`light_blue`).
    pub fn name(self) -> &'static str {
        match self {
            Colour::White => "white",
            Colour::Orange => "orange",
            Colour::Magenta => "magenta",
            Colour::LightBlue => "light_blue",
            Colour::Yellow => "yellow",
            Colour::Lime => "lime",
            Colour::Pink => "pink",
            Colour::Gray => "gray",
            Colour::LightGray => "light_gray",
            Colour::Cyan => "cyan",
            Colour::Purple => "purple",
            Colour::Blue => "blue",
            Colour::Brown => "brown",
            Colour::Green => "green",
            Colour::Red => "red",
            Colour::Black => "black",
        }
    }

    /// A colour by its name, case-insensitively; none for another word.
    pub fn from_name(name: &str) -> Option<Colour> {
        let normal = name.trim().to_ascii_lowercase().replace(' ', "_");
        Colour::ALL
            .into_iter()
            .find(|colour| colour.name() == normal)
    }

    /// The colour of a dye item (`minecraft:red_dye`); none for another item.
    pub fn from_dye(item: &str) -> Option<Colour> {
        let path = item.strip_prefix("minecraft:")?;
        Colour::from_name(path.strip_suffix("_dye")?)
    }

    /// Mix two dyes for the colour-carrying grid recipe (upstream
    /// `EnumColour.mix`): equal dyes keep themselves, white follows the three
    /// carried 26.4.1 vanilla two-dye recipes (red→pink, blue→light_blue,
    /// gray→light_gray), otherwise the closest dye to the two colours' RGB
    /// average. The recipe itself refuses a mix equal to the incoming dye.
    pub fn mix(self, other: Colour) -> Option<Colour> {
        if self == other {
            return Some(self);
        }
        let with_white = |colour: Colour| match colour {
            Colour::Red => Colour::Pink,
            Colour::Blue => Colour::LightBlue,
            Colour::Gray => Colour::LightGray,
            other => other,
        };
        if self == Colour::White {
            return Some(with_white(other));
        }
        if other == Colour::White {
            return Some(with_white(self));
        }
        let a = self.rgb();
        let b = other.rgb();
        let avg = [
            (((a >> 16) & 0xff) + ((b >> 16) & 0xff)) as i32,
            (((a >> 8) & 0xff) + ((b >> 8) & 0xff)) as i32,
            ((a & 0xff) + (b & 0xff)) as i32,
        ];
        Colour::ALL.into_iter().min_by_key(|colour| {
            let v = colour.rgb();
            let d0 = (((v >> 16) & 0xff) as i32) * 2 - avg[0];
            let d1 = (((v >> 8) & 0xff) as i32) * 2 - avg[1];
            let d2 = ((v & 0xff) as i32) * 2 - avg[2];
            d0 * d0 + d1 * d1 + d2 * d2
        })
    }
}

/// A frequency: the three wool colours, left to right, and the optional
/// personal owner (upstream's `owner` UUID; `ownerName` is not carried, see
/// the notes). Equality includes the owner, as upstream's record does, so an
/// owned frequency is a different store from the public one on the same
/// colours.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Frequency {
    pub left: Colour,
    pub middle: Colour,
    pub right: Colour,
    pub owner: Option<u128>,
}

impl Frequency {
    /// `new Frequency()` upstream: white on white on white, unowned.
    pub const DEFAULT: Frequency = Frequency {
        left: Colour::White,
        middle: Colour::White,
        right: Colour::White,
        owner: None,
    };

    pub fn new(left: Colour, middle: Colour, right: Colour) -> Self {
        Frequency {
            left,
            middle,
            right,
            owner: None,
        }
    }

    /// This frequency made personal to `owner` (upstream `withOwner`).
    pub fn with_owner(self, owner: u128) -> Frequency {
        Frequency {
            owner: Some(owner),
            ..self
        }
    }

    /// This frequency back to public (upstream `withoutOwner`).
    pub fn without_owner(self) -> Frequency {
        Frequency {
            owner: None,
            ..self
        }
    }

    /// Whether this frequency is personal. Upstream also requires the owner
    /// name; the port keys on the uuid alone (recorded deviation).
    pub fn has_owner(self) -> bool {
        self.owner.is_some()
    }

    /// The three colours replaced, the owner kept (upstream `withColours`).
    pub fn with_colours(self, left: Colour, middle: Colour, right: Colour) -> Frequency {
        Frequency {
            left,
            middle,
            right,
            ..self
        }
    }

    /// Parse the store's/component's `left,middle,right` text, with an
    /// optional `@<owner uuid as 32 hex digits>` suffix for a personal
    /// frequency. The public form is unchanged.
    pub fn parse(text: &str) -> Option<Frequency> {
        let (colours, owner) = match text.split_once('@') {
            Some((colours, hex)) => {
                let hex = hex.trim().replace('-', "");
                if hex.len() != 32 {
                    return None;
                }
                (colours, Some(u128::from_str_radix(&hex, 16).ok()?))
            }
            None => (text, None),
        };
        let mut parts = colours.split(',');
        let left = Colour::from_name(parts.next()?)?;
        let middle = Colour::from_name(parts.next()?)?;
        let right = Colour::from_name(parts.next()?)?;
        if parts.next().is_some() {
            return None;
        }
        Some(Frequency {
            left,
            middle,
            right,
            owner,
        })
    }

    /// The `left,middle,right` text the store file and the item component
    /// use; an owned frequency appends `@<owner uuid as 32 hex digits>`.
    pub fn text(self) -> String {
        let colours = format!(
            "{},{},{}",
            self.left.name(),
            self.middle.name(),
            self.right.name()
        );
        match self.owner {
            Some(owner) => format!("{colours}@{owner:032x}"),
            None => colours,
        }
    }

    /// A player-facing label (`red / white / blue`), with the owner uuid
    /// appended for a personal frequency.
    pub fn label(self) -> String {
        match self.owner {
            Some(owner) => format!("{} (owner {owner:032x})", self.colours()),
            None => self.colours(),
        }
    }

    /// The three colour names, left to right (`red / white / blue`).
    pub fn colours(self) -> String {
        format!(
            "{} / {} / {}",
            self.left.name(),
            self.middle.name(),
            self.right.name()
        )
    }

    pub fn band(self, band: Band) -> Colour {
        match band {
            Band::Left => self.left,
            Band::Middle => self.middle,
            Band::Right => self.right,
        }
    }

    pub fn with(self, band: Band, colour: Colour) -> Frequency {
        match band {
            Band::Left => Frequency {
                left: colour,
                ..self
            },
            Band::Middle => Frequency {
                middle: colour,
                ..self
            },
            Band::Right => Frequency {
                right: colour,
                ..self
            },
        }
    }
}

/// One cell of the 3x3 crafting grid for the colour-carrying `recolour_recipe`
/// (upstream `ReColourRecipe.matches`/`assemble`, re-gated at ee172b7 where
/// `prepare_item_craft_result` exposes the grid in row order).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CraftCell {
    Empty,
    /// An ender chest, tank or pouch item with the frequency it carries.
    Ender(Frequency),
    Dye(Colour),
    Other,
}

/// Upstream `ReColourRecipe` over a 3x3 crafting grid in row order (nine
/// cells). `Some(frequency)` is the frequency the crafted item must carry;
/// `None` means the grid does not match and the vanilla result stays as it was.
///
/// One ender item sits above the bottom row; dyes strictly above it set the
/// left, middle or right band by column, mixing multiple dyes in one column;
/// any other occupied cell invalidates the recipe. The owner is kept.
pub fn recolour_craft(grid: &[CraftCell]) -> Option<Frequency> {
    if grid.len() != 9 {
        return None; // upstream canCraftInDimensions(3, 3)
    }
    let mut chest: Option<(usize, usize, Frequency)> = None;
    for (i, cell) in grid.iter().enumerate() {
        if let CraftCell::Ender(frequency) = *cell {
            if chest.is_some() {
                return None;
            }
            chest = Some((i % 3, i / 3, frequency));
        }
    }
    let (cx, cy, frequency) = chest?;
    if cy == 0 {
        return None; // upstream `chest.y == 0` refusal
    }
    let mut bands: [Option<Colour>; 3] = [None, None, None];
    for (i, cell) in grid.iter().enumerate() {
        let (x, y) = (i % 3, i / 3);
        if y >= cy {
            if i != cy * 3 + cx && *cell != CraftCell::Empty {
                return None;
            }
            continue;
        }
        match *cell {
            CraftCell::Empty => {}
            CraftCell::Dye(colour) => {
                let band = if x == cx {
                    1
                } else if x < cx {
                    0
                } else {
                    2
                };
                match bands[band] {
                    Some(prev) => {
                        let merged = prev.mix(colour)?;
                        if merged == colour {
                            return None; // upstream `merge == colour -> null`
                        }
                        bands[band] = Some(merged);
                    }
                    None => bands[band] = Some(colour),
                }
            }
            _ => return None,
        }
    }
    if bands.iter().all(Option::is_none) {
        return None;
    }
    let mut out = frequency;
    for (band, colour) in [Band::Left, Band::Middle, Band::Right]
        .into_iter()
        .zip(bands)
    {
        if let Some(colour) = colour {
            out = out.with(band, colour);
        }
    }
    Some(out)
}

/// The chest menu's own name: the frequency in words - the owner uuid included
/// for a personal frequency - unless it is the public default one, where the
/// block's own name stays the title. The menu title is the container's custom
/// name (`BaseContainerBlockEntity.getName`); the owner is what tells an owned
/// chest apart from a public chest of the same colours, the same rule the pouch
/// title uses.
#[must_use]
pub fn menu_name(frequency: Frequency) -> Option<String> {
    (frequency != Frequency::DEFAULT).then(|| format!("Ender Chest: {}", frequency.label()))
}

/// The pouch menu's title (`open_menu`'s own argument, so it is always set):
/// the item name with the frequency in words - the owner uuid included for a
/// personal frequency - or the plain name for the public default one. The
/// owner is what tells an owned pouch apart from a public pouch of the same
/// colours (the chest's `menu_name` carries it the same way).
#[must_use]
pub fn pouch_menu_title(frequency: Frequency) -> String {
    if frequency == Frequency::DEFAULT {
        "Ender Pouch".to_string()
    } else {
        format!("Ender Pouch: {}", frequency.label())
    }
}

impl Colour {
    /// The wool's own texture colour (`DyeColor.getTextureDiffuseColor`,
    /// `0xRRGGBB`, the values the pin's `DYES` table carries in
    /// `horizon-client-render/src/block_entity_render.rs`): what the chest
    /// renderer draws each frequency band with.
    pub fn rgb(self) -> u32 {
        match self {
            Colour::White => 0xF9_FFFE,
            Colour::Orange => 0xF9_801D,
            Colour::Magenta => 0xC7_4EBD,
            Colour::LightBlue => 0x3A_B3DA,
            Colour::Yellow => 0xFE_D83D,
            Colour::Lime => 0x80_C71F,
            Colour::Pink => 0xF3_8BAA,
            Colour::Gray => 0x47_4F52,
            Colour::LightGray => 0x9D_9D97,
            Colour::Cyan => 0x16_9C9C,
            Colour::Purple => 0x89_32B8,
            Colour::Blue => 0x3C_44AA,
            Colour::Brown => 0x83_5432,
            Colour::Green => 0x5E_7C16,
            Colour::Red => 0xB0_2E26,
            Colour::Black => 0x1D_1D21,
        }
    }
}

/// The chest's latch side, from its `facing` state property (the barrel
/// template's six directions).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Face {
    North,
    South,
    West,
    East,
    Up,
    Down,
}

impl Face {
    /// A `facing` property value; anything unknown reads as the barrel's
    /// default, north.
    pub fn from_name(name: &str) -> Face {
        match name {
            "south" => Face::South,
            "west" => Face::West,
            "east" => Face::East,
            "up" => Face::Up,
            "down" => Face::Down,
            _ => Face::North,
        }
    }

    /// The chest model's turn about y, in degrees, as the vanilla chest
    /// renderer turns it (`Direction.toYRot`: south 0, west 90, north 180,
    /// east 270; a vertical barrel facing has no horizontal turn).
    pub fn y_rot(self) -> f32 {
        match self {
            Face::South => 0.0,
            Face::West => 90.0,
            Face::North => 180.0,
            Face::East => 270.0,
            Face::Up | Face::Down => 0.0,
        }
    }
}

/// What the chest renderer draws for one frame: the frequency's three wool
/// colours, the latch side and whether the lid stands open.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ChestRender {
    /// The three bands' texture colours, left to right.
    pub bands: [u32; 3],
    pub facing: Face,
    pub open: bool,
}

/// The chest lid's x rotation, in radians, as vanilla's `ChestRenderer` sets
/// it on the lid and lock parts (`chest_lid_x_rot`): 0 closed, −90° fully open.
#[must_use]
pub fn lid_x_rot(open: bool) -> f32 {
    lid_x_rot_at(if open { 1.0 } else { 0.0 })
}

/// The lid's openness one tick later, as vanilla's `ChestLidController.tickLid`
/// (upstream's `MathHelper.approachLinear`) moves it: a tenth of the way
/// toward the target, never past it.
#[must_use]
pub fn lid_step(openness: f32, open: bool) -> f32 {
    let target = if open { 1.0 } else { 0.0 };
    if openness < target {
        (openness + 0.1).min(target)
    } else {
        (openness - 0.1).max(target)
    }
}

/// The lid's x rotation at an openness (0 closed, 1 open), in radians: vanilla's
/// cubic (`ChestModel.setupAnim`; upstream's `getRadianLidAngle`), 0 to −90°.
#[must_use]
pub fn lid_x_rot_at(openness: f32) -> f32 {
    let open = 1.0 - openness.clamp(0.0, 1.0);
    let open = 1.0 - open * open * open;
    -(open * std::f32::consts::FRAC_PI_2)
}

/// The chest renderer's inputs: the band colours of `frequency`, and the
/// latch side and lid state parsed from the block state text
/// (`enderstorage:ender_chest[facing=north,open=false]`, as
/// `block_state_string` writes it).
#[must_use]
pub fn chest_render(frequency: Frequency, state: &str) -> ChestRender {
    ChestRender {
        bands: [
            frequency.left.rgb(),
            frequency.middle.rgb(),
            frequency.right.rgb(),
        ],
        facing: Face::from_name(state_property(state, "facing").unwrap_or("north")),
        open: state_property(state, "open") == Some("true"),
    }
}

/// Property `key` of a block state text (`id[a=b,c=d]`), None when the state
/// has no such property.
#[must_use]
pub fn state_property<'a>(state: &'a str, key: &str) -> Option<&'a str> {
    let properties = state.split_once('[')?.1.strip_suffix(']')?;
    properties.split(',').find_map(|pair| {
        let (name, value) = pair.split_once('=')?;
        (name == key).then_some(value)
    })
}

/// Band `0..3`'s box on the chest's body, in texels (16 to a block), as
/// `BlockEntityDrawContext::cube` takes them: three 2-texel stripes stacked from
/// y 4 to 10, just outside the 14-wide chest model so no face z-fights it.
#[must_use]
pub fn band_box(band: usize) -> ([f32; 3], [f32; 3]) {
    let low = 4.0 + 2.0 * band as f32;
    ([0.5, low, 0.5], [15.5, low + 2.0, 15.5])
}

/// What the tank renderer draws for one frame: the frequency's three wool
/// colours and how much of the tank is full.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TankRender {
    /// The three rings' texture colours, bottom to top.
    pub bands: [u32; 3],
    /// The fluid's share of the tank: 0.0 empty, 1.0 full.
    pub level: f32,
}

/// The tank renderer's inputs: the ring colours of `frequency` and the fluid
/// level of `amount` millibuckets, clamped to the tank's capacity.
#[must_use]
pub fn tank_render(frequency: Frequency, amount: i32) -> TankRender {
    let kept = amount.clamp(0, TANK_CAPACITY);
    TankRender {
        bands: [
            frequency.left.rgb(),
            frequency.middle.rgb(),
            frequency.right.rgb(),
        ],
        level: kept as f32 / TANK_CAPACITY as f32,
    }
}

/// Ring `0..3`'s box around the tank's body, in texels (16 to a block), as
/// `BlockEntityDrawContext::cube` takes them: three 2-texel rings stacked from
/// y 5 to 13 with a texel between them, just outside the cauldron's 16-wide
/// walls so no face z-fights them. The rings carry side faces only - a ring's
/// top face would be a solid plate over the bowl.
#[must_use]
pub fn tank_band_box(band: usize) -> ([f32; 3], [f32; 3]) {
    let low = 5.0 + 3.0 * band as f32;
    ([-0.02, low, -0.02], [16.02, low + 2.0, 16.02])
}

/// The tank's fluid surface inside its bowl, in blocks (as
/// `BlockEntityDrawContext::fluid_box` takes them), at `level` (the 0..1 share
/// [`TankRender::level`] carries): None when empty. The bowl is 2..14 texels
/// wide over a floor at y 4, so the box rises from just above that floor
/// towards the rim at 16.
#[must_use]
pub fn tank_fluid_box(level: f32) -> Option<[f32; 6]> {
    let level = level.clamp(0.0, 1.0);
    if level <= 0.0 {
        return None;
    }
    let top = (4.0 + level * 12.0).min(15.99);
    Some([
        2.01 / 16.0,
        4.01 / 16.0,
        2.01 / 16.0,
        13.99 / 16.0,
        top / 16.0,
        13.99 / 16.0,
    ])
}

/// What a click with the personal item on a chest or tank does to its
/// frequency (upstream's selection-button branch in
/// `BlockEnderStorage.useItemOn`): sneaking with the personal item on an
/// owned frequency detaches it; the personal item on an unowned frequency
/// assigns it to `owner` (sneaking or not — upstream falls through to the
/// assign branch); anything else is not the button. The pin has no sub-hit,
/// so the whole-block click with the personal item in hand stands in for
/// the button (recorded deviation, as with the dye pads).
#[must_use]
pub fn personal_action(
    frequency: Frequency,
    held_personal: bool,
    sneaking: bool,
    owner: u128,
) -> Option<Frequency> {
    if sneaking && held_personal && frequency.has_owner() {
        Some(frequency.without_owner())
    } else if held_personal && !frequency.has_owner() {
        Some(frequency.with_owner(owner))
    } else {
        None
    }
}

/// Whether a config text turns anarchy mode on (upstream `anarchyMode`,
/// default false: "Causes chests to lose personal settings and drop the
/// diamond on break"). The port's registered config file is `key=value`
/// text; the CCL-ish `B:` type prefix upstream's file carries is accepted
/// too. A missing or unrecognised value leaves the default (public), and a
/// repeated key keeps its last value.
#[must_use]
pub fn anarchy_mode(text: &str) -> bool {
    let mut value = false;
    for line in text.lines() {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let Some((key, raw)) = line.split_once('=') else {
            continue;
        };
        let key = key.trim();
        let key = key.strip_prefix("B:").unwrap_or(key).trim();
        if key == "anarchyMode" {
            value = raw.trim() == "true";
        }
    }
    value
}

/// Upstream's default personal item (`EnderStorageConfig.personalItem`,
/// "The RegistryName for the Item to lock EnderChests and Tanks").
pub const DEFAULT_PERSONAL_ITEM: &str = "minecraft:diamond";

/// The configured personal item from a config text (upstream
/// `EnderStorageConfig.getPersonalItem`): the `personalItem` value when it
/// is a well-formed item id, else the diamond default. Upstream resolves
/// the id against the item registry and resets an unresolvable one (the
/// defaulted registry yields AIR, as does `minecraft:air` itself) to the
/// diamond; the shape check here covers the malformed half, and the glue
/// falls back to the diamond for an id this game does not know. The port's
/// file is `key=value` text and also accepts the CCL-ish `S:` spelling; a
/// repeated key keeps its last value.
#[must_use]
pub fn personal_item(text: &str) -> String {
    let mut value = DEFAULT_PERSONAL_ITEM.to_owned();
    for line in text.lines() {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let Some((key, raw)) = line.split_once('=') else {
            continue;
        };
        let key = key.trim();
        let key = key.strip_prefix("S:").unwrap_or(key).trim();
        if key == "personalItem" {
            value = valid_item_id(raw.trim()).unwrap_or_else(|| DEFAULT_PERSONAL_ITEM.to_owned());
        }
    }
    value
}

/// The configured chest size in slots (upstream `EnderStorageConfig`:
/// `item_storage_size`, "0 = 3x3, 1 = 3x9, 2 = 6x9, default = 1"). The port's
/// file is `key=value` text and also accepts the CCL-ish `I:` spelling; a
/// repeated key keeps its last value. Anything else — a missing key, an
/// unparseable value, or a mode outside 0..=2 (upstream indexes its sizes
/// array with the raw value and throws) — resets to the default 27: the
/// port clamps instead of crashing (recorded deviation).
#[must_use]
pub fn storage_size(text: &str) -> usize {
    let mut value = SLOTS;
    for line in text.lines() {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let Some((key, raw)) = line.split_once('=') else {
            continue;
        };
        let key = key.trim();
        let key = key.strip_prefix("I:").unwrap_or(key).trim();
        if key == "item_storage_size" {
            value = match raw.trim().parse::<i64>() {
                Ok(0) => 9,
                Ok(2) => MAX_SLOTS,
                _ => SLOTS,
            };
        }
    }
    value
}

/// The chest-menu rows for a slot count (9 slots per row, upstream's modes:
/// 9 -> 1, 27 -> 3, 54 -> 6).
#[must_use]
pub fn menu_rows(slots: usize) -> usize {
    (slots / 9).max(1)
}

/// Whether `raw` is a well-formed `<namespace>:<path>` item id other than
/// air; the resolved id when it is.
fn valid_item_id(raw: &str) -> Option<String> {
    let (namespace, path) = raw.split_once(':')?;
    let shape = |part: &str, extra: &str| {
        !part.is_empty()
            && part
                .chars()
                .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || extra.contains(c))
    };
    if path.contains(':')
        || !shape(namespace, "_.-")
        || !shape(path, "_./-")
        || raw == "minecraft:air"
    {
        return None;
    }
    Some(raw.to_owned())
}

/// The frequency a pouch takes when it is sneak-bound to a chest by
/// `player` (upstream `ItemEnderPouch.onItemUseFirst`): in anarchy mode a
/// frequency whose owner is absent or another player loses its owner; at
/// the default it is carried as-is.
#[must_use]
pub fn pouch_bind_frequency(frequency: Frequency, anarchy: bool, player: u128) -> Frequency {
    if anarchy && frequency.owner != Some(player) {
        frequency.without_owner()
    } else {
        frequency
    }
}

/// What a broken chest or tank drops in anarchy terms (upstream
/// `BlockEnderStorage.createItem`/`getDrops`): the item's frequency, and
/// whether one personal item is dropped beside it. In anarchy mode the
/// item is colours-only and an owned frequency also drops the personal
/// item; at the default the item carries the frequency as-is and nothing
/// extra drops.
#[must_use]
pub fn broken_drop_frequency(frequency: Frequency, anarchy: bool) -> (Frequency, bool) {
    if anarchy {
        (frequency.without_owner(), frequency.has_owner())
    } else {
        (frequency, false)
    }
}

/// The frequency a pick-blocked item carries (upstream
/// `BlockEnderStorage.getCloneItemStack` → `createItem`): the block's
/// frequency, colours-only in anarchy mode. Unlike a break, a pick never
/// drops the personal item beside it.
#[must_use]
pub fn pick_block_frequency(frequency: Frequency, anarchy: bool) -> Frequency {
    broken_drop_frequency(frequency, anarchy).0
}

/// One of the three colour bands.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Band {
    Left,
    Middle,
    Right,
}

impl Band {
    /// The band a dye click sets next (left, middle, right, left...).
    pub fn next(self) -> Band {
        match self {
            Band::Left => Band::Middle,
            Band::Middle => Band::Right,
            Band::Right => Band::Left,
        }
    }

    pub fn name(self) -> &'static str {
        match self {
            Band::Left => "left",
            Band::Middle => "middle",
            Band::Right => "right",
        }
    }

    pub fn index(self) -> u8 {
        match self {
            Band::Left => 0,
            Band::Middle => 1,
            Band::Right => 2,
        }
    }

    pub fn from_index(index: u8) -> Band {
        match index % 3 {
            1 => Band::Middle,
            2 => Band::Right,
            _ => Band::Left,
        }
    }
}

/// One item slot as the store persists it. The glue implements this for the
/// game's item stack (SNBT text); the tests use a string.
pub trait Slot: Clone + PartialEq {
    fn encode(&self) -> String;
    fn decode(text: &str) -> Option<Self>;
    /// The item this stack is, ignoring its count: two stacks with the same key
    /// are the same item, so their counts can be added and subtracted.
    fn key(&self) -> &str;
    /// The stack's size.
    fn count(&self) -> u32;
    /// The same item and components with `count`; `None` for 0.
    fn with_count(&self, count: u32) -> Option<Self>
    where
        Self: Sized;
}

/// The most one slot holds (a stack). A merge never writes more than this into
/// the store; what does not fit stays in the chest that inserted it.
pub const MAX_PER_SLOT: u32 = 64;

/// Every frequency's inventory, the world's truth. `slots` is the size this
/// launch declared for its chests (`item_storage_size` read at registration;
/// the default 27 until then): every entry is aligned to it by
/// [`Store::set_slots`] when a store written at another size loads.
#[derive(Clone, Debug)]
pub struct Store<T> {
    slots: usize,
    frequencies: BTreeMap<Frequency, Vec<Option<T>>>,
}

impl<T: Slot> PartialEq for Store<T> {
    /// Two stores are equal when they declare the same size and show the same
    /// slots per frequency (a decoded entry may physically hold indices past
    /// the declared size until the load-time align runs).
    fn eq(&self, other: &Self) -> bool {
        self.slots == other.slots
            && self.frequencies.len() == other.frequencies.len()
            && self
                .frequencies
                .keys()
                .all(|frequency| self.slots(*frequency) == other.slots(*frequency))
    }
}

impl<T: Slot> Default for Store<T> {
    fn default() -> Self {
        Store {
            slots: SLOTS,
            frequencies: BTreeMap::new(),
        }
    }
}

impl<T: Slot> Store<T> {
    pub fn new() -> Self {
        Store::default()
    }

    /// A store whose frequencies each hold `slots` slots (clamped to the
    /// largest upstream chest).
    pub fn with_slots(slots: usize) -> Self {
        Store {
            slots: slots.clamp(1, MAX_SLOTS),
            frequencies: BTreeMap::new(),
        }
    }

    /// The slot count every frequency shows in this store.
    pub fn slot_count(&self) -> usize {
        self.slots
    }

    /// Align every entry to `slots`, as upstream's `alignSize` does on load:
    /// growing pads with empties; shrinking compacts the non-empty stacks
    /// forward in order (dropping what no longer fits).
    pub fn set_slots(&mut self, slots: usize) {
        let slots = slots.clamp(1, MAX_SLOTS);
        for entry in self.frequencies.values_mut() {
            align_to(entry, slots);
        }
        self.slots = slots;
    }

    /// Whether this frequency has an entry (an empty entry still counts).
    pub fn contains(&self, frequency: Frequency) -> bool {
        self.frequencies.contains_key(&frequency)
    }

    /// The frequency's slots, `slot_count` long; empty when it has no entry.
    pub fn slots(&self, frequency: Frequency) -> Vec<Option<T>> {
        let mut out = self
            .frequencies
            .get(&frequency)
            .cloned()
            .unwrap_or_else(|| vec![None; self.slots]);
        out.resize(self.slots, None);
        out
    }

    pub fn set(&mut self, frequency: Frequency, slots: Vec<Option<T>>) {
        self.frequencies
            .insert(frequency, pad_to(&slots, self.slots));
    }

    /// The non-empty slots of a frequency.
    pub fn count(&self, frequency: Frequency) -> usize {
        self.frequencies.get(&frequency).map_or(0, |slots| {
            slots.iter().filter(|slot| slot.is_some()).count()
        })
    }

    /// The store file's text: a header, then one `f` line per frequency and
    /// one `i <slot> <snbt>` line per item.
    pub fn encode(&self) -> String {
        let mut out = String::from("# enderstorage 1\n");
        for (frequency, slots) in &self.frequencies {
            out.push_str("f ");
            out.push_str(&frequency.text());
            out.push('\n');
            for (index, slot) in slots.iter().enumerate() {
                if let Some(item) = slot {
                    out.push_str(&format!("i {index} {}\n", item.encode()));
                }
            }
        }
        out
    }

    /// Parse the store file; bad lines are skipped and reported.
    pub fn decode(text: &str) -> (Self, Vec<String>) {
        let mut store = Store::new();
        let mut warnings = Vec::new();
        let mut current = None;
        for (number, raw) in text.lines().enumerate() {
            let line = raw.trim_end_matches('\r').trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            if let Some(rest) = line.strip_prefix("f ") {
                match Frequency::parse(rest.trim()) {
                    Some(frequency) => {
                        store
                            .frequencies
                            .entry(frequency)
                            .or_insert_with(|| vec![None; MAX_SLOTS]);
                        current = Some(frequency);
                    }
                    None => {
                        warnings.push(format!(
                            "line {}: bad frequency {:?}",
                            number + 1,
                            rest.trim()
                        ));
                        current = None;
                    }
                }
                continue;
            }
            if let Some(rest) = line.strip_prefix("i ") {
                let Some(frequency) = current else {
                    warnings.push(format!("line {}: item before a frequency", number + 1));
                    continue;
                };
                let Some((index_text, item_text)) = rest.split_once(' ') else {
                    warnings.push(format!("line {}: item line without a slot", number + 1));
                    continue;
                };
                let Ok(index) = index_text.parse::<usize>() else {
                    warnings.push(format!("line {}: bad slot {:?}", number + 1, index_text));
                    continue;
                };
                if index >= MAX_SLOTS {
                    warnings.push(format!(
                        "line {}: slot {index} is past {MAX_SLOTS}",
                        number + 1
                    ));
                    continue;
                }
                match T::decode(item_text) {
                    Some(item) => {
                        if let Some(slots) = store.frequencies.get_mut(&frequency) {
                            slots[index] = Some(item);
                        }
                    }
                    None => warnings.push(format!("line {}: bad item {:?}", number + 1, item_text)),
                }
                continue;
            }
            warnings.push(format!("line {}: unknown line {line:?}", number + 1));
        }
        (store, warnings)
    }
}

/// How a tick's merge went.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Tick {
    /// The store was the truth; the chest took its slots.
    Adopted,
    /// The chest was the only copy of an unknown frequency; it filled the store.
    Bootstrapped,
    /// Slot-wise changes went both ways.
    Merged,
}

/// One chest's tick result.
#[derive(Clone, Debug, PartialEq)]
pub struct Synced<T> {
    pub items: Vec<Option<T>>,
    pub store_changed: bool,
    pub how: Tick,
}

/// Merge one chest's slots with the store. `snapshot` is what the chest held
/// after its previous tick; none on the first tick after it loads, when the
/// store (or, for an unknown frequency that has items, the chest) wins.
pub fn sync<T: Slot>(
    items: &[Option<T>],
    snapshot: Option<&[Option<T>]>,
    store: &mut Store<T>,
    frequency: Frequency,
) -> Synced<T> {
    let count = store.slot_count();
    let current = pad_to(items, count);
    let Some(snapshot) = snapshot else {
        let known = store.contains(frequency);
        if !known && current.iter().any(Option::is_some) {
            store.set(frequency, current.clone());
            return Synced {
                items: current,
                store_changed: true,
                how: Tick::Bootstrapped,
            };
        }
        let stored = store.slots(frequency);
        let store_changed = !known;
        if store_changed {
            store.set(frequency, stored.clone());
        }
        return Synced {
            items: stored,
            store_changed,
            how: Tick::Adopted,
        };
    };
    let snapshot = pad_to(snapshot, count);
    let mut stored = store.slots(frequency);
    let known = store.contains(frequency);
    let mut merged = current.clone();
    let mut changed = false;
    for index in 0..count {
        let (authoritative, shown) = merge_slot(
            snapshot[index].as_ref(),
            current[index].as_ref(),
            stored[index].as_ref(),
        );
        if authoritative != stored[index] {
            stored[index] = authoritative;
            changed = true;
        }
        merged[index] = shown;
    }
    if changed || !known {
        store.set(frequency, stored);
        changed = true;
    }
    Synced {
        items: merged,
        store_changed: changed,
        how: Tick::Merged,
    }
}

/// How far from a block a player without operator rights may still read it: the vanilla
/// block-interaction reach (4.5 blocks) plus slack, from the player's position to the block
/// centre. `/enderstorage info` names a frequency — the key that joins a public linked store — so
/// a remote read has to be an operator's.
pub const READ_REACH: f64 = 6.0;

/// Whether a command source may read the block at `pos`.
///
/// `operator` is the source's permission level reaching 2; a player below it may read only a
/// block within [`READ_REACH`], and a non-player source without it reads nothing.
#[must_use]
pub fn may_read(operator: bool, player: Option<[f64; 3]>, pos: [i32; 3]) -> bool {
    if operator {
        return true;
    }
    player.is_some_and(|player| {
        let centre = [
            f64::from(pos[0]) + 0.5,
            f64::from(pos[1]) + 0.5,
            f64::from(pos[2]) + 0.5,
        ];
        let distance_squared: f64 = (0..3)
            .map(|axis| (player[axis] - centre[axis]).powi(2))
            .sum();
        distance_squared <= READ_REACH * READ_REACH
    })
}

/// One slot's merge: the value the store should hold and the value the chest
/// should show.
///
/// `snap` is what this chest last saw, `local` what it holds now and `remote`
/// what the store holds now. A chest that did not touch the slot adopts the
/// store's value. A chest that did touch it is applied as a **count delta** on
/// top of the store's value, not as a new absolute value: two chests that each
/// withdraw 32 from one stack of 64 must subtract twice, and two that each
/// insert must add twice. Writing the local absolute value instead let the
/// second withdrawal land on the first's 32 and resurrect items.
///
/// A slot whose *item* changed (a hopper swapping a stack) is a replacement, not
/// a delta: one slot holds one item, so the local edit is the newer value. That
/// is the one case a mirrored slot cannot reconcile; the other chest's stack
/// stays in that chest and is offered again on its next tick.
fn merge_slot<T: Slot>(
    snap: Option<&T>,
    local: Option<&T>,
    remote: Option<&T>,
) -> (Option<T>, Option<T>) {
    if local == snap {
        // Untouched here: the store is the truth.
        return (remote.cloned(), remote.cloned());
    }
    let same_item = snap.is_some_and(|snap| local.is_none_or(|local| local.key() == snap.key()));
    if !same_item {
        return (local.cloned(), local.cloned());
    }
    let snap = snap.expect("same_item needs a snapshot");
    if remote.is_some_and(|remote| remote.key() != snap.key()) {
        // Another chest replaced the slot with a different item at the same
        // time: a tie. The local edit is the newer value.
        return (local.cloned(), local.cloned());
    }
    let base = remote.map_or(0, |remote| i64::from(remote.count()));
    let delta = local.map_or(0, |local| i64::from(local.count())) - i64::from(snap.count());
    let want = base + delta;
    let kept = want.clamp(0, i64::from(MAX_PER_SLOT));
    let item = local.unwrap_or(snap);
    let stored = item.with_count(u32::try_from(kept).unwrap_or(0));
    // What the chest shows: the store's value, or — when the edit does not fit
    // — the whole local stack, so an item is never destroyed by the merge.
    let shown = if want > kept {
        item.with_count(u32::try_from(want).unwrap_or(u32::MAX))
    } else {
        stored.clone()
    };
    (stored, shown)
}

/// Write a chest's locally changed slots to the store; whether it changed.
/// Nothing happens without a snapshot: the chest is then not authoritative.
pub fn commit<T: Slot>(
    items: &[Option<T>],
    snapshot: Option<&[Option<T>]>,
    store: &mut Store<T>,
    frequency: Frequency,
) -> bool {
    let Some(snapshot) = snapshot else {
        return false;
    };
    let count = store.slot_count();
    let current = pad_to(items, count);
    let snapshot = pad_to(snapshot, count);
    let mut stored = store.slots(frequency);
    let mut changed = false;
    for index in 0..count {
        let (authoritative, _shown) = merge_slot(
            snapshot[index].as_ref(),
            current[index].as_ref(),
            stored[index].as_ref(),
        );
        if authoritative != stored[index] {
            stored[index] = authoritative;
            changed = true;
        }
    }
    if changed {
        store.set(frequency, stored);
    }
    changed
}

/// Re-colour a chest: commit what it held to the old frequency, then show
/// the new frequency's inventory. Returns the new slots and whether the
/// store changed.
pub fn switch<T: Slot>(
    items: &[Option<T>],
    snapshot: Option<&[Option<T>]>,
    store: &mut Store<T>,
    from: Frequency,
    to: Frequency,
) -> (Vec<Option<T>>, bool) {
    let changed = commit(items, snapshot, store, from);
    (store.slots(to), changed)
}

/// `items`/`snapshot` padded or cut to `count`.
fn pad_to<T: Clone>(items: &[Option<T>], count: usize) -> Vec<Option<T>> {
    let mut out = items.to_vec();
    out.resize(count, None);
    out.truncate(count);
    out
}

/// `entry` aligned to `count` slots: padded when short, and when long the
/// non-empty stacks compacted forward in order (upstream's `alignSize`).
fn align_to<T: Clone>(entry: &mut Vec<Option<T>>, count: usize) {
    if entry.len() > count {
        let kept: Vec<Option<T>> = entry
            .iter()
            .filter(|slot| slot.is_some())
            .cloned()
            .collect();
        *entry = kept;
    }
    entry.resize(count, None);
}

// ---------------------------------------------------------------------------
// The ender tank (slice 2): one 16-bucket tank per frequency.
// ---------------------------------------------------------------------------

/// Upstream's `EnderLiquidStorage` capacity: 16 buckets, in millibuckets.
pub const TANK_CAPACITY: i32 = 16_000;
/// A bucket, in millibuckets.
pub const BUCKET: i32 = 1_000;
/// One tick's eject into one neighbour: upstream `ejectLiquid` drains 100 mB
/// from the shared tank per direction and keeps what the neighbour filled.
pub const EJECT_PER_TICK: i32 = 100;

/// Upstream `PressureState.update`: the tank is pressed while the strongest
/// neighbour signal is non-zero, flipped by the dial's invert flag
/// (`a_pressure = hasNeighborSignal(pos) != invert_redstone`).
pub fn tank_pressure(signal: i32, invert: bool) -> bool {
    (signal > 0) != invert
}

/// What one eject may move into one neighbour: the tick's [`EJECT_PER_TICK`]
/// cap, the tank's contents and the neighbour's room, whichever is smallest.
pub fn eject_amount(tank: &Tank, room: i32) -> i32 {
    if tank.is_empty() {
        return 0;
    }
    EJECT_PER_TICK.min(tank.amount).min(room.max(0))
}

/// Upstream `TileEnderTank.comparatorOutput`: what a comparator beside the tank
/// reads - `14 * amount / capacity`, plus one while it holds anything
/// (`+ (amount > 0 ? 1 : 0)`), so an empty tank is 0 and a full one 15.
pub fn tank_comparator(tank: &Tank) -> i32 {
    if tank.is_empty() {
        return 0;
    }
    14 * tank.amount / TANK_CAPACITY + 1
}

/// The dial's gesture. Upstream's dial is the sub-hit 4 button, which the pin
/// cannot address (`blocked(selection-subhit-region)`), so a sneaking click
/// with an empty hand is the substitute: anything else is not the dial.
pub fn dial_action(empty_hand: bool, sneaking: bool) -> bool {
    empty_hand && sneaking
}

/// The dial's action-bar label.
pub fn dial_label(invert: bool) -> &'static str {
    if invert {
        "Ender Tank redstone: inverted"
    } else {
        "Ender Tank redstone: normal"
    }
}

/// The dial's swing in degrees: upright at the normal setting, a quarter
/// turn when the dial inverts the redstone (upstream's `PressureState.invert`
/// turns the valve). The draw context rotates the arm by this about the hub.
pub fn dial_degrees(invert: bool) -> f32 {
    if invert { 90.0 } else { 0.0 }
}

/// The dial's arm, in texels, before the swing: a thin bar standing up from
/// the hub, just proud of the cauldron's south wall.
pub fn dial_arm_box() -> ([f32; 3], [f32; 3]) {
    ([7.5, 8.0, 16.4], [8.5, 13.5, 17.2])
}

/// The dial's hub, in texels: the fixed plate the arm turns on.
pub fn dial_base_box() -> ([f32; 3], [f32; 3]) {
    ([6.5, 6.5, 16.05], [9.5, 9.5, 16.8])
}

/// One fluid tank: a fluid id (`minecraft:water`, `minecraft:lava`, or a
/// mod's own) and its amount in millibuckets. Empty is no fluid and 0.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Tank {
    pub fluid: Option<String>,
    pub amount: i32,
}

impl Tank {
    pub const EMPTY: Tank = Tank {
        fluid: None,
        amount: 0,
    };

    /// A tank holding `amount` millibuckets of `fluid`, clamped to the
    /// capacity; an amount of 0 is empty.
    pub fn new(fluid: &str, amount: i32) -> Self {
        let mut tank = Tank {
            fluid: Some(fluid.to_owned()),
            amount,
        };
        tank.normalise();
        tank
    }

    pub fn is_empty(&self) -> bool {
        self.amount <= 0 || self.fluid.is_none()
    }

    /// How much of `fluid` this tank can still take: none for another fluid.
    pub fn room_for(&self, fluid: &str) -> i32 {
        if self.is_empty() {
            return TANK_CAPACITY;
        }
        if self.fluid.as_deref() == Some(fluid) {
            return (TANK_CAPACITY - self.amount).max(0);
        }
        0
    }

    /// Put up to `amount` of `fluid` in; answers what did not fit.
    #[cfg_attr(not(test), allow(dead_code))]
    pub fn push(&mut self, fluid: &str, amount: i32) -> i32 {
        let amount = amount.max(0);
        let room = self.room_for(fluid);
        let add = room.min(amount);
        if add > 0 {
            if self.is_empty() {
                self.fluid = Some(fluid.to_owned());
            }
            self.amount += add;
        }
        self.normalise();
        amount - add
    }

    /// Take up to `amount` out; answers what left.
    #[cfg_attr(not(test), allow(dead_code))]
    pub fn take(&mut self, amount: i32) -> i32 {
        let take = amount.max(0).min(self.amount.max(0));
        self.amount -= take;
        self.normalise();
        take
    }

    /// Keep the invariant: 0..=TANK_CAPACITY and no fluid without an amount.
    fn normalise(&mut self) {
        self.amount = self.amount.clamp(0, TANK_CAPACITY);
        if self.amount == 0 {
            self.fluid = None;
        }
    }
}

/// Every frequency's tank, the world's truth (upstream's liquid storage).
#[derive(Clone, Debug, Default, PartialEq)]
pub struct TankStore {
    tanks: BTreeMap<Frequency, Tank>,
}

impl TankStore {
    pub fn new() -> Self {
        TankStore::default()
    }

    /// Whether this frequency has an entry (an empty tank still counts).
    pub fn contains(&self, frequency: Frequency) -> bool {
        self.tanks.contains_key(&frequency)
    }

    /// The frequency's tank; empty when it has no entry.
    pub fn tank(&self, frequency: Frequency) -> Tank {
        self.tanks.get(&frequency).cloned().unwrap_or(Tank::EMPTY)
    }

    pub fn set(&mut self, frequency: Frequency, tank: Tank) {
        let mut tank = tank;
        tank.normalise();
        self.tanks.insert(frequency, tank);
    }

    /// The store file's text: a header, then one `t <frequency> <fluid|-> <mb>`
    /// line per frequency.
    pub fn encode(&self) -> String {
        let mut out = String::from("# enderstorage-tanks 1\n");
        for (frequency, tank) in &self.tanks {
            out.push_str(&format!(
                "t {} {} {}\n",
                frequency.text(),
                tank.fluid.as_deref().unwrap_or("-"),
                tank.amount
            ));
        }
        out
    }

    /// Parse the tank file; bad lines are skipped and reported.
    pub fn decode(text: &str) -> (Self, Vec<String>) {
        let mut store = TankStore::new();
        let mut warnings = Vec::new();
        for (number, raw) in text.lines().enumerate() {
            let line = raw.trim_end_matches('\r').trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let Some(rest) = line.strip_prefix("t ") else {
                warnings.push(format!("line {}: unknown line {line:?}", number + 1));
                continue;
            };
            let mut words = rest.split_whitespace();
            let (Some(frequency), Some(fluid), Some(amount), None) =
                (words.next(), words.next(), words.next(), words.next())
            else {
                warnings.push(format!("line {}: bad tank line {line:?}", number + 1));
                continue;
            };
            let Some(frequency) = Frequency::parse(frequency) else {
                warnings.push(format!("line {}: bad frequency {frequency:?}", number + 1));
                continue;
            };
            let Ok(amount) = amount.parse::<i32>() else {
                warnings.push(format!("line {}: bad amount {amount:?}", number + 1));
                continue;
            };
            let tank = if fluid == "-" {
                Tank::EMPTY
            } else {
                Tank::new(fluid, amount)
            };
            store.set(frequency, tank);
        }
        (store, warnings)
    }
}

/// One tank's tick result.
#[derive(Clone, Debug, PartialEq)]
pub struct SyncedTank {
    pub tank: Tank,
    pub store_changed: bool,
    pub how: Tick,
}

/// Merge one tank's fluid with the store, exactly as `sync` merges slots: on
/// the first tick the store wins (or an unknown frequency's non-empty tank
/// bootstraps it), afterwards a local change is written and a remote one is
/// adopted, with the local tank winning a tie.
pub fn sync_tank(
    tank: &Tank,
    snapshot: Option<&Tank>,
    store: &mut TankStore,
    frequency: Frequency,
) -> SyncedTank {
    let Some(snapshot) = snapshot else {
        let known = store.contains(frequency);
        if !known && !tank.is_empty() {
            store.set(frequency, tank.clone());
            return SyncedTank {
                tank: tank.clone(),
                store_changed: true,
                how: Tick::Bootstrapped,
            };
        }
        let stored = store.tank(frequency);
        let store_changed = !known;
        if store_changed {
            store.set(frequency, stored.clone());
        }
        return SyncedTank {
            tank: stored,
            store_changed,
            how: Tick::Adopted,
        };
    };
    let stored = store.tank(frequency);
    let known = store.contains(frequency);
    let (authoritative, shown) = merge_tank(snapshot, tank, &stored);
    let store_changed = authoritative != stored || !known;
    if store_changed {
        store.set(frequency, authoritative);
    }
    SyncedTank {
        tank: shown,
        store_changed,
        how: Tick::Merged,
    }
}

/// One tank's merge, as [`merge_slot`] does a slot: an untouched tank adopts
/// the store, an edited one is applied as an **amount delta** on top of it, so
/// two chests each bucketing out of one tank subtract twice. A different fluid
/// is a replacement (one tank holds one fluid), where the local value is newer.
fn merge_tank(snapshot: &Tank, local: &Tank, remote: &Tank) -> (Tank, Tank) {
    if local == snapshot {
        return (remote.clone(), remote.clone());
    }
    let same_fluid = local.is_empty() || local.fluid == snapshot.fluid;
    if !same_fluid || (!remote.is_empty() && remote.fluid != snapshot.fluid) {
        return (local.clone(), local.clone());
    }
    let base = i64::from(if remote.fluid == snapshot.fluid {
        remote.amount
    } else {
        0
    });
    let delta = i64::from(local.amount) - i64::from(snapshot.amount);
    let want = base + delta;
    let kept = want.clamp(0, i64::from(TANK_CAPACITY));
    let fluid = local.fluid.as_deref().or(snapshot.fluid.as_deref());
    let tank = |amount: i64| match fluid {
        Some(fluid) if amount > 0 => Tank::new(fluid, i32::try_from(amount).unwrap_or(i32::MAX)),
        _ => Tank::EMPTY,
    };
    let stored = tank(kept);
    let shown = if want > kept {
        tank(want)
    } else {
        stored.clone()
    };
    (stored, shown)
}

/// Write a tank's local change to the store; whether it changed. Nothing
/// happens without a snapshot: the tank is then not authoritative.
pub fn commit_tank(
    tank: &Tank,
    snapshot: Option<&Tank>,
    store: &mut TankStore,
    frequency: Frequency,
) -> bool {
    let Some(snapshot) = snapshot else {
        return false;
    };
    let stored = store.tank(frequency);
    let (authoritative, _shown) = merge_tank(snapshot, tank, &stored);
    if authoritative != stored {
        store.set(frequency, authoritative);
        return true;
    }
    false
}

/// Re-colour a tank: commit what it held to the old frequency, then show the
/// new frequency's tank.
pub fn switch_tank(
    tank: &Tank,
    snapshot: Option<&Tank>,
    store: &mut TankStore,
    from: Frequency,
    to: Frequency,
) -> (Tank, bool) {
    let changed = commit_tank(tank, snapshot, store, from);
    (store.tank(to), changed)
}

/// What one tank tick leaves in the block entity: the tank, and whether the
/// entity has to be written with it.
#[derive(Clone, Debug, PartialEq)]
pub struct TankWrite {
    /// The tank the entity holds after the tick.
    pub tank: Tank,
    /// The entity's saved compound has to take `tank` (it held another value).
    pub write: bool,
}

/// The tank a tick keeps and writes: `merged` unless the entity already holds
/// it. A snapshot is only ever the tank the entity holds, so the write and the
/// snapshot are one value. Recording a snapshot the entity does not hold would
/// make the next tick read the entity's old tank as a local change and apply
/// the difference to the store: a tank placed on a stocked frequency would
/// subtract the whole shared amount on its second tick.
pub fn tank_write(entity: &Tank, merged: Tank) -> TankWrite {
    TankWrite {
        write: entity != &merged,
        tank: merged,
    }
}

/// What one held stack leaves after a bucket swap: the count the hand keeps and
/// whether the produced bucket takes the hand's slot.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct BucketSwap {
    /// What the held slot keeps; 0 leaves it empty.
    pub kept: u32,
    /// The produced bucket goes into the hand's slot because nothing was left
    /// behind it.
    pub into_hand: bool,
}

/// One item of a held stack becomes a bucket (vanilla's
/// `ItemUtils.createFilledResult`): the stack keeps its other items and the
/// produced bucket goes to the inventory, unless the item was the last one, in
/// which case the bucket takes the hand's slot. None when the stack is empty.
pub fn bucket_swap(held_count: u32) -> Option<BucketSwap> {
    let kept = held_count.checked_sub(1)?;
    Some(BucketSwap {
        kept,
        into_hand: kept == 0,
    })
}

// ---------------------------------------------------------------------------
// The ender pouch (server-built menu over the same frequency store)
// ---------------------------------------------------------------------------

/// One stack as a pouch-menu click sees it: the item id and the count. Two
/// shapes with the same item stack together; components are the glue's
/// resource equality, not this plan's.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StackShape {
    pub item: String,
    pub count: u32,
}

/// What one click in the pouch's server-built menu moves. The glue executes
/// the move between the clicked slot, the cursor and (for a quick move) the
/// other side of the menu; this is only the decision.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PouchMove {
    Nothing,
    /// Take `amount` from the clicked slot onto the cursor.
    Take {
        amount: u32,
    },
    /// Put `amount` of the cursor into the clicked slot.
    Place {
        amount: u32,
    },
    /// Exchange the clicked slot's stack with the cursor's (or, for a
    /// number-key click, with the hotbar slot the button names).
    Swap,
    /// Shift-click: the glue routes it (menu slot to the player's inventory,
    /// inventory slot into the menu).
    QuickMove,
    /// Drop `amount` of the clicked slot into the world.
    Throw {
        amount: u32,
    },
    /// Creative clone: `amount` copies of the clicked stack onto the cursor.
    Clone {
        amount: u32,
    },
    /// Double-click: gather every matching stack onto the cursor.
    Gather,
}

/// Vanilla `ClickType` ids (`AbstractContainerMenu.clicked`).
pub const CLICK_PICKUP: i32 = 0;
pub const CLICK_QUICK_MOVE: i32 = 1;
pub const CLICK_SWAP: i32 = 2;
pub const CLICK_CLONE: i32 = 3;
pub const CLICK_THROW: i32 = 4;
pub const CLICK_QUICK_CRAFT: i32 = 5;
pub const CLICK_PICKUP_ALL: i32 = 6;

/// Decide one pouch-menu click. `right` is the mouse button (true for the
/// right button), `mode` the vanilla click-type id, `creative` whether the
/// player is in creative (clone only), and `max_stack` the clicked item's
/// stack size.
pub fn pouch_click(
    slot: Option<&StackShape>,
    cursor: Option<&StackShape>,
    right: bool,
    mode: i32,
    creative: bool,
    max_stack: u32,
) -> PouchMove {
    match mode {
        CLICK_PICKUP => match (slot, cursor) {
            (Some(held), None) => PouchMove::Take {
                amount: if right {
                    held.count.div_ceil(2)
                } else {
                    held.count
                },
            },
            (None, Some(carried)) => PouchMove::Place {
                amount: if right { 1 } else { carried.count },
            },
            (Some(held), Some(carried)) if held.item == carried.item => {
                let room = max_stack.saturating_sub(held.count);
                PouchMove::Place {
                    amount: (if right { 1 } else { room }).min(carried.count),
                }
            }
            (Some(_), Some(_)) => PouchMove::Swap,
            (None, None) => PouchMove::Nothing,
        },
        CLICK_QUICK_MOVE => {
            if slot.is_some() || cursor.is_some() {
                PouchMove::QuickMove
            } else {
                PouchMove::Nothing
            }
        }
        CLICK_SWAP => {
            if slot.is_some() || cursor.is_some() {
                PouchMove::Swap
            } else {
                PouchMove::Nothing
            }
        }
        CLICK_CLONE => match (slot, cursor) {
            (Some(_), None) if creative => PouchMove::Clone { amount: max_stack },
            _ => PouchMove::Nothing,
        },
        CLICK_THROW => match slot {
            Some(held) => PouchMove::Throw {
                amount: if right { held.count } else { 1 },
            },
            None => PouchMove::Nothing,
        },
        CLICK_PICKUP_ALL => {
            if slot.is_some() || cursor.is_some() {
                PouchMove::Gather
            } else {
                PouchMove::Nothing
            }
        }
        // QUICK_CRAFT (drag) and anything else: not executed (recorded gap).
        _ => PouchMove::Nothing,
    }
}

/// How much of each slot a gather (double-click) takes onto the cursor, in
/// slot order: matching items only, up to `room` in total.
pub fn gather_amounts(item: &str, room: u32, slots: &[Option<StackShape>]) -> Vec<u32> {
    let mut left = room;
    slots
        .iter()
        .map(|slot| match slot {
            Some(shape) if shape.item == item && left > 0 => {
                let take = shape.count.min(left);
                left -= take;
                take
            }
            _ => 0,
        })
        .collect()
}

/// How much of the cursor a click outside the menu throws: a left click the
/// whole stack, a right click one item (vanilla's outside click).
pub fn outside_throw_amount(cursor_count: u32, right: bool) -> u32 {
    if right {
        cursor_count.min(1)
    } else {
        cursor_count
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A stand-in for the game's item stack.
    #[derive(Clone, Debug, PartialEq, Eq)]
    struct It(&'static str);

    impl Slot for It {
        fn encode(&self) -> String {
            self.0.to_owned()
        }
        fn decode(text: &str) -> Option<Self> {
            let name: &'static str = Box::leak(text.to_owned().into_boxed_str());
            (!name.is_empty()).then_some(It(name))
        }
        fn key(&self) -> &str {
            self.0
        }
        fn count(&self) -> u32 {
            1
        }
        fn with_count(&self, count: u32) -> Option<Self> {
            (count > 0).then_some(It(self.0))
        }
    }

    /// A stack with a count, as a real item is: the merge works on counts.
    #[derive(Clone, Debug, PartialEq)]
    struct Stack {
        item: &'static str,
        count: u32,
    }

    impl Slot for Stack {
        fn encode(&self) -> String {
            format!("{} x{}", self.item, self.count)
        }
        fn decode(text: &str) -> Option<Self> {
            let (item, count) = text.rsplit_once(" x")?;
            Some(Stack {
                item: Box::leak(item.to_owned().into_boxed_str()),
                count: count.parse().ok()?,
            })
        }
        fn key(&self) -> &str {
            self.item
        }
        fn count(&self) -> u32 {
            self.count
        }
        fn with_count(&self, count: u32) -> Option<Self> {
            (count > 0).then_some(Stack {
                item: self.item,
                count,
            })
        }
    }

    fn stack(count: u32) -> Option<Stack> {
        (count > 0).then_some(Stack {
            item: "minecraft:diamond",
            count,
        })
    }

    fn stacks(entries: &[(usize, u32)]) -> Vec<Option<Stack>> {
        let mut slots = vec![None; SLOTS];
        for &(index, count) in entries {
            slots[index] = stack(count);
        }
        slots
    }

    #[test]
    fn only_an_operator_or_a_nearby_player_reads_a_frequency() {
        // The frequency is the key to a public linked store, so `/enderstorage info` answers a
        // player only when they can touch the block, and a non-player source only at level 2.
        let pos = [10, 64, 10];
        assert!(may_read(true, Some([500.0, 64.0, 500.0]), pos));
        assert!(may_read(false, Some([13.0, 64.5, 10.5]), pos));
        assert!(!may_read(false, Some([10.5, 64.5, 17.0]), pos));
        assert!(!may_read(false, None, pos));
        assert!(may_read(false, Some([10.5 + READ_REACH, 64.5, 10.5]), pos));
    }

    #[test]
    fn a_sibling_that_has_not_changed_adopts_the_committed_withdrawal() {
        // A chest's inventory is a copy of the frequency; a sibling keeps its copy between ticks.
        // The fix commits an access to the store at once and pushes the store's slots into every
        // loaded sibling, so this is what a sibling's next merge must see: the committed value,
        // never the stale stack it still held.
        let mut store = Store::new();
        store.set(RED, stacks(&[(0, 64)]));
        let before = stacks(&[(0, 64)]);
        assert!(commit(&vec![None; SLOTS], Some(&before), &mut store, RED));
        assert_eq!(store.slots(RED)[0], None);
        let sibling = sync(&before, Some(&before), &mut store, RED);
        assert_eq!(sibling.items[0], None, "the sibling hands out nothing");
        assert_eq!(store.slots(RED)[0], None);
    }

    #[test]
    fn two_chests_each_withdraw_from_one_shared_stack() {
        // The reviewer's case: both chests mirror a stack of 64 and each loses
        // 32 before its next sync. Both withdrawals are real (the players hold
        // them), so the store must go 64 -> 32 -> 0, not stay at 32.
        let mut store = Store::new();
        store.set(RED, stacks(&[(0, 64)]));
        let snapshot = stacks(&[(0, 64)]);

        let first = sync(&stacks(&[(0, 32)]), Some(&snapshot), &mut store, RED);
        assert_eq!(first.items[0], stack(32));
        assert_eq!(store.slots(RED)[0], stack(32));

        // The second chest still shows its own 64 and has just withdrawn 32.
        let second = sync(&stacks(&[(0, 32)]), Some(&snapshot), &mut store, RED);
        assert_eq!(
            store.slots(RED)[0],
            None,
            "the second withdrawal subtracts what the first left"
        );
        assert_eq!(second.items[0], None, "and both chests now show nothing");
        assert_eq!(
            first.items[0],
            stack(32),
            "the first chest's view is unchanged"
        );
    }

    #[test]
    fn two_chests_each_insert_into_one_shared_stack() {
        let mut store = Store::new();
        store.set(RED, stacks(&[(0, 10)]));
        let snapshot = stacks(&[(0, 10)]);
        let first = sync(&stacks(&[(0, 30)]), Some(&snapshot), &mut store, RED);
        assert_eq!(first.items[0], stack(30));
        // The other chest inserts its own 20 on top of the same stack.
        let second = sync(&stacks(&[(0, 30)]), Some(&snapshot), &mut store, RED);
        assert_eq!(
            store.slots(RED)[0],
            stack(50),
            "both insertions add: 10 + 20 + 20"
        );
        assert_eq!(second.items[0], stack(50), "the chest shows the sum");
    }

    #[test]
    fn an_insert_that_does_not_fit_is_kept_in_the_chest_not_destroyed() {
        // Two chests each put four more items on a stack of 60. The store fills
        // to its 64; the second four cannot fit, so that chest keeps them
        // visible instead of the merge destroying them.
        let mut store = Store::new();
        store.set(RED, stacks(&[(0, 60)]));
        let snapshot = stacks(&[(0, 60)]);
        let first = sync(&stacks(&[(0, 64)]), Some(&snapshot), &mut store, RED);
        assert_eq!(first.items[0], stack(64));
        assert_eq!(store.slots(RED)[0], stack(64));
        let second = sync(&stacks(&[(0, 64)]), Some(&snapshot), &mut store, RED);
        assert_eq!(store.slots(RED)[0], stack(64), "the store holds one stack");
        assert_eq!(
            second.items[0],
            stack(68),
            "the four that do not fit stay in the chest that inserted them"
        );
    }

    fn slot(name: &'static str) -> Option<It> {
        Some(It(name))
    }

    fn empty() -> Vec<Option<It>> {
        vec![None; SLOTS]
    }

    fn with(entries: &[(usize, &'static str)]) -> Vec<Option<It>> {
        let mut slots = empty();
        for &(index, name) in entries {
            slots[index] = slot(name);
        }
        slots
    }

    const RED: Frequency = Frequency {
        left: Colour::Red,
        middle: Colour::White,
        right: Colour::White,
        owner: None,
    };
    const BLUE: Frequency = Frequency {
        left: Colour::Blue,
        middle: Colour::Blue,
        right: Colour::Blue,
        owner: None,
    };

    #[test]
    fn colour_names_round_trip() {
        for colour in Colour::ALL {
            assert_eq!(Colour::from_name(colour.name()), Some(colour));
        }
        assert_eq!(Colour::from_name("Light_Blue"), Some(Colour::LightBlue));
        assert_eq!(Colour::from_name("light blue"), Some(Colour::LightBlue));
        assert_eq!(Colour::from_name("chartreuse"), None);
        assert_eq!(Colour::ALL.len(), 16);
    }

    #[test]
    fn dye_items_map_to_colours() {
        assert_eq!(Colour::from_dye("minecraft:red_dye"), Some(Colour::Red));
        assert_eq!(
            Colour::from_dye("minecraft:light_blue_dye"),
            Some(Colour::LightBlue)
        );
        assert_eq!(Colour::from_dye("minecraft:red_wool"), None);
        assert_eq!(Colour::from_dye("minecraft:stick"), None);
    }

    #[test]
    fn frequency_parse_and_text() {
        assert_eq!(
            Frequency::parse("white,white,white"),
            Some(Frequency::DEFAULT)
        );
        assert_eq!(
            Frequency::parse("red,light_blue,black"),
            Some(Frequency::new(
                Colour::Red,
                Colour::LightBlue,
                Colour::Black
            ))
        );
        assert_eq!(Frequency::parse("red,white"), None);
        assert_eq!(Frequency::parse("red,white,white,black"), None);
        assert_eq!(Frequency::parse("red,white,plaid"), None);
        assert_eq!(Frequency::DEFAULT.text(), "white,white,white");
        assert_eq!(RED.text(), "red,white,white");
        assert_eq!(RED.label(), "red / white / white");
    }

    #[test]
    fn the_menu_name_is_the_frequency_unless_it_is_the_default() {
        assert_eq!(menu_name(Frequency::DEFAULT), None);
        assert_eq!(
            menu_name(Frequency::new(
                Colour::Orange,
                Colour::Orange,
                Colour::Orange
            ))
            .as_deref(),
            Some("Ender Chest: orange / orange / orange")
        );
        assert_eq!(
            menu_name(Frequency::new(Colour::White, Colour::Blue, Colour::White)).as_deref(),
            Some("Ender Chest: white / blue / white")
        );
    }

    #[test]
    fn the_chest_title_names_the_owner_so_owned_and_public_differ() {
        let owner = 0x92e6929a00c0362a9283a73e1513fe86;
        let owned = Frequency::DEFAULT.with_owner(owner);
        assert_eq!(
            menu_name(owned),
            Some(format!(
                "Ender Chest: white / white / white (owner {owner:032x})"
            ))
        );
        assert_eq!(menu_name(Frequency::DEFAULT), None);
        assert_ne!(menu_name(owned), menu_name(Frequency::DEFAULT));
        let blue = Frequency::new(Colour::Blue, Colour::Blue, Colour::Blue);
        assert_eq!(
            menu_name(blue.with_owner(owner)),
            Some(format!(
                "Ender Chest: blue / blue / blue (owner {owner:032x})"
            ))
        );
        assert_ne!(menu_name(blue.with_owner(owner)), menu_name(blue));
    }

    #[test]
    fn the_pouch_title_is_the_frequency_unless_it_is_the_default() {
        assert_eq!(pouch_menu_title(Frequency::DEFAULT), "Ender Pouch");
        assert_eq!(
            pouch_menu_title(Frequency::new(Colour::Cyan, Colour::Cyan, Colour::Cyan)),
            "Ender Pouch: cyan / cyan / cyan"
        );
        assert_eq!(
            pouch_menu_title(Frequency::new(Colour::White, Colour::Blue, Colour::White)),
            "Ender Pouch: white / blue / white"
        );
    }

    #[test]
    fn the_pouch_title_names_the_owner_so_owned_and_public_differ() {
        let owner = 0x92e6929a00c0362a9283a73e1513fe86;
        let owned = Frequency::DEFAULT.with_owner(owner);
        assert_eq!(
            pouch_menu_title(owned),
            format!("Ender Pouch: white / white / white (owner {owner:032x})")
        );
        assert_eq!(pouch_menu_title(Frequency::DEFAULT), "Ender Pouch");
        assert_ne!(
            pouch_menu_title(owned),
            pouch_menu_title(Frequency::DEFAULT)
        );
        let blue = Frequency::new(Colour::Blue, Colour::Blue, Colour::Blue);
        assert_eq!(
            pouch_menu_title(blue.with_owner(owner)),
            format!("Ender Pouch: blue / blue / blue (owner {owner:032x})")
        );
        assert_ne!(
            pouch_menu_title(blue.with_owner(owner)),
            pouch_menu_title(blue)
        );
    }

    #[test]
    fn frequency_bands_and_cycle() {
        assert_eq!(Frequency::DEFAULT.band(Band::Left), Colour::White);
        let red_left = Frequency::DEFAULT.with(Band::Left, Colour::Red);
        assert_eq!(red_left.left, Colour::Red);
        assert_eq!(red_left.middle, Colour::White);
        let all = red_left
            .with(Band::Middle, Colour::Blue)
            .with(Band::Right, Colour::Black);
        assert_eq!(
            all,
            Frequency::new(Colour::Red, Colour::Blue, Colour::Black)
        );
        assert_eq!(Band::Left.next(), Band::Middle);
        assert_eq!(Band::Middle.next(), Band::Right);
        assert_eq!(Band::Right.next(), Band::Left);
        assert_eq!(Band::from_index(2), Band::Right);
        assert_eq!(Band::from_index(9), Band::Left);
        assert_eq!(Band::Left.name(), "left");
    }

    #[test]
    fn store_encode_decode_round_trip() {
        let mut store = Store::new();
        store.set(
            RED,
            with(&[(0, "minecraft:diamond"), (4, "minecraft:stone")]),
        );
        store.set(BLUE, empty());
        let text = store.encode();
        let (decoded, warnings) = Store::<It>::decode(&text);
        assert!(warnings.is_empty(), "{warnings:?}");
        assert_eq!(decoded, store);
        assert!(decoded.contains(RED));
        assert!(decoded.contains(BLUE));
        assert!(!decoded.contains(Frequency::DEFAULT));
        assert_eq!(decoded.count(RED), 2);
        assert_eq!(decoded.count(BLUE), 0);
    }

    #[test]
    fn store_decode_keeps_good_lines_and_warns() {
        let text = "\
# enderstorage 1
f red,white,white
i 0 minecraft:diamond
i 1 minecraft:stone
i 99 minecraft:gold_ingot
not a line
f plaid,white,white
f blue,blue,blue
";
        let (store, warnings) = Store::<It>::decode(text);
        assert_eq!(store.count(RED), 2);
        assert!(store.contains(BLUE));
        assert_eq!(store.count(BLUE), 0);
        assert_eq!(warnings.len(), 3, "{warnings:?}");
        assert!(warnings.iter().any(|w| w.contains("plaid")));
        assert!(warnings.iter().any(|w| w.contains("99")));
        assert!(warnings.iter().any(|w| w.contains("not a line")));
    }

    #[test]
    fn first_tick_adopts_the_store() {
        let mut store = Store::new();
        store.set(RED, with(&[(2, "minecraft:emerald")]));
        let synced = sync(&empty(), None, &mut store, RED);
        assert_eq!(synced.how, Tick::Adopted);
        assert!(!synced.store_changed);
        assert_eq!(synced.items, with(&[(2, "minecraft:emerald")]));
    }

    #[test]
    fn first_tick_bootstraps_an_unknown_frequency() {
        let mut store = Store::new();
        let items = with(&[(0, "minecraft:diamond")]);
        let synced = sync(&items, None, &mut store, RED);
        assert_eq!(synced.how, Tick::Bootstrapped);
        assert!(synced.store_changed);
        assert_eq!(synced.items, items);
        assert_eq!(store.slots(RED), items);
    }

    #[test]
    fn first_tick_adopts_a_known_empty_frequency() {
        let mut store = Store::new();
        store.set(RED, empty());
        let stale = with(&[(0, "minecraft:diamond")]);
        let synced = sync(&stale, None, &mut store, RED);
        assert_eq!(synced.how, Tick::Adopted);
        assert_eq!(synced.items, empty());
        assert_eq!(store.count(RED), 0);
    }

    #[test]
    fn tick_commits_a_local_change() {
        let mut store = Store::new();
        store.set(RED, empty());
        let snapshot = empty();
        let items = with(&[(3, "minecraft:diamond")]);
        let synced = sync(&items, Some(&snapshot), &mut store, RED);
        assert_eq!(synced.how, Tick::Merged);
        assert!(synced.store_changed);
        assert_eq!(synced.items, items);
        assert_eq!(store.count(RED), 1);
    }

    #[test]
    fn tick_adopts_a_remote_change() {
        let mut store = Store::new();
        store.set(RED, with(&[(1, "minecraft:gold_ingot")]));
        let snapshot = empty();
        let synced = sync(&empty(), Some(&snapshot), &mut store, RED);
        assert!(!synced.store_changed);
        assert_eq!(synced.items, with(&[(1, "minecraft:gold_ingot")]));
    }

    #[test]
    fn tick_merges_both_sides_per_slot() {
        let mut store = Store::new();
        store.set(RED, with(&[(1, "minecraft:gold_ingot")]));
        let snapshot = empty();
        let items = with(&[(0, "minecraft:diamond")]);
        let synced = sync(&items, Some(&snapshot), &mut store, RED);
        assert!(synced.store_changed);
        assert_eq!(
            synced.items,
            with(&[(0, "minecraft:diamond"), (1, "minecraft:gold_ingot")])
        );
        assert_eq!(store.count(RED), 2);
    }

    #[test]
    fn tick_local_wins_the_same_slot() {
        let mut store = Store::new();
        store.set(RED, with(&[(0, "minecraft:gold_ingot")]));
        let snapshot = empty();
        let items = with(&[(0, "minecraft:diamond")]);
        let synced = sync(&items, Some(&snapshot), &mut store, RED);
        assert!(synced.store_changed);
        assert_eq!(synced.items, with(&[(0, "minecraft:diamond")]));
        assert_eq!(store.slots(RED), with(&[(0, "minecraft:diamond")]));
    }

    #[test]
    fn switch_commits_the_old_frequency() {
        let mut store = Store::new();
        store.set(BLUE, with(&[(0, "minecraft:emerald")]));
        let snapshot = empty();
        let items = with(&[(0, "minecraft:diamond")]);
        let (new_items, changed) = switch(&items, Some(&snapshot), &mut store, RED, BLUE);
        assert!(changed);
        assert_eq!(store.slots(RED), items);
        assert_eq!(new_items, with(&[(0, "minecraft:emerald")]));
    }

    #[test]
    fn switch_to_an_unknown_frequency_is_empty() {
        let mut store = Store::new();
        store.set(RED, with(&[(0, "minecraft:diamond")]));
        let (new_items, changed) = switch(&empty(), None, &mut store, RED, BLUE);
        assert!(!changed);
        assert_eq!(new_items, empty());
        assert_eq!(store.count(RED), 1);
    }

    #[test]
    fn commit_without_a_snapshot_is_a_no_op() {
        let mut store = Store::new();
        let items = with(&[(0, "minecraft:diamond")]);
        assert!(!commit(&items, None, &mut store, RED));
        assert!(!store.contains(RED));
    }

    #[test]
    fn short_and_long_item_lists_are_padded_and_cut() {
        let mut store = Store::new();
        let synced = sync(&[slot("minecraft:diamond")], None, &mut store, RED);
        assert_eq!(synced.items.len(), SLOTS);
        assert_eq!(synced.items[0], slot("minecraft:diamond"));
        let mut long = empty();
        long.push(slot("minecraft:extra"));
        long.push(slot("minecraft:extra"));
        let synced = sync(&long, Some(&empty()), &mut store, RED);
        assert_eq!(synced.items.len(), SLOTS);
    }

    #[test]
    fn owned_frequency_text_round_trip() {
        // Upstream's Frequency record carries (colours, owner, ownerName); the
        // port's text form keeps the public "l,m,r" unchanged and appends the
        // owner uuid as 32 hex digits after '@'.
        let owned = RED.with_owner(42);
        assert!(owned.has_owner());
        assert_eq!(owned.owner, Some(42));
        assert_eq!(
            owned.text(),
            "red,white,white@0000000000000000000000000000002a"
        );
        assert_eq!(
            Frequency::parse("red,white,white@0000000000000000000000000000002a"),
            Some(owned)
        );
        assert_eq!(
            Frequency::parse("red,white,white"),
            Some(RED),
            "the public text form is unchanged"
        );
        assert_eq!(RED.owner, None);
        assert!(!RED.has_owner());
        assert_eq!(RED.without_owner(), RED);
        assert_eq!(owned.without_owner(), RED);
        assert_eq!(
            owned.label(),
            "red / white / white (owner 0000000000000000000000000000002a)"
        );
        assert_eq!(Frequency::parse("red,white,white@xyz"), None);
        assert_eq!(Frequency::parse("red,white,white@2a"), None);
        assert_eq!(
            Frequency::parse("red,white,white@0000000000000000000000000000002a,extra"),
            None
        );
        // A recolour keeps the owner (upstream withColours preserves it).
        assert_eq!(owned.with(Band::Middle, Colour::Blue).owner, Some(42));
        assert_eq!(
            owned.with_colours(Colour::Blue, Colour::Blue, Colour::Blue),
            Frequency::new(Colour::Blue, Colour::Blue, Colour::Blue).with_owner(42)
        );
    }

    #[test]
    fn personal_action_matrix() {
        // Upstream BlockEnderStorage.useItemOn selection button: a personal
        // item on an unowned frequency assigns (sneak or not); sneak+personal
        // on an owned frequency detaches; anything else is not the button.
        let owned = RED.with_owner(7);
        assert_eq!(personal_action(RED, true, false, 7), Some(owned));
        assert_eq!(personal_action(RED, true, true, 7), Some(owned));
        assert_eq!(personal_action(owned, true, true, 7), Some(RED));
        assert_eq!(
            personal_action(owned, true, true, 99),
            Some(RED),
            "anyone sneaking detaches, upstream checks no identity"
        );
        assert_eq!(
            personal_action(owned, true, false, 7),
            None,
            "not sneaking on an owned frequency opens it"
        );
        assert_eq!(personal_action(RED, false, false, 7), None);
        assert_eq!(personal_action(owned, false, true, 7), None);
        assert_eq!(personal_action(RED, false, true, 7), None);
    }

    #[test]
    fn anarchy_mode_parses_key_value_and_defaults_public() {
        // Upstream default is false (EnderStorageConfig `anarchyMode`); the
        // port's registered config file is key=value text, and the CCL-ish
        // `B:` spelling is accepted too. Anything else leaves the default.
        assert!(!anarchy_mode(""));
        assert!(!anarchy_mode("anarchyMode=false\n"));
        assert!(anarchy_mode("anarchyMode=true\n"));
        assert!(anarchy_mode("# comment\nB:anarchyMode = true\n"));
        assert!(!anarchy_mode("anarchyMode=perhaps\n"));
        assert!(!anarchy_mode("personalItem=minecraft:emerald\n"));
        assert!(
            anarchy_mode("anarchyMode=false\nanarchyMode=true\n"),
            "a repeated key keeps its last value"
        );
    }

    #[test]
    fn personal_item_parses_key_and_defaults_to_the_diamond() {
        // Upstream EnderStorageConfig: `personalItem` defaults to
        // "minecraft:diamond"; getPersonalItem resets an id that does not
        // resolve (AIR from the defaulted registry) to the diamond. The
        // port's key=value text also accepts the CCL-ish `S:` spelling;
        // anything malformed leaves the default, last value wins.
        assert_eq!(personal_item(""), "minecraft:diamond");
        assert_eq!(
            personal_item("personalItem=minecraft:emerald\n"),
            "minecraft:emerald"
        );
        assert_eq!(
            personal_item("personalItem = minecraft:emerald\n"),
            "minecraft:emerald"
        );
        assert_eq!(
            personal_item("# comment\nS:personalItem=minecraft:gold_ingot\n"),
            "minecraft:gold_ingot"
        );
        assert_eq!(
            personal_item("personalItem=minecraft:diamond\npersonalItem=minecraft:emerald\n"),
            "minecraft:emerald",
            "a repeated key keeps its last value"
        );
        assert_eq!(
            personal_item("anarchyMode=true\n"),
            "minecraft:diamond",
            "unrelated keys leave the default"
        );
        for invalid in [
            "personalItem=\n",
            "personalItem=emerald\n",
            "personalItem=minecraft:\n",
            "personalItem=:diamond\n",
            "personalItem=Minecraft:Diamond\n",
            "personalItem=minecraft:di mond\n",
            "personalItem=minecraft:diamond:extra\n",
            "personalItem=minecraft:air\n",
        ] {
            assert_eq!(
                personal_item(invalid),
                "minecraft:diamond",
                "{invalid:?} resets to the default"
            );
        }
    }

    #[test]
    fn storage_size_parses_modes_and_clamps_to_the_default() {
        // Upstream EnderStorageConfig: `item_storage_size` (0 = 3x3, 1 = 3x9,
        // 2 = 6x9, default 1). The port's file is `key=value` text and also
        // accepts the CCL-ish `I:` spelling; anything else (including the
        // out-of-range values upstream crashes on) leaves the default, and a
        // repeated key keeps its last value.
        assert_eq!(storage_size(""), 27);
        assert_eq!(storage_size("item_storage_size=0\n"), 9);
        assert_eq!(storage_size("item_storage_size=1\n"), 27);
        assert_eq!(storage_size("item_storage_size=2\n"), 54);
        assert_eq!(storage_size("item_storage_size = 2\n"), 54);
        assert_eq!(storage_size("# comment\nI:item_storage_size=0\n"), 9);
        assert_eq!(
            storage_size("item_storage_size=2\nitem_storage_size=0\n"),
            9,
            "a repeated key keeps its last value"
        );
        assert_eq!(storage_size("anarchyMode=true\n"), 27, "unrelated keys");
        for invalid in [
            "item_storage_size=\n",
            "item_storage_size=3\n",
            "item_storage_size=-1\n",
            "item_storage_size=abc\n",
            "item_storage_size=1.0\n",
        ] {
            assert_eq!(
                storage_size(invalid),
                27,
                "{invalid:?} resets to the default"
            );
        }
        assert_eq!(menu_rows(9), 1);
        assert_eq!(menu_rows(27), 3);
        assert_eq!(menu_rows(54), 6);
    }

    #[test]
    fn a_store_at_fifty_four_slots_round_trips_slot_fifty_three() {
        // Upstream mode 2 (`item_storage_size=2`): each frequency's inventory
        // is 6x9, so slot 53 is a real slot the merge and the store file keep.
        let mut store = Store::with_slots(54);
        assert_eq!(store.slot_count(), 54);
        let mut at_fifty_three = vec![None; 54];
        at_fifty_three[53] = slot("minecraft:diamond");
        store.set(RED, at_fifty_three);
        let synced = sync(&empty(), None, &mut store, RED);
        assert_eq!(synced.items.len(), 54);
        assert_eq!(synced.items[53], slot("minecraft:diamond"));
        let text = store.encode();
        let (decoded, warnings) = Store::<It>::decode(&text);
        assert!(warnings.is_empty(), "{warnings:?}");
        let mut decoded = decoded;
        decoded.set_slots(54);
        assert_eq!(decoded.slot_count(), 54);
        assert_eq!(decoded.slots(RED)[53], slot("minecraft:diamond"));
    }

    #[test]
    fn shrinking_the_store_compacts_non_empty_slots_upstream_align_size() {
        // Upstream alignSize on load: a smaller configured size compacts the
        // non-empty stacks forward in order; a larger one pads with empties.
        let mut store = Store::with_slots(54);
        let mut wide = vec![None; 54];
        wide[30] = slot("minecraft:stone");
        wide[53] = slot("minecraft:diamond");
        store.set(RED, wide);
        store.set_slots(9);
        assert_eq!(store.slot_count(), 9);
        assert_eq!(store.slots(RED), {
            let mut wanted = vec![None; 9];
            wanted[0] = slot("minecraft:stone");
            wanted[1] = slot("minecraft:diamond");
            wanted
        });
        store.set_slots(27);
        assert_eq!(store.slot_count(), 27);
        assert_eq!(store.slots(RED).len(), 27);
        assert_eq!(store.slots(RED)[0], slot("minecraft:stone"));
        assert_eq!(store.slots(RED)[1], slot("minecraft:diamond"));
    }

    #[test]
    fn anarchy_pouch_bind_strips_only_another_owners_frequency() {
        // Upstream ItemEnderPouch.onItemUseFirst: in anarchy mode a bind
        // drops the owner unless it is the binding player; at the default
        // (anarchy off) the pouch carries the chest frequency as-is.
        let owned_other = RED.with_owner(99);
        let owned_self = RED.with_owner(7);
        assert_eq!(pouch_bind_frequency(owned_other, false, 7), owned_other);
        assert_eq!(pouch_bind_frequency(owned_other, true, 7), RED);
        assert_eq!(pouch_bind_frequency(owned_self, true, 7), owned_self);
        assert_eq!(pouch_bind_frequency(RED, true, 7), RED);
    }

    #[test]
    fn a_pick_block_takes_the_frequency_and_anarchy_strips_the_owner() {
        // Upstream BlockEnderStorage.getCloneItemStack/createItem: the picked
        // item carries the block's frequency as-is at the default, and in
        // anarchy mode it is colours-only (no personal item drops on a pick).
        let owned = RED.with_owner(7);
        assert_eq!(pick_block_frequency(owned, false), owned);
        assert_eq!(pick_block_frequency(owned, true), RED);
        assert_eq!(pick_block_frequency(RED, true), RED);
        assert_eq!(pick_block_frequency(RED, false), RED);
    }

    #[test]
    fn anarchy_break_strips_owner_and_drops_the_personal_item() {
        // Upstream BlockEnderStorage.createItem/getDrops: in anarchy mode
        // the dropped item is colours-only, and an owned frequency also
        // drops one personal item; at the default nothing changes.
        let owned = RED.with_owner(7);
        assert_eq!(broken_drop_frequency(owned, false), (owned, false));
        assert_eq!(broken_drop_frequency(owned, true), (RED, true));
        assert_eq!(broken_drop_frequency(RED, true), (RED, false));
        assert_eq!(broken_drop_frequency(RED, false), (RED, false));
    }

    #[test]
    fn owned_and_public_same_colours_are_distinct_stores() {
        // The record equality upstream keys its manager on includes the owner,
        // so the owned store and the public store of the same colours diverge.
        let owned = RED.with_owner(42);
        let mut store = Store::new();
        store.set(RED, with(&[(0, "minecraft:diamond")]));
        store.set(owned, with(&[(0, "minecraft:gold_ingot")]));
        assert_eq!(store.slots(RED), with(&[(0, "minecraft:diamond")]));
        assert_eq!(store.slots(owned), with(&[(0, "minecraft:gold_ingot")]));
        let text = store.encode();
        assert!(text.contains("f red,white,white\n"), "{text}");
        assert!(
            text.contains("f red,white,white@0000000000000000000000000000002a\n"),
            "{text}"
        );
        let (decoded, warnings) = Store::<It>::decode(&text);
        assert!(warnings.is_empty(), "{warnings:?}");
        assert_eq!(decoded, store);
    }

    #[test]
    fn owned_and_public_tanks_are_distinct() {
        let owned = RED.with_owner(42);
        let mut tanks = TankStore::new();
        tanks.set(RED, Tank::new("minecraft:water", 3_000));
        tanks.set(owned, Tank::new("minecraft:water", 4_000));
        assert_eq!(tanks.tank(RED).amount, 3_000);
        assert_eq!(tanks.tank(owned).amount, 4_000);
        let text = tanks.encode();
        let (decoded, warnings) = TankStore::decode(&text);
        assert!(warnings.is_empty(), "{warnings:?}: {text}");
        assert_eq!(decoded, tanks);
    }
}

#[cfg(test)]
mod tank_tests {
    use super::*;

    const RED: Frequency = Frequency {
        left: Colour::Red,
        middle: Colour::White,
        right: Colour::White,
        owner: None,
    };
    const BLUE: Frequency = Frequency {
        left: Colour::Blue,
        middle: Colour::Blue,
        right: Colour::Blue,
        owner: None,
    };

    fn water(amount: i32) -> Tank {
        Tank::new("minecraft:water", amount)
    }

    #[test]
    fn two_tanks_each_bucket_out_of_one_shared_tank() {
        // The same conflict `two_chests_each_withdraw_from_one_shared_stack`
        // covers, on the fluid side: each chest's tank lost a bucket before its
        // sync, so the store must drop two.
        let mut store = TankStore::new();
        store.set(RED, water(4_000));
        let snapshot = water(4_000);
        let first = sync_tank(&water(3_000), Some(&snapshot), &mut store, RED);
        assert_eq!(first.tank, water(3_000));
        assert_eq!(store.tank(RED), water(3_000));
        let second = sync_tank(&water(3_000), Some(&snapshot), &mut store, RED);
        assert_eq!(store.tank(RED), water(2_000), "both buckets are subtracted");
        assert_eq!(second.tank, water(2_000));
    }

    #[test]
    fn two_tanks_each_fill_one_shared_tank() {
        let mut store = TankStore::new();
        store.set(RED, water(1_000));
        let snapshot = water(1_000);
        let first = sync_tank(&water(2_000), Some(&snapshot), &mut store, RED);
        assert_eq!(first.tank, water(2_000));
        let second = sync_tank(&water(2_000), Some(&snapshot), &mut store, RED);
        assert_eq!(store.tank(RED), water(3_000), "both buckets are added");
        assert_eq!(second.tank, water(3_000));
    }

    #[test]
    fn a_tank_clamps_to_its_capacity() {
        assert_eq!(Tank::new("minecraft:water", 20_000).amount, TANK_CAPACITY);
        assert_eq!(Tank::new("minecraft:water", -5), Tank::EMPTY);
        assert!(Tank::EMPTY.is_empty());
        assert_eq!(Tank::EMPTY.room_for("minecraft:water"), TANK_CAPACITY);
    }

    #[test]
    fn push_and_take_respect_the_fluid() {
        let mut tank = water(15_500);
        assert_eq!(tank.room_for("minecraft:lava"), 0);
        assert_eq!(tank.push("minecraft:lava", BUCKET), BUCKET);
        assert_eq!(tank.push("minecraft:water", BUCKET), 500);
        assert_eq!(tank.amount, TANK_CAPACITY);
        assert_eq!(tank.take(BUCKET), BUCKET);
        assert_eq!(tank.amount, TANK_CAPACITY - BUCKET);
        assert_eq!(tank.take(TANK_CAPACITY), TANK_CAPACITY - BUCKET);
        assert!(tank.is_empty());
        assert_eq!(tank.fluid, None);
    }

    #[test]
    fn tank_store_round_trips_and_warns() {
        let mut store = TankStore::new();
        store.set(RED, water(3_000));
        store.set(BLUE, Tank::EMPTY);
        let text = store.encode();
        let (decoded, warnings) = TankStore::decode(&text);
        assert!(warnings.is_empty(), "{warnings:?}");
        assert_eq!(decoded, store);
        assert!(decoded.contains(BLUE));
        assert_eq!(decoded.tank(RED), water(3_000));

        let (partial, warnings) = TankStore::decode(
            "# enderstorage-tanks 1\nt red,white,white minecraft:water 1000\n\
             t plaid,white,white minecraft:water 1\nnot a line\nt blue,blue,blue minecraft:water x\n",
        );
        assert_eq!(partial.tank(RED), water(1_000));
        assert_eq!(warnings.len(), 3, "{warnings:?}");
    }

    #[test]
    fn first_tank_tick_adopts_the_store() {
        let mut store = TankStore::new();
        store.set(RED, water(4_000));
        let synced = sync_tank(&Tank::EMPTY, None, &mut store, RED);
        assert_eq!(synced.how, Tick::Adopted);
        assert!(!synced.store_changed);
        assert_eq!(synced.tank, water(4_000));
    }

    #[test]
    fn first_tank_tick_bootstraps_an_unknown_frequency() {
        let mut store = TankStore::new();
        let synced = sync_tank(&water(2_000), None, &mut store, RED);
        assert_eq!(synced.how, Tick::Bootstrapped);
        assert!(synced.store_changed);
        assert_eq!(store.tank(RED), water(2_000));
    }

    #[test]
    fn tank_tick_commits_a_local_change() {
        let mut store = TankStore::new();
        store.set(RED, Tank::EMPTY);
        let synced = sync_tank(&water(1_000), Some(&Tank::EMPTY), &mut store, RED);
        assert_eq!(synced.how, Tick::Merged);
        assert!(synced.store_changed);
        assert_eq!(store.tank(RED), water(1_000));
    }

    #[test]
    fn tank_tick_adopts_a_remote_change() {
        let mut store = TankStore::new();
        store.set(RED, Tank::EMPTY);
        let synced = sync_tank(&water(1_000), Some(&water(1_000)), &mut store, RED);
        assert!(!synced.store_changed);
        assert_eq!(synced.tank, Tank::EMPTY);
    }

    #[test]
    fn tank_tick_applies_a_local_change_as_a_delta() {
        let mut store = TankStore::new();
        store.set(RED, water(3_000));
        // This chest's tank went 500 -> 1,000 (a +500 insert) while the store
        // moved to 3,000: the insert is added, not written over the store.
        let synced = sync_tank(&water(1_000), Some(&water(500)), &mut store, RED);
        assert!(synced.store_changed);
        assert_eq!(synced.tank, water(3_500));
        assert_eq!(store.tank(RED), water(3_500));
    }

    #[test]
    fn tank_switch_commits_the_old_frequency() {
        let mut store = TankStore::new();
        store.set(BLUE, water(5_000));
        let (tank, changed) = switch_tank(&water(1_000), Some(&Tank::EMPTY), &mut store, RED, BLUE);
        assert!(changed);
        assert_eq!(store.tank(RED), water(1_000));
        assert_eq!(tank, water(5_000));
    }

    #[test]
    fn tank_commit_without_a_snapshot_is_a_no_op() {
        let mut store = TankStore::new();
        assert!(!commit_tank(&water(1_000), None, &mut store, RED));
        assert!(!store.contains(RED));
    }

    #[test]
    fn a_tank_the_entity_does_not_hold_is_written_with_its_snapshot() {
        // A tank placed from an item adopts the store's 4,000 mB while its own compound still
        // holds nothing: the tick must write it. Keeping a snapshot of a tank the entity does
        // not hold makes the next tick read the empty tank and subtract the 4,000 from the
        // store, which erases the shared fluid.
        let adopted = tank_write(&Tank::EMPTY, water(4_000));
        assert!(
            adopted.write,
            "the entity's empty tank is not the shown one"
        );
        assert_eq!(adopted.tank, water(4_000));
        let unchanged = tank_write(&water(4_000), water(4_000));
        assert!(!unchanged.write);
        assert_eq!(unchanged.tank, water(4_000));
        let emptied = tank_write(&water(1_000), Tank::EMPTY);
        assert!(emptied.write);
        assert_eq!(emptied.tank, Tank::EMPTY);
    }

    #[test]
    fn a_bucket_swap_keeps_the_rest_of_the_stack() {
        // Eight empty buckets: one becomes the filled bucket, seven stay in the hand.
        assert_eq!(
            bucket_swap(8),
            Some(BucketSwap {
                kept: 7,
                into_hand: false
            })
        );
        // The last bucket: the produced one takes the hand's slot.
        assert_eq!(
            bucket_swap(1),
            Some(BucketSwap {
                kept: 0,
                into_hand: true
            })
        );
        assert_eq!(bucket_swap(0), None, "an empty hand has nothing to swap");
    }

    fn shape(item: &str, count: u32) -> StackShape {
        StackShape {
            item: item.to_owned(),
            count,
        }
    }

    #[test]
    fn a_pouch_pickup_takes_all_left_and_half_right() {
        let diamonds = shape("minecraft:diamond", 5);
        assert_eq!(
            pouch_click(Some(&diamonds), None, false, 0, false, 64),
            PouchMove::Take { amount: 5 }
        );
        assert_eq!(
            pouch_click(Some(&diamonds), None, true, 0, false, 64),
            PouchMove::Take { amount: 3 },
            "a right click takes half, rounded up like vanilla"
        );
        assert_eq!(
            pouch_click(None, None, false, 0, false, 64),
            PouchMove::Nothing
        );
    }

    #[test]
    fn a_pouch_place_puts_all_left_and_one_right_and_merges_only_the_same_item() {
        let gold = shape("minecraft:gold_ingot", 7);
        assert_eq!(
            pouch_click(None, Some(&gold), false, 0, false, 64),
            PouchMove::Place { amount: 7 }
        );
        assert_eq!(
            pouch_click(None, Some(&gold), true, 0, false, 64),
            PouchMove::Place { amount: 1 }
        );
        let stacked = shape("minecraft:gold_ingot", 60);
        assert_eq!(
            pouch_click(Some(&stacked), Some(&gold), false, 0, false, 64),
            PouchMove::Place { amount: 4 },
            "a left click merges only up to the item's stack size"
        );
        assert_eq!(
            pouch_click(Some(&stacked), Some(&gold), true, 0, false, 64),
            PouchMove::Place { amount: 1 }
        );
        let diamonds = shape("minecraft:diamond", 5);
        assert_eq!(
            pouch_click(Some(&diamonds), Some(&gold), false, 0, false, 64),
            PouchMove::Swap,
            "a different item on the cursor swaps with the slot"
        );
    }

    #[test]
    fn a_pouch_quick_move_throw_clone_and_gather_follow_the_click_mode() {
        let diamonds = shape("minecraft:diamond", 5);
        let gold = shape("minecraft:gold_ingot", 7);
        assert_eq!(
            pouch_click(Some(&diamonds), None, false, 1, false, 64),
            PouchMove::QuickMove
        );
        assert_eq!(
            pouch_click(None, Some(&gold), false, 1, false, 64),
            PouchMove::QuickMove,
            "a shift-clicked inventory slot deposits its stack"
        );
        assert_eq!(
            pouch_click(Some(&diamonds), None, false, 2, false, 64),
            PouchMove::Swap,
            "a number-key click swaps with the hotbar"
        );
        assert_eq!(
            pouch_click(Some(&diamonds), None, false, 4, false, 64),
            PouchMove::Throw { amount: 1 }
        );
        assert_eq!(
            pouch_click(Some(&diamonds), None, true, 4, false, 64),
            PouchMove::Throw { amount: 5 }
        );
        assert_eq!(
            pouch_click(Some(&diamonds), None, false, 3, true, 64),
            PouchMove::Clone { amount: 64 },
            "creative clone fills the cursor to the item's stack size"
        );
        assert_eq!(
            pouch_click(Some(&diamonds), None, false, 3, false, 64),
            PouchMove::Nothing,
            "clone is creative only"
        );
        assert_eq!(
            pouch_click(Some(&diamonds), Some(&diamonds), false, 6, false, 64),
            PouchMove::Gather,
            "a double click gathers the same item"
        );
        assert_eq!(
            pouch_click(Some(&diamonds), None, false, 5, false, 64),
            PouchMove::Nothing,
            "drag (quick-craft) is not executed by this port"
        );
    }

    #[test]
    fn a_pouch_gather_takes_matching_stacks_in_order_up_to_the_room_left() {
        let slots = vec![
            Some(shape("minecraft:diamond", 5)),
            Some(shape("minecraft:gold_ingot", 7)),
            Some(shape("minecraft:diamond", 64)),
            None,
            Some(shape("minecraft:diamond", 3)),
        ];
        assert_eq!(
            gather_amounts("minecraft:diamond", 70, &slots),
            vec![5, 0, 64, 0, 1],
            "menu order, matching items only, stopping at the cursor's room"
        );
        assert_eq!(
            gather_amounts("minecraft:diamond", 0, &slots),
            vec![0, 0, 0, 0, 0]
        );
    }

    #[test]
    fn a_click_outside_the_pouch_menu_throws_one_or_the_whole_cursor() {
        assert_eq!(
            outside_throw_amount(9, false),
            9,
            "left click throws the whole stack"
        );
        assert_eq!(outside_throw_amount(9, true), 1, "right click throws one");
        assert_eq!(outside_throw_amount(0, false), 0);
    }

    #[test]
    fn every_colour_has_its_wool_texture_colour() {
        assert_eq!(Colour::White.rgb(), 0xF9_FFFE);
        assert_eq!(Colour::Blue.rgb(), 0x3C_44AA);
        assert_eq!(Colour::Red.rgb(), 0xB0_2E26);
        assert_eq!(Colour::Black.rgb(), 0x1D_1D21);
        let mut all: Vec<u32> = Colour::ALL.into_iter().map(Colour::rgb).collect();
        all.sort_unstable();
        all.dedup();
        assert_eq!(all.len(), 16, "the sixteen colours stay distinct");
    }

    #[test]
    fn the_band_colours_are_the_frequencys_three_colours() {
        let render = chest_render(
            Frequency::new(Colour::Blue, Colour::White, Colour::Red),
            "enderstorage:ender_chest[facing=north,open=false]",
        );
        assert_eq!(
            render.bands,
            [Colour::Blue.rgb(), Colour::White.rgb(), Colour::Red.rgb()]
        );
        assert_eq!(render.facing, Face::North);
        assert!(!render.open);
    }

    #[test]
    fn the_state_text_gives_the_facing_and_whether_the_lid_is_open() {
        let state = "enderstorage:ender_chest[facing=east,open=true]";
        assert_eq!(state_property(state, "facing"), Some("east"));
        assert_eq!(state_property(state, "open"), Some("true"));
        assert_eq!(state_property(state, "axis"), None);
        assert_eq!(state_property("enderstorage:ender_chest", "facing"), None);
        let render = chest_render(Frequency::DEFAULT, state);
        assert_eq!((render.facing, render.open), (Face::East, true));
        let bare = chest_render(Frequency::DEFAULT, "enderstorage:ender_chest");
        assert_eq!(
            (bare.facing, bare.open),
            (Face::North, false),
            "no properties reads as a closed north chest"
        );
    }

    #[test]
    fn the_facing_turns_the_chest_model_like_the_vanilla_renderer() {
        assert_eq!(Face::South.y_rot(), 0.0);
        assert_eq!(Face::West.y_rot(), 90.0);
        assert_eq!(Face::North.y_rot(), 180.0);
        assert_eq!(Face::East.y_rot(), 270.0);
        assert_eq!(Face::Up.y_rot(), 0.0, "a vertical latch has no turn");
        assert_eq!(Face::from_name("wat"), Face::North, "unknown reads north");
    }

    #[test]
    fn the_lid_turns_ninety_degrees_when_open() {
        assert_eq!(lid_x_rot(false), 0.0);
        assert_eq!(lid_x_rot(true), -std::f32::consts::FRAC_PI_2);
    }

    #[test]
    fn the_lid_steps_a_tenth_per_tick_toward_the_open_state() {
        assert!((lid_step(0.0, true) - 0.1).abs() < 1e-6);
        assert_eq!(lid_step(1.0, true), 1.0, "never past the target");
        assert!((lid_step(1.0, false) - 0.9).abs() < 1e-6);
        assert_eq!(lid_step(0.05, false), 0.0, "the step never overshoots zero");
    }

    #[test]
    fn the_lid_frame_interpolates_the_ticks_through_the_vanilla_curve() {
        assert_eq!(lid_x_rot_at(0.0), 0.0);
        assert_eq!(lid_x_rot_at(1.0), -std::f32::consts::FRAC_PI_2);
        // The cubic front-loads the turn: the half-open lid is most of the way.
        let quarter = lid_x_rot_at(0.25);
        let half = lid_x_rot_at(0.5);
        assert!(
            quarter > half,
            "more open is further turned: {quarter} vs {half}"
        );
        assert!(
            half < -std::f32::consts::FRAC_PI_2 * 0.8,
            "the cubic front-loads: {half}"
        );
    }

    #[test]
    fn the_bands_stack_up_the_chests_body_outside_its_model() {
        assert_eq!(band_box(0), ([0.5, 4.0, 0.5], [15.5, 6.0, 15.5]));
        assert_eq!(band_box(1).0[1], band_box(0).1[1], "the stripes touch");
        assert_eq!(band_box(2).1[1], 10.0);
        for band in 0..3 {
            let (from, to) = band_box(band);
            assert!(from[0] < 1.0 && to[0] > 15.0, "outside the 14-wide model");
        }
    }

    #[test]
    fn the_tank_bands_are_the_frequencys_three_colours() {
        let render = tank_render(Frequency::new(Colour::Blue, Colour::White, Colour::Red), 0);
        assert_eq!(
            render.bands,
            [Colour::Blue.rgb(), Colour::White.rgb(), Colour::Red.rgb()]
        );
        assert_eq!(render.level, 0.0, "an empty tank shows no fluid level");
    }

    #[test]
    fn the_tank_level_is_the_amounts_share_of_its_capacity() {
        assert_eq!(tank_render(Frequency::DEFAULT, 8_000).level, 0.5);
        assert_eq!(tank_render(Frequency::DEFAULT, TANK_CAPACITY).level, 1.0);
        assert_eq!(
            tank_render(Frequency::DEFAULT, TANK_CAPACITY * 2).level,
            1.0,
            "more than full stays full"
        );
        assert_eq!(tank_render(Frequency::DEFAULT, -5).level, 0.0);
    }

    #[test]
    fn the_tank_bands_ring_the_cauldron_outside_its_walls() {
        assert_eq!(tank_band_box(0), ([-0.02, 5.0, -0.02], [16.02, 7.0, 16.02]));
        assert!(
            tank_band_box(1).0[1] > tank_band_box(0).1[1],
            "the rings stand apart, unlike the chest's touching stripes"
        );
        assert_eq!(tank_band_box(2).1[1], 13.0);
        for band in 0..3 {
            let (from, to) = tank_band_box(band);
            assert!(
                from[0] < 0.0 && to[0] > 16.0,
                "outside the cauldron's walls"
            );
        }
    }

    #[test]
    fn the_tank_fluid_box_rises_with_the_level_and_is_none_when_empty() {
        assert_eq!(
            tank_fluid_box(tank_render(Frequency::DEFAULT, 0).level),
            None
        );
        assert_eq!(tank_fluid_box(-0.5), None);
        let half = tank_fluid_box(tank_render(Frequency::DEFAULT, 8_000).level)
            .expect("half a tank has a surface");
        assert!(
            (half[4] - 10.0 / 16.0).abs() < 1e-6,
            "half full puts the surface at y 10 texels, got {}",
            half[4]
        );
        assert!(
            half[0] >= 2.0 / 16.0 && half[3] <= 14.0 / 16.0,
            "inside the bowl"
        );
        let full = tank_fluid_box(tank_render(Frequency::DEFAULT, TANK_CAPACITY).level)
            .expect("a full tank has a surface");
        assert!(full[4] > half[4], "a fuller tank stands higher");
        assert!(full[4] < 1.0, "the surface stays below the rim's top");
    }

    #[test]
    fn the_tank_pressure_is_the_signal_flipped_by_the_dial() {
        // Upstream `PressureState.update`: a_pressure = hasNeighborSignal(pos) != invert_redstone.
        assert!(
            !tank_pressure(0, false),
            "no signal, dial normal: no pressure"
        );
        assert!(tank_pressure(15, false), "a signal presses");
        assert!(tank_pressure(1, false), "any signal presses");
        assert!(
            !tank_pressure(15, true),
            "the dial inverts a signal to no pressure"
        );
        assert!(
            tank_pressure(0, true),
            "the dial inverts no signal to pressure"
        );
    }

    #[test]
    fn an_eject_moves_a_hundred_at_most_into_one_neighbour() {
        let stocked = Tank::new("minecraft:water", 5_000);
        assert_eq!(
            eject_amount(&stocked, 1_000),
            EJECT_PER_TICK,
            "the tick cap"
        );
        assert_eq!(eject_amount(&stocked, 40), 40, "the neighbour's room");
        assert_eq!(
            eject_amount(&Tank::new("minecraft:water", 30), 1_000),
            30,
            "the tank's contents"
        );
        assert_eq!(eject_amount(&Tank::EMPTY, 1_000), 0, "nothing to move");
        assert_eq!(eject_amount(&stocked, -5), 0, "no negative move");
        assert_eq!(
            eject_amount(&stocked, 0),
            0,
            "a full neighbour takes nothing"
        );
    }

    #[test]
    fn the_dial_swings_when_inverted() {
        // The 0.2.19 table's `not ported` row: the renderer draws the rings,
        // not the dial. The swing is a quarter turn of the arm about the hub
        // when `PressureState.invert` is on; the arm and hub boxes are fixed.
        assert_eq!(dial_degrees(false), 0.0, "the normal dial stands upright");
        assert_eq!(
            dial_degrees(true),
            90.0,
            "the inverted dial turns a quarter"
        );
        let (arm_from, arm_to) = dial_arm_box();
        assert!(arm_to[1] > arm_from[1], "the arm stands up from its pivot");
        assert!(
            arm_from[2] > 16.0,
            "the dial stands proud of the cauldron's wall"
        );
        let (base_from, base_to) = dial_base_box();
        assert!(
            base_from[0] < arm_from[0] && base_to[0] > arm_to[0],
            "the hub is wider than the arm it turns"
        );
        assert!(base_from[2] > 16.0, "the hub stands proud too");
    }

    #[test]
    fn the_dial_is_the_sneaking_empty_hand_and_reads_back() {
        // Upstream's dial is the sub-hit 4 button; the pin has no sub-hit, so the
        // substitute gesture is a sneaking click with an empty hand.
        assert!(dial_action(true, true));
        assert!(!dial_action(false, true), "a held item is not the dial");
        assert!(!dial_action(true, false), "a plain click is not the dial");
        assert_eq!(dial_label(false), "Ender Tank redstone: normal");
        assert_eq!(dial_label(true), "Ender Tank redstone: inverted");
    }

    #[test]
    fn a_comparator_reads_the_tank_as_upstream_does() {
        // Upstream `TileEnderTank.comparatorOutput` (javap): amount = the storage's
        // fluid amount; answer = 14 * amount / capacity + (amount > 0 ? 1 : 0).
        assert_eq!(tank_comparator(&Tank::EMPTY), 0, "an empty tank reads 0");
        assert_eq!(
            tank_comparator(&Tank::new("minecraft:water", 1)),
            1,
            "any fluid reads at least 1"
        );
        assert_eq!(
            tank_comparator(&Tank::new("minecraft:water", 8_000)),
            8,
            "half a tank is 14 * 8000 / 16000 + 1"
        );
        assert_eq!(
            tank_comparator(&Tank::new("minecraft:water", TANK_CAPACITY)),
            15,
            "a full tank reads 15, not 16"
        );
        // A comparator's range, and a reading that never falls as the tank fills.
        let mut last = 0;
        for amount in (0..=TANK_CAPACITY).step_by(250) {
            let value = tank_comparator(&Tank::new("minecraft:water", amount));
            assert!(
                (0..=15).contains(&value),
                "the reading {value} at {amount} is outside a comparator's range"
            );
            assert!(
                value >= last,
                "the reading fell from {last} to {value} at {amount}"
            );
            last = value;
        }
    }

    // The colour-carrying grid recipe (upstream `ReColourRecipe`), re-gated at
    // ee172b7 where `prepare_item_craft_result` finally exposes the grid.

    #[test]
    fn dye_mix_finds_the_closest_average_colour() {
        assert_eq!(Colour::Red.mix(Colour::White), Some(Colour::Pink));
        assert_eq!(Colour::Blue.mix(Colour::White), Some(Colour::LightBlue));
        assert_eq!(Colour::Red.mix(Colour::Yellow), Some(Colour::Orange));
        assert_eq!(Colour::Blue.mix(Colour::Green), Some(Colour::Gray));
        assert_eq!(Colour::White.mix(Colour::White), Some(Colour::White));
    }

    #[test]
    fn recolour_recipe_replaces_only_the_dye_columns_band() {
        use CraftCell::*;
        // Ender item at the middle, one blue dye directly above it: the middle
        // band becomes blue, left and right stay as they were.
        let grid = [
            Empty,
            Dye(Colour::Blue),
            Empty,
            Empty,
            Ender(Frequency::new(Colour::Red, Colour::White, Colour::White)),
            Empty,
            Empty,
            Empty,
            Empty,
        ];
        assert_eq!(
            recolour_craft(&grid),
            Some(Frequency::new(Colour::Red, Colour::Blue, Colour::White))
        );
        // Left column dye changes the left band; right column changes the right.
        let left = [
            Dye(Colour::Green),
            Empty,
            Empty,
            Empty,
            Ender(Frequency::DEFAULT),
            Empty,
            Empty,
            Empty,
            Empty,
        ];
        assert_eq!(
            recolour_craft(&left),
            Some(Frequency::new(Colour::Green, Colour::White, Colour::White))
        );
        let right = [
            Empty,
            Empty,
            Dye(Colour::Red),
            Empty,
            Ender(Frequency::DEFAULT),
            Empty,
            Empty,
            Empty,
            Empty,
        ];
        assert_eq!(
            recolour_craft(&right),
            Some(Frequency::new(Colour::White, Colour::White, Colour::Red))
        );
    }

    #[test]
    fn recolour_recipe_rejects_wrong_positions_and_extra_items() {
        use CraftCell::*;
        let start = Frequency::new(Colour::Red, Colour::White, Colour::White);
        // A dye on the same row as, or below, the ender item is not a band dye.
        let same_row = [
            Empty,
            Empty,
            Empty,
            Dye(Colour::Blue),
            Ender(start),
            Empty,
            Empty,
            Empty,
            Empty,
        ];
        assert_eq!(recolour_craft(&same_row), None);
        let bottom_row = [
            Empty,
            Empty,
            Empty,
            Empty,
            Ender(start),
            Empty,
            Empty,
            Dye(Colour::Blue),
            Empty,
        ];
        assert_eq!(recolour_craft(&bottom_row), None);
        // Ender item in the top row has no row above it (`chest.y == 0`).
        let no_row_above = [
            Empty,
            Ender(start),
            Empty,
            Empty,
            Dye(Colour::Blue),
            Empty,
            Empty,
            Empty,
            Empty,
        ];
        assert_eq!(recolour_craft(&no_row_above), None);
        // A bottom-row ender item does have two rows above it for dyes.
        let bottom_chest = [
            Empty,
            Dye(Colour::Blue),
            Empty,
            Empty,
            Empty,
            Empty,
            Empty,
            Ender(start),
            Empty,
        ];
        assert_eq!(
            recolour_craft(&bottom_chest),
            Some(start.with(Band::Middle, Colour::Blue))
        );
        // Any unrelated item in the grid invalidates the recipe.
        let extra = [
            Empty,
            Dye(Colour::Blue),
            Empty,
            Other,
            Ender(start),
            Empty,
            Empty,
            Empty,
            Empty,
        ];
        assert_eq!(recolour_craft(&extra), None);
        // Two ender items are not the one item the recipe re-colours.
        let two = [
            Empty,
            Dye(Colour::Blue),
            Empty,
            Empty,
            Ender(start),
            Ender(start),
            Empty,
            Empty,
            Empty,
        ];
        assert_eq!(recolour_craft(&two), None);
        // Two dyes in the same column whose mix equals the second dye are refused
        // (upstream `merge == colour -> null`).
        let no_change_mix = [
            Empty,
            Dye(Colour::White),
            Empty,
            Empty,
            Dye(Colour::Pink),
            Empty,
            Empty,
            Empty,
            Ender(start),
        ];
        assert_eq!(recolour_craft(&no_change_mix), None);
        // Inventory's 2x2 grid cannot craft it (`canCraftInDimensions(3, 3)`).
        assert_eq!(
            recolour_craft(&[Empty, Dye(Colour::Blue), Empty, Ender(start)]),
            None
        );
    }

    #[test]
    fn recolour_recipe_mixes_dyes_in_one_column_and_keeps_owner() {
        use CraftCell::*;
        // Red + yellow in the left column mix to orange; the owner is kept.
        let owned = Frequency::new(Colour::Blue, Colour::White, Colour::Green)
            .with_owner(0x0123_4567_89ab_cdef_0123_4567_89ab_cdef);
        let grid = [
            Dye(Colour::Red),
            Empty,
            Empty,
            Dye(Colour::Yellow),
            Empty,
            Empty,
            Empty,
            Ender(owned),
            Empty,
        ];
        assert_eq!(
            recolour_craft(&grid),
            Some(owned.with(Band::Left, Colour::Orange))
        );
    }
}
