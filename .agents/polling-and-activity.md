# Polling and Page Activity

All live monitoring views share a single three-tier visibility model backed by the page activity center rather than
ad-hoc per-widget focus throttling.

## Three Visibility Layers

1. **App / window** (`lib/providers/page_activity.dart`, `lib/manager/window_manager.dart`,
   `lib/manager/app_manager.dart`, `lib/common/live_polling.dart`):
   - Android polls only in `AppLifecycleState.resumed`; switching to another app stops UI polling and calls
     `setHostActive(false)`.
   - Desktop keeps `appVisibleProvider == true` while `resumed` or `inactive` (unfocused yet visible); only minimizing or
     hiding to the tray turns it `false` and calls `setHostActive(false)`.
2. **Tab / nested navigator** (`lib/pages/home.dart`): each tab wraps its subtree in `PageActivityScope`, `TickerMode`,
   and `ExcludeFocus` driven by `shownPageLabelProvider`.
3. **Route coverage** (`lib/widgets/page_activity.dart`, `lib/common/navigator.dart`): `PageActivityObserver` and
   `PageActivityRouteScope` mark underlying routes invisible when pushed pages, sheets, or dimmed popups cover them.

`isWindowFocused` is reserved for decorative animations (e.g. `KeyedAnimatedList.animateChanges`) and the memory card's
Go STW throttle. It must not slow standard 1s live data polling while the desktop window remains visible.

## Refresh and Background Matrix

| Surface | Active interval | Off-page / hidden behavior | UI reclamation |
| --- | --- | --- | --- |
| Live connections (`lib/providers/connection.dart`) | `1s` (focused and desktop unfocused) | Stop timer and release Go delta session immediately | `DeferredReclaimer` clears `trackerInfos` and `_ranker` after `backgroundReclaimDelay` |
| Dashboard connections card (`lib/views/dashboard/widgets/connections.dart`) | `1s` (`getConnectionCount`) | Stop timer | None (single `int`) |
| Process IP/domain endpoints (`lib/views/app_access_endpoints.dart`) | `1s` (lazy worker isolate, 3-page window) | Stop timer (gated by `didChangeDependencies` and `routeSettled`) | `DeferredReclaimer` and `dispose()` clear 3-page cache and release Rust single-slot session |
| Process traffic stats (`lib/providers/app_access.dart`) | `1s` (with write-behind overlay) | Stop timer, keep `rev` for `sinceRev` catch-up | `DeferredReclaimer` clears `byKey`/`byBasename` and resets `rev` to `0` |
| Seen processes list (`lib/providers/app_access.dart`) | `1s` coalesced emit while open | Lazy-loaded; background flushes dirty upserts only and evicts flushed auto entries | Retained on disk (`65,535` cap, indexed by `last_seen_ms`); UI cleared on reclaim |
| Requests & logs views (`lib/views/connection/requests.dart`, `lib/views/logs.dart`) | Event push + `300ms` UI throttle (`RequestMessage` gated by `RequestsView`) | Cancel throttler, set `_pendingRefresh` | `DeferredReclaimer` clears list when `autoScrollToEnd` is on, trims to `150` otherwise |
| Dashboard speed & total traffic (`lib/providers/actions/setup.dart`, `common.dart`) | `1s` | Desktop samples into 30-point ring buffer; Android relies on native `TrafficHistory` | None |
| Android notification (`NotificationModule.kt`) | `1s` | Paused while screen is off (`5s` Doze check), resumes on screen on/unlock | None |
| macOS tray title (`lib/manager/tray_manager.dart`, `lib/common/tray.dart`) | `1s` when enabled | Stays live regardless of route or window visibility | None |
| Linux / Windows tray | No speed title shown | Icon/menu updates only | None |
| Dashboard memory card (`lib/views/dashboard/widgets/memory_info.dart`) | `2s` focused / `10s` unfocused (Go stats `6s`) | Stops when off-page (stays live while detail sheet is open) | None |
| Go `core/request_poll.go` / `core/message.go` | `500ms` / `16ms` batch | Slows to `2s` / `250ms` when `!hostActive` or no listener | Feeds traffic & endpoint trackers in background; `RequestMessage` gated by `RequestsView` |

See [.agents/stats-memory-budget.md](stats-memory-budget.md) for the `2 MB` stats budget, write-behind flush rules,
and single-slot endpoint session invariants.

## Deferred Reclamation Contract

`backgroundReclaimDelay` in `lib/common/live_polling.dart` is `20s` on Android and `60s` on desktop, shared with
`AppStateManager`'s global cache reclaim (trimming logs/requests to 150, clearing icon/image caches, releasing idle
decode worker, cooling down Go GC by 10m, and trimming the Windows working set).

- **Covering popup only** (`isTabActive == true && isRouteVisible == false`): stop polling and cancel any pending
  reclaim timer so closing the dialog resumes immediately without losing state.
- **Tab switch or app hidden**: stop polling immediately and schedule a single-slot `DeferredReclaimer` timer. Returning
  before expiry cancels the timer and reuses cached state (`sinceRev` hits Go's `unchanged: true` fast path).

## Page Integration Invariants

- **`RouteSettledMixin` + `didChangeDependencies()`**: views that mix in `RouteSettledMixin` and read
  `PageActivityScope` must override `didChangeDependencies()`, call `super.didChangeDependencies()` first, sync
  `_isTabActive`/`_isRouteVisible` on every change, and gate `_shouldPoll` on `routeSettled`. Otherwise the page never
  notices tab switches or covering routes after its first settle.
- **Live connections resume spikes**:
  - `ConnectionStore` releases the Go delta session immediately when inactive, yet retains `_ranker` and
    `trackerInfos` until `DeferredReclaimer` fires. It marks `_needsSpeedRebaseline = true` while pausing and passes
    `rebaseline: true` to `TrackerSpeedRanker` on the first resumed poll so surviving connections update cumulative
    counters and reset `at` to `now` while holding prior speeds for one tick — preventing division over the pause gap
    and double re-sorting on speed-sorted lists.
  - Returning within `_pollInterval` (`1s`) of `_lastPollFinishedAt` when `trackerInfos` is non-empty schedules the
    remaining delay instead of firing an immediate `full: true` RPC; explicit `refresh()` bypasses this cooldown.
