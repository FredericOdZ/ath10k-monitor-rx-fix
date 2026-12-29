# ATH10K Monitor RX Fix

Experimental Linux ath10k driver patches for raw monitor-mode reception and RX robustness on Qualcomm Atheros QCA6174 hardware.

**Status: Experimental — v0.3.0 RX health observability candidate; nominal runtime and PCI lifecycle validation completed.**

Start with the [cumulative source patch](patches/linux-6.12.122/ath10k-monitor-rx-fix.patch), [build and temporary loading instructions](docs/BUILD_AND_INSTALL.md), [rollback procedure](docs/ROLLBACK.md), and [known limitations](docs/KNOWN_LIMITATIONS.md).

## v0.3.0 — RX health observability

The [v0.3.0 incremental patch](patches/linux-6.12.122/ath10k-monitor-rx-observability-v0.3.0.patch) builds on the unchanged v0.2.8 cumulative patch. It adds 24 per-device diagnostic counters and a read-only debugfs interface. See [counter semantics and build instructions](docs/RX_HEALTH_MONITORING.md) and [nominal validation results](tests/V0.3.0_VALIDATION.md).

The new instrumentation changes the internal module ABI; rebuild all ath10k modules together. It does not intentionally change RX correction logic. Malformed-input and recovery paths were not exercised in the v0.3.0 nominal tests. No production-readiness or lossless-reception claim is made.

## Overview

This project investigates monitor-mode reception failures and RX buffer handling issues observed on Qualcomm Atheros QCA6174 wireless adapters using the Linux ath10k driver.

The investigation identified two distinct problems:

1. Monitor-mode reception producing no captured frames with certain firmware versions.
2. Kernel warnings and inconsistent A-MSDU handling after raw monitor-mode reception was restored using a historical firmware release.

This project documents the investigation and provides defensive driver-side patches addressing the observed RX processing issues.

**The Qualcomm firmware itself has not been modified.**

## Tested environment

| Component | Configuration |
|---|---|
| Wireless chipset | Qualcomm Atheros QCA6174 |
| Hardware revision | hw3.2 |
| PCI device ID | 168c:003e |
| PCI subsystem ID | 168c:3361 |
| Operating system | Debian 13 |
| Linux kernel | 6.12.122+deb13-amd64 |
| Driver | ath10k_pci |
| Firmware API | 6 |
| HTT descriptor path | 32-bit |
| RX frame mode | RAW |
| Hardware cryptography | Enabled |

Testing was performed using PCI passthrough to a Linux virtual machine.

## Observed issues

### Monitor mode without packet reception

The wireless adapter advertised monitor-mode support, but no packets were captured despite successful interface configuration and channel selection.

The issue persisted across multiple Linux kernel versions and monitor interface configurations.

### Missing firmware RAW-mode support

The firmware version:

`WLAN.RM.4.4.1-00309`

did not expose the RAW-mode capability required by the tested configuration.

A historical firmware release:

`RM.4.4.1.c2-00057-QCARMSWP-1`

restored monitor-mode reception when combined with:

```bash
modprobe ath10k_core frame_mode=0 cryptmode=0
```

This command assumes that the module is not already loaded.

### Kernel warnings during RX processing

After restoring reception, repeated kernel warnings were observed in the following call path:

```text
skb_trim
  ath10k_htt_rx_h_mpdu
    ath10k_htt_txrx_compl_task
      ath10k_pci_napi_poll
```

Source and disassembly analysis identified the FCS removal operation in the RAW undecapsulation path as the relevant call site.

### Incomplete A-MSDU aggregates

Additional warnings were observed during prolonged reception:

```text
invalid amsdu len 12502, left 10754
invalid amsdu len 3601, left 1853
invalid amsdu len 11530, left 9782
```

In these three examples, the difference between announced and remaining length is 1748 bytes. Later endurance observations also included 3796 and 5844 bytes (1748 plus one or two 2048-byte continuation buffers).

This corresponds to the usable payload capacity of the first RX buffer in the tested configuration:

```text
HTT RX buffer size       : 2048 bytes
RX descriptor size       :  300 bytes
Initial payload capacity : 1748 bytes
```

This relationship provides a useful diagnostic observation but does not establish the underlying firmware root cause.

