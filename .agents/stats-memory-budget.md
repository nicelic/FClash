# Stats and High-Frequency Data Memory Budget

Per-process endpoint caps in `rust/crates/fc_ffi/src/stats/endpoints.rs` remain fixed at `65,535` IPs and `65,535`
domains (`MAX_PER_BUCKET`, `MAX_PROCESSES = 65_535`). Memory stays bounded by keeping hot state inside an explicit ~2 MB
budget, batching disk writes, and streaming only the open page into Dart.

## 2 MB Budget Allocation

| Layer | Budget | Contents | Release / Overflow |
| --- | ---: | --- | --- |
| Rust `WriteBehindBuffer` (`rust/crates/fc_ffi/src/stats/write_buffer.rs`) | `768 KB` | Coalesced `traffic` and `endpoints` deltas awaiting flush | Single `redb` write transaction every `30s`, at `576 KB` (75% watermark), on `hidden`/`paused`/`detached`, `close`, or `reset`; shrinks maps when capacity > `256` |
| `redb` page cache (`endpoints.rs::open_db_file`) | `512 KB` | Hot B-tree pages via `Database::builder().set_cache_size(...)` | Hard cap inside `redb` |
| Rust `ActiveAppSession` (`endpoints.rs`) | `512 KB` | Single-slot sparse page checkpoints (`CHECKPOINT_STRIDE = 4`) for the one open app | Replaced immediately when switching app A -> B; cleared on `releaseEndpointsSession()` / `reset` / `close` |
| Dart `_EndpointWindowCache` (`lib/views/app_access_endpoints.dart`) | `256 KB` | At most 3 segments `[prev, cur, next]` for the open app | Old outer segment dropped on slide; all 3 cleared on random jump, layout/sort/search change, target switch, reclaim, or `dispose()` |

## Key Invariants

1. **Interval flush protects flash storage**: Go `core/request_poll.go` and Concord still emit stats deltas as traffic
   flows, yet Rust `fc-stats-writer` only merges them into `WriteBehindBuffer`. Reads overlay `in_flight` + pending
   dirty entries without forcing a disk write or double-counting.
2. **Schema v3 zero-lookup indices**: `ep_idx_count_v3` stores `last_seen: i64` and `ep_idx_recent_v3` stores
   `count: u64`, eliminating secondary lookups into `ep_entries`. `ep_proc_by_base` indexes lowercase basenames so
   `processName` queries avoid scanning all `PROC_META` rows.
3. **No false `rev` bumps at cap**: Once `ip_limit` or `domain_limit` is persisted as `true`, overflow entries are
   dropped silently without incrementing `meta.rev` or rewriting `PROC_META`.
4. **3-segment sliding window**: Moving `2 -> 3` drops segment `1`, promotes `2 -> prev` and `3 -> cur`, and prefetches
   `4 -> next` on a lazy worker isolate (`fc-stats-reader`). Switching target keys or closing the view immediately kills
   the worker isolate and calls `flclash_stats_endpoints_release_session()`.
5. **`SeenProcesses` stays lazy and incremental**: `SeenProcessesStore` does not preload all rows on startup and keeps
   only a `4096`-entry hashed connection dedup set instead of a `65,535`-entry UUID map. Background flushes use
   `seenProcessesUpsertBatch` (backed by `idx_seen_processes_last_seen`) and evict flushed non-manual rows while closed.
6. **Stream gating and map compaction**:
   - `RequestsView` ref-counts `requestsStreamActiveProvider` so `RequestMessage` is skipped while closed; Go keeps
     counting `totalSeenRequests` and feeding `processStatsCollector` unconditionally.
   - `processStatsCollector.cursors` (Go), `ConnectionStore` (Rust), and `ConcordStreamEngine` (Rust) compact sparse
     maps after traffic spikes.
   - `AppStateManager._reclaimCaches()` clears IP detail/risk keep-alives and `ipCacheStore` memory, flushes
     `RustStatsFfi`, and invokes `flushDnsCache()` on OS low-memory pressure (`didHaveMemoryPressure`).
7. **DNS cache note**: Each mihomo `Resolver` allocates its own `lru`/`arc` cache sized by `cache-max-size` (`4096` by
   default). Keep mobile profiles conservative and avoid adding a Dart-side DNS history list without reusing the
   write-behind + gated stream + 3-segment window design above.
