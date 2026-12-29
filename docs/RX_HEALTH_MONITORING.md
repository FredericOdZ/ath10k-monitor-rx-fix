# RX health monitoring — v0.3.0

Experimental diagnostic instrumentation for the existing RX correction patch set. The counters describe driver processing, not threat detection, RF completeness, or loss of individual over-the-air frames. Some counters are limited to the monitor-mode 32-bit HTT path, while others are more general.

## Build and compatibility

Use the exact Debian Linux source package 6.12.122-1 and matching headers, as documented in [BUILD_AND_INSTALL.md](BUILD_AND_INSTALL.md). On a clean source tree apply the existing v0.2.8 cumulative patch first; then apply the incremental patch from the same kernel source root:

```bash
patch --dry-run --fuzz=0 -p1 < /path/to/ath10k-monitor-rx-fix.patch
patch --fuzz=0 -p1 < /path/to/ath10k-monitor-rx-fix.patch
patch --dry-run --fuzz=0 -p1 < /path/to/ath10k-monitor-rx-observability-v0.3.0.patch
patch --fuzz=0 -p1 < /path/to/ath10k-monitor-rx-observability-v0.3.0.patch
```

Recompile all ath10k modules applicable to the target together. The per-device structure changes size; the reference build changed 56 of 57 exported symbol CRCs. Never mix core and transport modules from different builds. Retain the original modules and follow the temporary-loading and [rollback](ROLLBACK.md) procedures. If reversing the patches, reverse v0.3.0 first, then v0.2.8, with zero fuzz. No installation or firmware changes are performed by the patches.

## Diagnostic interface

With CONFIG_DEBUG_FS enabled and debugfs mounted, a per-device directory `ath10k_monitor_rx-<bus>-<device>` exposes `stats` with mode 0400. Example discovery and read:

```bash
sudo find /sys/kernel/debug -maxdepth 2 -path '*/ath10k_monitor_rx-*/stats'
# Read the exact path reported above using sudo cat.
```

One key and integer per line. The first entry is `schema_version 1`. There are 24 cumulative atomic counters, with no reset operation. Reset occurs on recreation of the device. Individual reads are atomic; a full report is not a transactional snapshot during RX. Use differences between quiescent snapshots of the same device lifetime. Treat resets or schema changes as new measurement epochs.

| Counter | Meaning |
|---|---|
| rx_indications | In-order RX indications entering the handler, before the confused-state check |
| rx_aggregates | Successfully extracted aggregates, before possible rejection |
| rx_msdus | Initial MSDUs entering the monitor 32-bit reconstruction path |
| rx_continuation_buffers | Successfully retrieved continuation buffers in that path |
| rx_incomplete | Reconstructions ending with missing announced payload bytes |
| rx_missing_bytes | Sum of remaining announced bytes; not RF loss |
| rx_incomplete_initial_only | Incomplete, no continuation buffer |
| rx_incomplete_one_continuation | Incomplete, one continuation |
| rx_incomplete_two_continuations | Incomplete, two continuations |
| rx_incomplete_more_continuations | Incomplete, more than two continuations |
| rx_excess_fragments | Continuations retrieved after announced payload accounted for |
| rx_invalid_generic_headers | Insufficient linear head length for the generic HTT header |
| rx_invalid_in_ord_headers | Nonlinear or too-short in-order HTT header |
| rx_short_descriptor_lists | In-order indications with insufficient descriptor data under the checked bound |
| rx_descriptor_bounds | Descriptor cursor reaches its bounds in the checked 32-bit paths |
| rx_buffer_pop_failures | Failed initial/continuation buffer retrieval in the instrumented paths |
| rx_linearize_attempts | Nonlinear buffers entering defensive linearization |
| rx_linearize_successes | Successful linearizations |
| rx_linearize_failures | Failed linearizations |
| rx_invalid_drops | Marked aggregate discards in the targeted path |
| rx_invalid_dropped_msdus | Number of queued MSDUs in these discarded aggregates |
| rx_recovery_header | Recovery requests from invalid in-order header checks |
| rx_recovery_descriptor | Recovery requests from short 32-bit descriptor-list checks |
| rx_recovery_processing | Recovery requests from pop-list or extraction failures |

Recovery requests are not confirmation that recovery completed. Individual counters have different scopes and cannot be equated to capture counts. A zero value can mean a code path was not exercised, rather than proof of correctness.

The interface uses protected debugfs file operations and is removed before device unregister. The nominal lifecycle test below confirms one detach and reattach with an old file descriptor, not exhaustive concurrency or hotplug safety.

## Scope

No packet payloads or network identifiers are stored by these counters. The existing public test harness is unchanged; it does not yet collect the new counters automatically. Independent v0.3.0 compilation against a freshly extracted Debian tree and runtime testing of the resulting public patch remain pending. See [validation](../tests/V0.3.0_VALIDATION.md) and [known limitations](KNOWN_LIMITATIONS.md).