## Implemented changes

| ID | Description |
|---|---|
| RX-001 | Defensive RX buffer linearization before undecapsulation |
| RX-002 | Internal marking of incomplete RX aggregates |
| RX-003 | Controlled rejection of invalid aggregates |
| RX-004 | Accurate accounting of attached fragment lengths |
| RX-005 | RX buffer cleanup on reconstruction failure |
| RX-006 | HTT descriptor boundary validation |
| RX-007 | HTT header validation |
| RX-008 | Detection of excess fragments |
| RX-009 | Driver recovery for selected malformed RX indications |

Each modification is associated with a permanent technical identifier. The cumulative patch includes inline `ATH10K MONITOR RX FIX` annotations and stable decision identifiers.

The patches are primarily intended to improve robustness of the tested 32-bit HTT monitor RX path.

## Validation results

The historical v0.1–v0.2.7 captures listed below were performed at 5500 MHz using HT20 monitor-mode reception. Separate v0.3.0 results are linked above.

| Version | Duration | Captured packets | Kernel capture drops | skb_trim warnings |
|---|---:|---:|---:|---:|
| v0.1 | 5 min | 29,488 | 0 | 0 |
| v0.1 | 1 hour | 255,639 | 0 | 0 |
| v0.2.1 | 5 min | 45,242 | 0 | 0 |
| v0.2.1 | 1 hour | 287,755 | 0 | 0 |
| v0.2.5 | 30 sec | 2,486 | 0 | 0 |
| v0.2.5 | 5 min | 62,727 | 0 | 0 |
| v0.2.5 | 1 hour | 469,281 | 0 | 0 |
| v0.2.6 | 5 min | 25,541 | 0 | 0 |
| v0.2.7 | 5 min | 22,416 | 0 | 0 |
| v0.2.7 (public harness smoke test) | 30 sec | 2,090 | 0 | 0 |

The older v0.2.1 logs show incomplete aggregates and corresponding controlled-discard diagnostics. Because the interface was not always stopped at the capture boundary, historical journal totals are not asserted as exact one-hour counts.

The five-minute v0.2.5 test reported no monitored kernel anomalies, driver recovery events or firmware crashes.

The v0.2.5 one-hour test recorded 12 incomplete aggregate diagnostics followed by 12 corresponding controlled-discard diagnostics, with no monitored `skb_trim`, crash or recovery events. The later v0.2.6 and v0.2.7 tests were short regression tests, not new endurance tests.

v0.2.8 packages the v0.2.7 sources as a cumulative patch against the exact Debian source archive. Forward and reverse source reconstruction, independent compilation of three modules, and 7,698 selected executable relocation checks succeeded. Complete ELF identity was not established; the independently rebuilt v0.2.8 modules were not loaded separately. See [reproducibility](docs/REPRODUCIBILITY.md) and [public harness validation](tests/PUBLIC_HARNESS_VALIDATION.md).

These results represent experimental observations rather than controlled performance benchmarks.

Differences in captured packet counts must not be interpreted as measured performance improvements.

Zero kernel capture drops does not imply complete reception of all over-the-air traffic.

## Project scope

This project aims to:

- Restore functional raw monitor-mode reception on the tested hardware.
- Improve RX buffer handling robustness.
- Reject inconsistent or incomplete aggregates safely.
- Improve validation of firmware-provided HTT descriptors.
- Document the investigation and provide reproducible testing procedures.
- Preserve the technical rationale behind each modification.
- Facilitate independent review and future maintenance.

This project does not claim to:

- Repair the internal Qualcomm firmware implementation.
- Support every ath10k-compatible chipset.
- Provide exhaustive validation of all RX processing paths.
- Guarantee complete wireless frame reception.
- Replace the official upstream Linux ath10k driver.

## Known limitations

- Historical firmware security has not been audited.
- The underlying firmware behavior remains incompletely understood.
- The 64-bit HTT receive path has not been comprehensively validated.
- Additional malformed-input and error-path testing is required.
- Long-duration validation remains in progress.
- Regulatory-domain behavior requires further investigation.
- Socket buffer memory accounting requires further review.
- The patch set is not considered production-ready.

## Documentation

The following documentation accompanies the source patch:

