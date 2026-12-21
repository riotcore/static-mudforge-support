# Static1.0.8 candidate — Stocks requires a saved opt-in

Review branch only; existing public main, release tags, catalogues and server
1.0.6 offer remain unchanged. No forced install or player-profile migration.

The retained static-stocks ID replaces the old automatic poller on approved
upgrade. Stocks3.5.9 creates no board, timer or polling without its separate
saved /sstocks on choice. Prior enabled plugins, cached data, ticker/panel
preferences and package re-enablement do not establish consent. /sstocks off
hides panels and invalidates/cancels pending timers and queued callbacks;
reconnecting or changing characters waits for a game prompt before approved
queries. Existing display preferences remain available after explicit opt-in.

Overview1.0.3 removes the Stocks shortcut and retains the already approved
injury-aware profession guidance. Map support0.3.6 and Art1.0.0 bytes are
unchanged. Same pkg:static ID and all four plugin IDs; plugins-only archive,
no maps, settings, layouts, accounts or user data imported.

Package bytes/checksum: package_manifest.json. Main engineering repository
retains the reproducible builder and focused tests. Evidence reproduces the
actual offered1.0.6 script in a native Lua harness; the candidate passes native
Lua and the reviewed released Lua5.1 parser/generator/stdlib with synthetic
APIs. Archive contracts verify exact tested scripts. Actual released-client fresh install and post-reload upgrade checks now pass in disposable profiles with a browser-routed native bridge fixture. Hot import in v2.0.6994 retains the OLD runtime until client reload; seamless hot-upgrade is blocked. No real game COPYOVER or human screen-reader certification is claimed. See MUD_FORGE_STOCKS_ACCEPTANCE_20261221.md.

---

# Support 0.3.6 / Static 1.0.4

Native MudForge owns placement and exits. Optional support is read-only on all
arrivals and WrongDir notifications; the obsolete sign-only repair and retired
Stillwake terrain dependency are removed. Use the native export, exit refresh,
relayout preview/confirm/undo procedure in README. Existing IDs, maps and custom
fields remain intact. Overview1.0.1 and Stocks3.5.6 are unchanged. No forced
installation, map import or settings payload. Previous tags remain immutable.

# Static Support Pack 0.3.5 / Static package 1.0.3

This fixes a STATIC integration regression. Support 0.2.0 inserted native +Y
coordinates into MudForge's screen-Y database; 0.3.0–0.3.3 also overwrote existing
placements. Removing the pack left those saved edits behind. 0.3.4 only corrected
revisited rooms and still competed with stock placement.

0.3.5 leaves normal XYZ placement to stock MudForge. No package is required for
ongoing native mapping. Existing affected maps can use the supported one-time,
player-confirmed repair: export your map, then `/static repair preview`, review
the listed IDs, and `/static repair apply`. `/static repair undo` uses a native
map userdata journal across reloads. Only legacy Y signs change. Identities,
notes, custom metadata, exits, X/Z and map databases are kept. Healthy components
stay put. Ambiguous/custom layouts and newly overlapping cells are refused;
use the native room editor for those individual conflicts, without deleting maps.
See README for limits and recovery. No silent install or gameplay commands.

Verified with MudForge 2.0.6967's released parser, MSDP bridge, placement model,
Lua5.1 transpiler and standard library: GMCP-only, MSDP-only, mixed, all eight
compass directions, fresh/inferred and repaired retained positions. Node/Grid/3D/
RPG share these positions; player-profile GPU/visual confirmation remains open.
Native world coordinates are unchanged. Server AREA/cache alias corrections and
the new automatic offer are staged pending creator activation.

Static 1.0.3 is the existing plugins-only package, pkg:static. All three plugin
IDs are unchanged. Overview 1.0.1 and Stocks 3.5.6 are byte-identical to 1.0.1.
No settings, maps, layouts, connection credentials or game data are included.
MudForge's approved update re-enables package-owned plugins; Riot accepts this
existing behavior. Players retain the normal Install/Update, Later or Never choice.

Package: https://raw.githubusercontent.com/riotcore/static-mudforge-support/static-v1.0.3/packages/Static-1.0.3.mfp
SHA256: c183d4142d3d344281f9663a8f1cb72ff0966f30a89529ed97511a9eb4b91f6d
Size: 50162 bytes.

Plugin: https://raw.githubusercontent.com/riotcore/static-mudforge-support/v0.3.5/dist/static-support.json
SHA256: 528d80443acda90a8ec166ccd728c85edb710bbce3f83cb765d6b1cb31996d6f
Size: 32076 bytes.

---

# Native mapping investigation reopened

The v0.3.4 plugin correction does not resolve the confirmed reversal on retained
stock-client maps after uninstalling the package. On current MudForge2.0.6967,
new room placement is inferred from exits; known positions remain stored and
server XYZ is ignored. Disposable stock-code replay reproduces reversal from a
mirrored saved layout without loading any plugin. A wire Y flip does not repair it.
The earlier coordinate-field clearing requirement is withdrawn for this release.
Keep existing map databases and exports. No artifact bytes, plugin IDs or versions
have changed. Automatic repair of retained layouts still needs client-owner work.

# Static Support Pack v0.3.4

- Convert STATIC canonical north = +Y to MudForge screen north = -Y at the
  native client map API boundary. X, Z, room IDs and protocol data stay unchanged.
- Keep movement-based placement for rooms without authored coordinates while
  refreshing existing rooms' metadata and visible compass exits.
- Preserve room notes, custom fields and unseen rooms; no map reset or bulk rewrite.
- Preserve existing native status bar, door state and secret-route visibility behavior.

Before updating, export your map and keep its database. In Map Settings → Protocol,
select GMCP with `num`, `name`, `zone`, `terrain`, `exits`, and clear the X/Y/Z
coordinate field paths. Avoid competing mapper scripts writing coordinates.
Revisit positioned rooms with the updated pack to correct their tiles in place.
Stock MudForge can use the same empty field paths for movement-based placement.

Verified: actual support Lua regression across two zones, unpositioned transitions,
protocol-cache and map metadata preservation; package/catalog integrity; server
movement-driven GMCP/MSDP ordering and coordinate-clearing compatibility.
Actual player-profile rendering acceptance is pending. No game restart is required.

Plugin ID: `static2-support`  
Version: `0.3.4`  
Package: `dist/static-support.json` (20,428 bytes)  
SHA-256: `db1bcf90923fe5bca247b480683432c3f99838650b4cca829eb9096bbdcf1f24`

For rollback, disable the pack or reinstall your retained previous version and
restore your exported client settings/map if needed. Do not restore server saves.

# Static package 1.0.2

Updates map support to published v0.3.4 in the existing three-plugin Static
package. Package ID, all plugin IDs, Overview and Stocks are preserved. Only
the package version, map-plugin version and map-plugin Lua change from 1.0.1.
No settings, layout, world connection or map database is shipped.

Uses the existing player-approved MudForge update dialog. Current MudForge
re-enables package-owned plugins on approved updates; this release explicitly accepts that existing player-approved behavior. Review
previously disabled flags after any voluntary installation. Other settings/maps
are not imported.
The server advertisement is staged, not activated. Actual profile rendering
acceptance remains pending; preserve existing map exports and databases.

Download: `packages/Static-1.0.2.mfp` under tag `static-v1.0.2`.
Size: 46,862 bytes.
SHA-256: `0a182c27453ad3d8bed142a6dc7cdfef534710161d2ba1b3ef4ce97f39c5ebc2`.
