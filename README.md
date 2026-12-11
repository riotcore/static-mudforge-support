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

The current live mapper report is still open. A map may contain both correctly
placed and mirrored rooms from older integrations. New rooms in a newly created
zone do not by themselves prove that the client database is empty.

Use MudForge's native mapper first. Keep an independent map export before
changing placement. In Map Settings → Data, review **Update exits from the
MUD** so revisited rooms use current server exits. The vendor documents a native
`mapper relayout` command for misplaced rooms and a command palette (Ctrl+K)
with the `#` client-command prefix. Search for the relayout command in that
palette and review its scope before executing it. Do not send it to the game
as a gameplay command. See the [official mapper guide](https://mudforge.org/rpg-mapper.html)
and [client command palette guide](https://mudforge.org/app.html).
Availability and the repair result on the affected installed client remain
to be verified; do not delete the map to troubleshoot.

The optional Static 1.0.3 bundle contains support 0.3.5, which stops the normal
coordinate writer. Its existing opt-in Y-sign repair has preview and undo
logic, but the previously documented slash-prefixed plugin commands do not
work in the reported client. Do not use those commands as a repair procedure.
A supported client interaction must be verified before recommending that helper.

Static publishes the actual technical zone name in Room.Info.zone and MSDP
ROOM.AREA. MudForge documents zone as a fallback for area. Elsewhere is the
city/MegaZone name, not a replacement for individual zone names. Native game
coordinates are unchanged. No client-side map deletion, forced update, or
global sign flip is required by this guidance.

The pack still uses updateMapRoom for metadata/opt-in repair and setMapExit for
visible ordinary exits. Their interaction with native mapping remains under
investigation. Historical released-code replay does not certify the actual
player's map. No new package or code is released by this documentation change.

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