| Document | Description |
|---|---|
| [docs/FIRMWARE_COMPATIBILITY.md](docs/FIRMWARE_COMPATIBILITY.md) | Firmware selection and compatibility |
| [docs/INVESTIGATION.md](docs/INVESTIGATION.md) | Technical investigation history |
| [docs/DESIGN_DECISIONS.md](docs/DESIGN_DECISIONS.md) | Rationale behind each modification |
| [docs/RX_ARCHITECTURE.md](docs/RX_ARCHITECTURE.md) | RX processing architecture |
| [docs/ROOT_CAUSE_ANALYSIS.md](docs/ROOT_CAUSE_ANALYSIS.md) | Analysis of observed failure mechanisms |
| [docs/BUILD_AND_INSTALL.md](docs/BUILD_AND_INSTALL.md) | Compilation and installation instructions |
| [docs/ROLLBACK.md](docs/ROLLBACK.md) | Original driver restoration procedure |
| [docs/VALIDATION.md](docs/VALIDATION.md) | Experimental validation results |
| [docs/KNOWN_LIMITATIONS.md](docs/KNOWN_LIMITATIONS.md) | Remaining limitations and open questions |
| [docs/REPRODUCIBILITY.md](docs/REPRODUCIBILITY.md) | Independent source reconstruction and compilation |
| [docs/SOURCE_PROVENANCE.md](docs/SOURCE_PROVENANCE.md) | Exact source checksums |
| [tests/PUBLIC_HARNESS_VALIDATION.md](tests/PUBLIC_HARNESS_VALIDATION.md) | Sanitized public harness validation |
| [CHANGELOG.md](CHANGELOG.md) | Version history |
| [AGENTS.md](AGENTS.md) | Technical maintenance guidelines |

## Development roadmap

- [x] Identify the monitor-mode reception failure.
- [x] Identify a compatible historical firmware.
- [x] Restore RAW monitor-mode reception.
- [x] Investigate skb_trim warnings.
- [x] Implement defensive RX buffer linearization.
- [x] Implement incomplete aggregate rejection.
- [x] Improve fragment length accounting.
- [x] Introduce HTT descriptor boundary checks.
- [x] Introduce HTT header validation.
- [x] Develop a reproducible validation harness.
- [x] Consolidate experimental patches into v0.2.5.
- [ ] Complete extended endurance testing.
- [x] Add source-code annotations and stable identifiers.
- [x] Prepare cumulative source patch.
- [ ] Prepare separately reviewable upstream-oriented patches.
- [x] Document build, rollback and source reconstruction.
- [x] Validate the public test harness on a nominal 30-second test.
- [ ] Perform malformed-input testing.
- [ ] Validate driver recovery paths.
- [ ] Review PPDU state handling.
- [ ] Review socket buffer memory accounting.
- [ ] Extend hardware compatibility testing.
- [ ] Obtain independent technical review.
- [ ] Evaluate potential upstream submission.

## Upstream relationship

This is an independent experimental patch set based on the Linux ath10k driver.

It is not affiliated with Qualcomm or the Linux kernel maintainers and has not been accepted upstream.

The original upstream Linux kernel and linux-firmware projects remain the authoritative sources for their respective components.

- Linux kernel: https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/
- Linux firmware: https://gitlab.com/kernel-firmware/linux-firmware
- ath10k documentation: https://wireless.docs.kernel.org/en/latest/en/users/drivers/ath10k.html

## Licensing

Original Linux source copyright notices and applicable licenses are retained.

Original project code contributions use ISC; original documentation uses CC BY 4.0. Upstream code excerpts and third-party material retain their applicable licenses. See [LICENSE.md](LICENSE.md).

Firmware binaries are not distributed by this repository.

## Contributions

Technical reviews, reproducible test results, hardware compatibility reports and feedback from Linux wireless driver developers are welcome.

Contributors are encouraged to distinguish confirmed observations from hypotheses and to document the exact hardware, firmware and kernel versions used during testing.

## Disclaimer

This project contains experimental kernel driver modifications.

Incorrect driver behavior may result in system instability, kernel crashes, wireless connectivity loss or unexpected hardware behavior.

Users should maintain a reliable rollback procedure and comply with applicable local radio regulations.

Use at your own risk.
