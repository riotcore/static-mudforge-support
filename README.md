# Static MudForge Support Pack

The first-party Static support pack is optional. Stock MudForge remains the
baseline client. The pack adds Static-specific mapper semantics and diagnostics
without becoming a second source of game truth.

## Native status bar

MudForge's creator confirmed that the built-in bottom HP/MP/MV point bar can be
remapped. Static therefore uses it instead of drawing duplicate resource bars:

| MudForge lane | Static meaning | GMCP owner |
| --- | --- | --- |
| HP | Health | `Char.Vitals.hp / maxhp` |
| MP | Focus | `Char.Vitals.mana / maxmana` |
| MV | Stamina | `Char.Vitals.movement / maxmove` |

Static also emits MudForge's compact aliases
`hp/max_hp`, `mp/max_mp`, and `mv/max_mv`.

## v0.3.5 mapper behavior and safe repair

No support package is required for native mapping. Stock MudForge owns normal
room placement. This pack never writes XYZ during arrivals and never changes
map spacing preferences. STATIC keeps canonical NORTH = +Y in native geography,
GMCP and MSDP; MudForge's map database uses NORTH = -Y.

Our integration introduced this regression: v0.2.0 first inserted canonical Y
into client map records, and v0.3.0–0.3.3 overwrote existing positions the same
way. The delivered Static 1.0.1 contained v0.3.2. Removing that package leaves
its previous database edits in place. This is our integration regression, not
an instruction to reverse world geometry or blame the client.

v0.3.4 corrected its own sign on revisited rooms, but left an automatic position
writer competing with stock placement. v0.3.5 removes that writer altogether.
The server also supplies the standard MSDP ROOM.AREA alias and explicitly clears
all GMCP coordinate aliases for unpositioned rooms. No protocol Y flip is needed
and there is no double inversion. Keep existing field settings and map databases.

### Repair previously mirrored maps

Use current MudForge (verified baseline **2.0.6967**). First make an export of the
current map using MudForge's existing map export control and keep that file.
Approve the optional Static **1.0.3** update, or install/enable support plugin
**0.3.5** from the repository below. In the client command line:

```text
/static repair preview
/static repair apply
/static repair status
```

Preview lists every proposed room ID and old/new Y. Apply is explicit consent;
preview alone changes no room. Only the inverse of our old writer is considered:
keep a room's Y or negate it. Connected compass constraints are solved together,
including mixed old-plugin and corrected records and cross-zone links. A fully
mirrored component retains its relative layout. Healthy components stay put.
No rooms are created, removed, imported or reidentified. X/Z, exits, notes,
details, custom fields, map userdata belonging to others and the database survive.

Before the first change, the helper writes and reads back its own native map
userdata undo journal (`static2.mapper.yrepair.v1`). It checks that previewed
positions/exits have not changed, refuses newly overlapping cells and rolls back
partial write failures. It refuses contradictory/custom layouts it cannot safely
infer; these can be positioned with MudForge's native room editor while retaining
notes and identities. It never resets the map. Unmapped rooms are never queried
from the server or discovered by this repair.

```text
/static repair undo
```

Undo survives helper reloads and restores original Y while retaining later
non-position edits. If a room has since moved/disappeared or a target cell is now
occupied, undo refuses and retains the journal for recovery; use the kept map
export or resolve that individual conflict. Native map storage uses the client's
normal save lifecycle; the export remains the independent recovery copy.

After repair, mapping continues with the plugin disabled or uninstalled. A server
packet cannot silently edit a player's saved map. Someone who already uninstalled
the old package must approve/enable this helper once, or use native room editing.
No forced update, database deletion or upstream source change is required.

Released-client parser, MSDP bridge, placement core and actual Lua transpiler
checks pass all eight compass directions with GMCP-only, MSDP-only and mixed
traffic, on fresh/inferred and repaired retained maps. Node, Grid, 3D and RPG share
those saved positions. GPU rendering and TeeJay's actual profile still need player
confirmation; these focused checks do not claim to be his visual acceptance.

The pack uses `updateMapRoom` for metadata/opt-in repair and `setMapExit` for visible
ordinary exits. Named exits remain display-only. Native status bars and the
existing optional terrain repair remain supported.


### Repair existing mapped Stillwake terrain, without rewalking

