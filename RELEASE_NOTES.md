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
