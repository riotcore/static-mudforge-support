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