The server already emits explicit `Room.Info.terrain` such as `promenade`,
`dock`, `ferry`, and `marina`. MudForge can retain `road` on map tiles
recorded before the authoritative terrain was applied, even while STATIC's
LOOK suffix correctly says (Promenade) or (Dock).

The support pack adds an opt-in, terrain-only repair for previously
mapped Stillwake tiles. **Update the support plugin** in Settings -> Plugins,
enter any existing Stillwake City surface room, then type this **MudForge
plugin command** (the slash is important):

```text
/static terrain
```

It patches only the terrain of the **116 non-road rooms already in the active
map database**, and skips missing rooms. It never creates map rooms, changes
X/Y/Z, edits exits, teleports, or issues gameplay commands. The cached terrain
list was verified against the authored game metadata before publication. When a room is entered normally,
its live GMCP value continues to take precedence. If current GMCP conflicts
with the reviewed manifest, the repair refuses to run.

For the custom terrain colors, import
`stillwake_terrain_pack.json` through MudForge's **Map Settings
-> Terrain Colors**. The stock default terrain palette does not define
`dock`, `marina`, `ferry`, `promenade`, or `boardwalk`.
Never delete the map database or repeat Stillwake's 17-segment walkthrough
just to update tile colors. First check `/static` diagnostics, the mapper's
terrain protocol field (`Room.Info.terrain`), and the imported palette.

### Named exits

MudForge's current authoring reference confirms
`addSpecialExit(from, command, to)`, but the equally authoritative ownership
and removal contract has not yet been pinned for this release.

Static therefore **shows** current `Room.Info.special_exits` in the support
widget but does not persist them into the MudForge map in v0.3. This avoids
leaking a discovered named route to another character through client storage.

Once the add/remove lifecycle is verified, this can graduate into the built-in
map without changing the server packet.

## Lua bridge hardening

MudForge transpiles plugin Lua through JavaScript. External arrays may arrive
0-based, string-keyed, or ordinary 1-based. v0.3 normalizes all three shapes
before reading `special_exits` or `State.Room.V1.exits`.

Transient state also uses explicit `false` sentinels rather than relying on
Lua nil behavior across the JavaScript bridge.

## Install / updates

### Plugin repository

In MudForge use **Settings → Plugins → Add Repository** and add:

```text
https://raw.githubusercontent.com/riotcore/static-mudforge-support/main/github.com/plugins.json
```

The odd `github.com` path component is deliberate. A working per-MUD
MudForge integration documents that the Add Repository validator requires the
literal text `github.com`, while raw.githubusercontent.com is needed for the
CORS-friendly catalog response. Static mirrors the catalog at that path for
the same reason.

The straight catalog is also kept at:

```text
https://raw.githubusercontent.com/riotcore/static-mudforge-support/main/plugins.json
```

The catalog points at a JSON plugin package with SHA-256 and byte-size metadata.
The packaged `script` is generated from the same
`tools/mudforge/static_support.lua` source and the automated contract test
requires them to remain byte-for-byte identical.

### Manual install

A normal manual install still works through **Settings → Plugins** using
`static_support.lua`.

### Existing Static .mfp offer

Static's existing `.mfp` is a plugins-only package, ID `pkg:static`, containing
map support, Overview and Stocks. It does not import player settings, layouts,
connection data or map databases. Static 1.0.3 updates only map support to 0.3.5;
Overview/Stocks scripts and all plugin IDs are preserved.

The existing authenticated `Client.Package 1` GMCP path offers one optional update
per eligible MudForge connection. MudForge downloads the versioned package,
verifies its checksum and shows its normal player-approved install/update dialog.
No duplicate distribution mechanism or forced installation is used. The 1.0.3
package is published in the permanent public repository; its new server offer is
compiled and staged, not activated.

Current MudForge re-enables package-owned plugins during an approved update,
even if previously disabled. Riot explicitly accepts this existing player-approved behavior for this update;
no package field can prevent it.
The bundle carries no settings or maps, and existing map databases must be kept.
A profile/layout snapshot remains outside this release.

## Safety rules

The pack does not:

- scrape terminal prose;
- send gameplay commands;
- keep its own secret-route authority;
- persist named routes without a verified removal lifecycle;
- infer ordinary exits absent from current `Room.Info`;
- duplicate MudForge's native resource gauges;
- auto-install/update itself from the game server.

The server remains authoritative.

