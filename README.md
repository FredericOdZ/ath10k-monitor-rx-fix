# ATH10K Monitor RX Fix

Experimental Linux ath10k driver patches for reliable raw monitor-mode reception on Qualcomm Atheros QCA6174 hardware.

**Status: Experimental — validation in progress.**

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
| Linux kernel | 6.12.122 |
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

The difference between the reported length and remaining length was consistently 1748 bytes in the targeted observations.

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

Each modification is associated with a permanent technical identifier. Detailed source-code annotations are being prepared.

The patches are primarily intended to improve robustness of the tested 32-bit HTT monitor RX path.

## Validation results

All captures listed below were performed at 5500 MHz using HT20 monitor-mode reception.

| Version | Duration | Captured packets | Kernel capture drops | skb_trim warnings |
|---|---:|---:|---:|---:|
| v0.1 | 5 min | 29,488 | 0 | 0 |
| v0.1 | 1 hour | 255,639 | 0 | 0 |
| v0.2.1 | 5 min | 45,242 | 0 | 0 |
| v0.2.1 | 1 hour | 287,755 | 0 | 0 |
| v0.2.5 | 30 sec | 2,486 | 0 | 0 |
| v0.2.5 | 5 min | 62,727 | 0 | 0 |

During the one-hour v0.2.1 test, three incomplete aggregates were detected and rejected through the newly introduced validation path.

The five-minute v0.2.5 test reported no monitored kernel anomalies, driver recovery events or firmware crashes.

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

The following technical documentation is being prepared:

| Document | Description |
|---|---|
| `docs/FIRMWARE_COMPATIBILITY.md` | Firmware selection and compatibility |
| `docs/INVESTIGATION.md` | Technical investigation history |
| `docs/DESIGN_DECISIONS.md` | Rationale behind each modification |
| `docs/RX_ARCHITECTURE.md` | RX processing architecture |
| `docs/ROOT_CAUSE_ANALYSIS.md` | Analysis of observed failure mechanisms |
| `docs/BUILD_AND_INSTALL.md` | Compilation and installation instructions |
| `docs/ROLLBACK.md` | Original driver restoration procedure |
| `docs/VALIDATION.md` | Experimental validation results |
| `docs/KNOWN_LIMITATIONS.md` | Remaining limitations and open questions |
| `CHANGELOG.md` | Version history |
| `AGENTS.md` | Technical maintenance guidelines |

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
- [ ] Complete source-code documentation.
- [ ] Publish individual and cumulative patches.
- [ ] Publish reproducible build instructions.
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

Modifications to existing Linux source files remain subject to the applicable source-file licensing terms.

Firmware binaries are not distributed by this repository.

## Contributions

Technical reviews, reproducible test results, hardware compatibility reports and feedback from Linux wireless driver developers are welcome.

Contributors are encouraged to distinguish confirmed observations from hypotheses and to document the exact hardware, firmware and kernel versions used during testing.

## Disclaimer

This project contains experimental kernel driver modifications.

Incorrect driver behavior may result in system instability, kernel crashes, wireless connectivity loss or unexpected hardware behavior.

Users should maintain a reliable rollback procedure and comply with applicable local radio regulations.

Use at your own risk.
