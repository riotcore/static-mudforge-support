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

## v0.3.6 native mapper ownership

MudForge alone places rooms and maintains their exits, metadata and doors.
The optional support widget is read-only, including Room.Info, WrongDir and
rich-room callbacks. It never creates or patches map records or changes map
preferences. Static 1.0.4 contains support 0.3.6; check the version shown in the
widget after approving an update. Published version is not proof of installation.

Earlier support versions wrote canonical north-positive game Y into a
north-negative client map. Those saved placements survive plugin removal.
Mixed old and newly inferred rooms can therefore reverse only on some edges.
The obsolete Y-sign-only repair cannot fix translated mixed layouts and has
been removed, together with its inaccessible slash commands and retired
Stillwake terrain manifest. Existing map data and old undo userdata are retained.

### Native repair, with no support plugin required

1. Export the existing map using MudForge's map export control and keep it.
2. Disable older Static support and any other map writer. In Map Settings,
   find **Update exits from the MUD** (Data in the vendor guide; Advanced in
   the reviewed frontend), enable it, and revisit the affected route so the
   saved exits reflect received numbered exits. Keep any player-drawn routes.
3. Use Ctrl+K to find the native mapper command, or enter the explicitly
   client-prefixed commands below. `#mapper help relayout` shows native help.
   These are client commands; no slash command or game-side command is needed.

```text
#mapper relayout 90119
#mapper relayout confirm 90119
#mapper relayout undo
```

The first command previews only. Review the scope and conflicts before the
second command. The anchor keeps its saved position; connected rooms across
technical zones are derived from reciprocal exits, with two-way edges first.
Portal-only/disconnected rooms stay unchanged. Confirm saves a native position
backup; undo restores the last relayout. Notes, IDs and custom fields remain.
If preview shows same-area overlaps, preview `#mapper relayout spread 90119`
and review before `#mapper relayout spread confirm 90119`. Native `area` scope
is available, but a city route crossing district boundaries needs the connected
scope above. Keep the independent export; undo covers only the last relayout.

These commands and anchor/preview/backup behavior were verified in released
MudForge 2.0.6967 frontend code and its actual relayout algorithm. A profile's
visual result still requires observation; do not delete its map to troubleshoot.
See the [official mapper guide](https://mudforge.org/rpg-mapper.html) and
[command palette guide](https://mudforge.org/app.html).

For packet receipt use `#gmcpdebug 2` briefly over the failing edge and its south
return, then `#gmcpdebug 0`. At R90119 expect n=90037,s=90013; at R90037 expect
n=90004,s=90119. Keep only Room.Info num/zone/exits when sharing diagnostics.
STATIC preserves actual technical zone names in Room.Info.zone and MSDP
ROOM.AREA/ZONE. `zone` is MudForge's documented fallback for `area`. Elsewhere
is the independent MegaZone identity. Canonical game XYZ and room IDs are unchanged;
stock MudForge ignores server XYZ for placement. No global sign flip is needed.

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
connection data or map databases. Static 1.0.4 updates only map support to 0.3.6;
Overview/Stocks scripts and all plugin IDs are preserved.

The existing authenticated `Client.Package 1` GMCP path offers one optional update
per eligible MudForge connection. MudForge downloads the versioned package,
verifies its checksum and shows its normal player-approved install/update dialog.
No duplicate distribution mechanism or forced installation is used. The 1.0.4
package is published in the permanent public repository; its new server offer is
published through the existing optional offer; installed client versions may differ.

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

### Static 1.0.5 / Overview 1.0.2

The existing optional `pkg:static` update adds read-only activity countdowns and
progress to Overview. It subscribes to `State.Activity.V1` through the supported
GMCP API, and animates locally between authoritative state changes. Active work
and passive owned plots are shown separately. It sends no gameplay commands or
periodic polling packets. Disconnect and character changes clear the display.
Map support0.3.6, Stocks3.5.6 and all existing plugin/package identities remain
unchanged. No layouts, connection settings, map databases or private data are
included. Release artifact: `packages/Static-1.0.5.mfp`, SHA256
`b46908c76759e1088c8886199b212b1ddc27c16d13d378428f281d41352aba8e`.
Installation remains the existing player-approved package-update flow.
