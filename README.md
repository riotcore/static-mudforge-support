# Static MudForge Support Pack

**1.0.8 candidate:** prepared for review only. The running server and existing
public release/catalogue remain on their prior versions until Riot approves
activation. No client installation or automatic upgrade is performed here.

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
preferences. Static 1.0.8 retains support 0.3.6; check the version shown in the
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
connection data or map databases. Static 1.0.8 retains all four plugin IDs and the plugins-only scope. Map support
and Art are unchanged. Overview removes the Stocks shortcut and retains the
already approved injury-aware profession wording. Stocks is independently opt-in.

The existing authenticated `Client.Package 1` GMCP path offers one optional update
per eligible MudForge connection. MudForge downloads the versioned package,
verifies its checksum and shows its normal player-approved install/update dialog.
No duplicate distribution mechanism or forced installation is used. The running
server remains pinned to its immutable 1.0.6 archive. The 1.0.8 candidate is
prepared on a separate review branch; Riot authorizes its later offer activation.
Installed client versions may differ.

MudForge may re-enable package-owned plugins during an approved update, even if
previously disabled. Static 1.0.8 keeps the existing `static-stocks` ID to replace
the old auto-polling script. Plugin enablement and old settings are not consent:
Stocks stays dormant unless the player has separately saved `/sstocks on`.
The bundle carries no settings or maps, and existing map databases must be kept.
A profile/layout snapshot remains outside this release.

## Safety rules

The map-support script does not:

- scrape terminal prose;
- send gameplay commands;
- keep its own secret-route authority;
- persist named routes without a verified removal lifecycle;
- infer ordinary exits absent from current `Room.Info`;
- duplicate MudForge's native resource gauges;
- auto-install/update itself from the game server.

The server remains authoritative.

## Optional Static Art (package 1.0.6)

The additional `static-art` plugin is hidden and unsubscribed by default.
`/staticart` opens or disables it; `/staticartpin` pins or follows the inspected
subject. These are client commands, never gameplay commands. Closing the panel
prevents subsequent inspection events from reopening it. Reader mode suppresses
art; native descriptions and ordinary clients retain all gameplay information.
Character changes and disconnects clear the current subject.

The server's `State.Art.V1 1` event contains only a validated identity after a
successful deliberate item, room, HELP or visible-character inspection. It is
not emitted by passive room updates or combat. Item/room `artwork` author
metadata can select an approved identity; otherwise their native key/room number
is used. HELP keys are normalized to lowercase with spaces as underscores;
character keys include the actual visible character ID and current Morph family.
The packet never supplies executable code, HTML or a remote artwork URL.

The optional plugin's bundled `catalogue` maps `kind:id` to reviewed public
stills: `title`, plain `description`, `width` (1–100), and `rows` (1–50), each
containing printable ASCII `glyphs` and one 0–255 XTerm `colors` index per cell.
It escapes text and scales the complete fixed-cell grid without reflow.
The immutable package revision owns its catalogue; there is no polling or
repeated full-art transmission. Unknown subjects clear the previous illustration.

**Content status:** no new illustrations or player portraits have been approved
for runtime installation in this batch. The initial catalogue is deliberately
empty. The December 17 visual studies explicitly remain reference-only; they
are not silently distributed. Work supplies reviewed public stills and their
associations through this existing optional package. Private portrait editing,
storage and moderation require their own settled design and are not implemented
by the viewer. Lua API replay verifies the panel logic, not real-client or human
screen-reader certification.

API references: https://docs.mudvault.org/api-reference/widget-functions/ and
https://docs.mudvault.org/api-reference/protocol-functions/ . The 1.0.6 archive
preserves the existing three plugin scripts byte-for-byte and keeps package ID
`pkg:static`, plugins-only scope and the normal player-approved install prompt.

## Optional Stocks (package 1.0.8)

Stocks is separate from Overview. Installing or updating the package, connecting,
logging in, creating or selecting a character, reconnecting and COPYOVER do not
opt you in. An older enabled plugin, cached prices, ticker settings or layouts do
not count as a choice. The existing plugin ID is retained so an update replaces
its old automatic poller instead of leaving it behind.

- `/sstocks status` checks the feature without starting it.
- `/sstocks on` saves an explicit choice, opens the optional board and permits
  its existing checks after the game prompt. A failed save does not enable it.
- `/sstocks off` saves the disabled choice, hides the Stocks panels and cancels
  its timers and pending requests. Other settings are kept. If saving fails,
  it stops for the current session and says the choice was not saved.

An explicitly saved enabled choice survives plugin updates/reloads; the plugin
still waits for a game prompt after reconnecting or changing characters before
sending its existing stock queries. Turning it off cancels old callbacks so they
cannot send delayed queries after a later on/off cycle. No trades, movement,
map repairs or player-profile imports are added.

Your existing maps, layouts, connection profiles and unrelated settings are not
part of this plugins-only archive. Existing Stocks display preferences remain
available when you deliberately enable it. The separately chosen Art feature and
Overview's existing accessibility/progress behavior remain intact.

Package: `packages/Static-1.0.8.mfp`; version/checksum/size are recorded in
`package_manifest.json`. Reproduce from the frozen offered 1.0.6 archive with
`python3 tools/mudforge/build_stock_optin_package.py <Static-1.0.6.mfp>`.
The map-plugin catalogue and its `github.com` mirror stay byte-identical because
their independently versioned map-support script has not changed.

Verification covers the exact publicly offered 1.0.6 archive, exact candidate
scripts and package metadata, native Lua API replay and the previously reviewed
released Lua5.1 parser/generator/standard library. API fixtures use disposable
storage and timers: they are not a real-client installation, a player-profile
migration or human screen-reader certification. No live client is installed or
changed by this work. The persistence contract follows the
[official table-persistence API](https://docs.mudvault.org/api-reference/variable-persistence/).

Actual v2.0.6994 fresh-client and post-reload upgrade observations, including the hot-upgrade limitation, are recorded in MUD_FORGE_STOCKS_ACCEPTANCE_20261221.md.

For an existing 1.0.6 installation, first disable **Static Stocks** in the native
Plugin Manager → Installed. Import and approve 1.0.8 through Settings → Packages,
then reload the client. Do not uninstall the profile or remove maps/settings.
The actual guarded workflow produced zero additional stock queries after the
initial disable and preserved the tested settings and preferences. Importing
while the old runtime remains enabled still has the documented hot-upgrade
limitation. Use `/sstocks on` only for explicit opt-in after updating.
