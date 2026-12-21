# Optional Stocks package acceptance — December 21, 2026

Review candidate: Static 1.0.8, Stocks 3.5.9. No public catalogue, release tag,
production offer or personal client profile was changed by this verification.

## Actual client observations

Playwright operated the released MudForge v2.0.6994 web application at
`https://play.mudvault.org/` in disposable Chromium profiles. Installation used
the actual MFP importer, native plugin manager, Lua engine, widgets, commands,
timers and persistent storage. Only the WebSocket bridge was replaced with a
browser-routed private fixture; no backend TCP connection, real credentials or
production game session was used. This is actual client lifecycle acceptance,
not a real Static COPYOVER or server interoperability certification.

- Fresh 1.0.8: no Stocks board, query or plugin warning across connection, login
  text, character GMCP changes, ordinary reconnect and a same-socket simulated
  COPYOVER announcement/snapshot. Explicit `/sstocks on` produced a native
  outbound `stocks` command; `/sstocks off` stopped queued polling and hid UI.
- Actual 1.0.6: the old default-on query and board were reproduced before upgrade.
  Native MFP import preserved package/plugin IDs and wrote 1.0.8/3.5.9 both to
  the source file and inline plugin manifest.
- **Hot-upgrade exception:** MudForge kept the old Lua runtime active in the
  current tab after import. `/sstocks status` returned the old command help,
  and old Stocks/Ticker widgets remained. File/version checks cannot certify
  that this runtime was replaced. This third-party lifecycle behavior is not
  fixed or hidden by the package. A client reload is required for the measured
  upgrade path; seamless hot-upgrade remains unverified/blocked.
- After closing/reopening that disposable upgraded profile, the new source was
  active: default-off login, character changes, same-socket announcement/snapshot
  and ordinary reconnect emitted zero Stocks queries and no Stocks widget or
  plugin warning. Native world and settings files were byte-identical to their
  pre-upgrade snapshots. The displayed native map retained Fixture North #91002.
  Old Stocks preferences `speed=fast` and `tickerOut=true` remained stored but
  did not constitute opt-in. Full map database/layout byte equivalence is not
  claimed; the layout changes when old optional widgets are removed.

## Verified guarded upgrade from 1.0.6

The actual client also passed this existing native workflow:

1. Open the Plugin Manager, select Installed, and disable **Static Stocks**.
2. Import and approve Static 1.0.8 through Settings → Packages.
3. Reload the client. Use `/sstocks on` only if Stocks is wanted.

The test reproduced five legacy stock queries before disabling the old plugin.
There were **zero additional stock queries** after disabling it, including a
22-second wait for old callbacks, import, reload, connection/login text,
character GMCP changes, same-socket restore-style announcements and ordinary
reconnect. Neither a Stocks widget nor a plugin warning reappeared. After import,
`/sstocks status` reported the new default-disabled runtime. World/settings files
and old Stocks preferences were unchanged; the seeded native map still displayed
Fixture North #91002 after reload. This verifies the seeded map presentation,
not full map database or layout byte equivalence.

Do not uninstall the profile, remove maps/settings, or import with the old Stocks
runtime still enabled. The hot-import limitation above remains: the safe native
disable/import/reload procedure avoids that active old runtime rather than
claiming a package can replace it seamlessly. Private evidence is indexed by
`GUARDED-UPGRADE-RESULT.json` and `GUARDED-UPGRADE-ARTIFACTS.json` in the acceptance
directory below. Package bytes and version are unchanged.

The actual fresh-client test also exposed an unnecessary EnableTrigger call for
an uncreated trigger. 3.5.9 guards that call on real initialization. The Lua
regression now rejects operations on unknown triggers instead of silently
accepting them.

## Reproducible source/package checks

Run `tools/testing/mudforge_stocks_optin_test.py`, its released-Lua replay,
`tools/testing/mudforge_stock_optin_package_test.py`, and the existing Overview
and support-pack contract tests. The archive check compares against the exact
previously offered 1.0.6 SHA-256, preserves unchanged mapper/Art bytes and
plugins-only scope, and checks exact source/checksum/size mirrors. Synthetic Lua
API replay remains distinct from the actual browser observations above.

Private disposable browser scripts, screenshots, native fixture frames and logs
are retained outside Git at `/home/riot/STATIC-recovery/mudforge-gui-20261221`.
No raw production player data is included. The scripts are diagnostic fixtures,
not a supported package installer or a claim of full GUI certification.
