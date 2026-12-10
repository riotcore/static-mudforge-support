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
re-enables package-owned plugins on approved updates; previously disabled plugin
flags are therefore a client compatibility hold for the server rollout. Review
those flags after any voluntary installation. Settings/maps are not imported.
The server advertisement is staged, not activated. Actual profile rendering
acceptance remains pending; preserve existing map exports and databases.

Download: `packages/Static-1.0.2.mfp` under tag `static-v1.0.2`.
Size: 46,862 bytes.
SHA-256: `0a182c27453ad3d8bed142a6dc7cdfef534710161d2ba1b3ef4ce97f39c5ebc2`.
