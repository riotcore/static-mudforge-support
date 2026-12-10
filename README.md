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

## v0.3.4 mapper behavior

Uses the ordinary `Room.Info.zone` label only; the optional terrain repair is restricted to its known room IDs. No plugin is required for native mapping.


### North/south orientation (#1728)

STATIC sends canonical **north = +Y**, south = -Y in both GMCP and MSDP.
MudForge's native mapper/renderers use **north = -Y** (screen coordinates).
The old pack copied canonical Y verbatim and could reinforce a vertical mirror.
v0.3.4 converts Y only when patching a visited native MudForge room; X, Z,
room IDs and the protocol cache stay unchanged. Unpositioned rooms keep the
native mapper's movement placement instead of inheriting stale XYZ; existing
unpositioned rooms still receive current names and visible compass exits.

Before changing a profile, **export the existing map** through Map Settings.
Keep the same map database; never clear, delete, or reimport it to fix orientation.
In **Map Settings → Protocol**, select GMCP with room ID `num`, name `name`,
zone `zone`, terrain `terrain`, exits `exits`. **Clear the X, Y and Z coordinate
field paths** (including `coord.*` paths). This lets stock MudForge place rooms
by movement and prevents its raw-coordinate owner from racing the optional
pack's coordinate conversion. Do not bind a second MSDP mapper to that database.
Ordinary MSDP status subscriptions may stay enabled.

For stock MudForge without this optional pack, those empty coordinate paths
are the supported movement-placement configuration. Existing mirrored tiles
are retained, not silently rewritten. With v0.3.4 enabled, revisiting a
positioned room (or `/static` for the current room) corrects that room in place
using its live canonical coordinates. Notes, custom metadata, unseen rooms and
named exits are preserved. No city-wide cache rewrite or map reset occurs.
Disable older duplicate mapper plugins/scripts that also write room XYZ.

Acceptance on TeeJay's actual profile remains required: with the pack updated
and these field paths cleared, walk N/S in two zones, cross an unpositioned
interior and return, and check the arrow and room tiles agree. This repository
checks actual Lua behavior and TCP arrivals; it cannot certify an unseen client
profile or recover arbitrary third-party/manual coordinate overrides.

The pack now follows MudForge's native mapper record/patch contract:

- `addMapRoom(vnum, fields)` adds an absent room;
- `updateMapRoom(vnum, patch)` repairs authoritative room metadata and XYZ;
- `setMapExit(from, dir, to)` reconciles ordinary compass edges;
- a nil `to` deletes a stale ordinary edge;
- `State.Room.V1` drives open/closed/locked door state;
- `Room.WrongDir` deletes the stale ordinary edge immediately.

This means a Fresh character can remove an east edge previously learned by
Known when both deliberately share one disposable map database.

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
`static_support.lua` source. Release verification requires them to remain byte-for-byte identical.

### Manual install

A normal manual install still works through **Settings → Plugins** using
`static_support.lua`.

### One-click profile

MudForge also supports `.mfp` profile imports that can bundle plugins, layout,
theme, aliases and per-plugin settings. Static will not ship a profile snapshot
until the real-client layout is certified; otherwise we'd freeze an untested
panel arrangement into the easy-install path.

The client repository/profile flow is separate from the still-unverified GMCP
`Client.Package 1` wire protocol. The Static server does not auto-push
executable client code.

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

## Permanent distribution channel

This public repository is STATIC's permanent first-party MudForge plugin
repository. No private game repository access or GitHub sign-in is required.
Keep this repository URL in MudForge for future updates.

Each release keeps its existing plugin ID `static2-support`, advances the version,
records the exact JSON package SHA-256 and byte size in both identical catalogs,
and publishes a matching version tag. Catalog downloads target version tags,
so an existing release's package bytes are retained. Never reuse a version for
changed package bytes. Keep older version tags available for rollback.
Publish client assets only; server source, world definitions, player data,
credentials and private repository history do not belong in this repository.

The v0.3.4 package is 20,428 bytes with SHA-256:

```text
db1bcf90923fe5bca247b480683432c3f99838650b4cca829eb9096bbdcf1f24
```

See [release notes](RELEASE_NOTES.md). Publication does not claim certification
of every player's MudForge profile. The two-zone real-client acceptance described
above remains necessary for the reported orientation problem.

## Automatically offered Static package

The game-wide **Static 1.0.2** `.mfp` uses the existing MudForge `Client.Package`
player-approved install/update dialog. The server advertisement is staged for
creator activation; publishing this download does not activate the game server.

[Download Static-1.0.2.mfp](https://raw.githubusercontent.com/riotcore/static-mudforge-support/static-v1.0.2/packages/Static-1.0.2.mfp)

Package ID remains `pkg:static`. It contains the same three plugin IDs:
`static2-support` (updated to 0.3.4), `static-dashboard` (1.0.1, unchanged),
and `static-stocks` (3.5.6, unchanged). Overview and Stocks scripts are byte-for-byte
unchanged. No settings, layout, connection data or map database is included.
The standalone plugin catalog and its v0.3.4 artifact remain unchanged.

MudForge prompts before installation; players can defer or decline. Its current
package importer re-enables package-owned plugins on an approved update, including
previously disabled ones. This is a known client behavior, not a setting supplied
by this bundle. Players must review/re-disable those plugins as needed. This release explicitly accepts that existing player-approved behavior; all
other player settings and maps remain outside the bundle. No silent installation
or new update mechanism is added.
Keep the map database and its export; existing coordinate-field guidance above
still applies. Never reset maps to install the update.

MFP size: 46,862 bytes. SHA-256:

```text
0a182c27453ad3d8bed142a6dc7cdfef534710161d2ba1b3ef4ce97f39c5ebc2
```
