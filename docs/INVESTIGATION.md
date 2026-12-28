# Investigation History

## 1. Introduction

This document reconstructs the technical investigation that led to the ATH10K Monitor RX Fix patch set.

The investigation began in December 2026.

Its initial objective was to restore functional monitor-mode reception on Qualcomm Atheros QCA6174 hardware.

The scope subsequently expanded to RX buffer handling, fragment reconstruction and HTT descriptor validation.

This history is reconstructed from experimental observations, kernel logs, archived source files and compiled modules. It is not a complete contemporaneous laboratory notebook.

## 2. Phase I — Initial monitor-mode failure

### Symptoms

The wireless adapter was correctly detected by Linux.

The ath10k driver initialized successfully and exposed a wireless interface.

Managed-mode scanning worked.

Monitor mode could be configured, but packet capture returned no frames.

### Initial hypotheses

Potential causes included:

- Linux kernel regression.
- Incorrect monitor interface configuration.
- Incorrect channel selection.
- Firmware incompatibility.
- Hardware limitations.
- Virtualization-related behavior.

### Kernel versions tested

| Kernel | Environment | Result |
|---|---|---|
| 7.0.14-36-pve | Native host | No reception |
| 7.0.14-16-pve | Native host | No reception |
| 6.8.12-43-pve | Native host | No reception |
| 6.12.122+deb13-amd64 | Linux virtual machine | No reception with original firmware |

The virtual machine received direct PCI access to the wireless adapter.

The repeated failure across different environments reduced confidence in a kernel-version-specific explanation.

It did not conclusively exclude every kernel or virtualization-related cause.

## 3. Phase II — Interface configuration

Multiple monitor configurations were tested:

- Conversion of the existing wireless interface to monitor mode.
- Creation of a separate monitor interface.
- Explicit channel selection.
- HT20 channel width.
- Control-frame reception.
- Other-BSS reception.
- Multiple 2.4 GHz channels.
- 5 GHz channel 100.

None restored reception with the original firmware.

The adapter continued to detect nearby wireless networks in managed mode.

## 4. Phase III — Firmware capability investigation

The original API 6 firmware did not advertise RAW-mode support.

Attempts to enable RAW mode or software cryptography produced firmware capability errors.

An older API 4 firmware was tested without success.

A historical API 6 firmware, RM.4.4.1.c2-00057-QCARMSWP-1, was subsequently identified.

This firmware advertised RAW-mode support.

With frame_mode=0 and cryptmode=0, monitor-mode reception became functional.

The initial reception problem was therefore resolved for the tested configuration through firmware selection and driver configuration.

The internal reason for the original firmware's monitor-mode behavior remains unknown.

Detailed firmware information is available in [FIRMWARE_COMPATIBILITY.md](FIRMWARE_COMPATIBILITY.md).

## 5. Phase IV — Discovery of RX buffer warnings

After reception was restored, prolonged capture revealed kernel warnings in skb_trim.

The relevant call path was:

```text
skb_trim
  ath10k_htt_rx_h_mpdu
    ath10k_htt_txrx_compl_task
      ath10k_pci_napi_poll
```

### Initial five-minute tests

| Configuration | Captured packets | skb_trim warnings |
|---|---:|---:|
| RAW, hardware cryptography | 11,479 | 2 |
| RAW, software cryptography | 25,127 | 5 |

No kernel capture drops were reported.

Changing the cryptography configuration did not eliminate the warnings.

The investigation therefore focused on RX buffer representation and undecapsulation.

## 6. Phase V — Source and disassembly analysis

The original ath10k_core kernel module was extracted and disassembled.

The reported warning call site was associated with the following operation in ath10k_htt_rx_h_undecap_raw:

```c
skb_trim(msdu, msdu->len - FCS_LEN);
```

This operation removes the frame check sequence.

The Linux skb_trim implementation expects a linear buffer when an actual trim is required.

The warning was consistent with a non-linear RX buffer reaching this operation.

Register values recorded in the warning traces repeatedly exhibited a difference of 1744 bytes.

This observation was retained for subsequent analysis.

## 7. Phase VI — Defensive linearization

Patch RX-001 was introduced.

Non-linear RX buffers were linearized before undecapsulation.

If linearization failed, the affected MSDU was removed from the queue and released.

The modified driver was compiled against the exact running kernel headers.

A temporary module-loading procedure was used instead of replacing the distribution-provided modules.

### Validation

| Duration | Captured packets | skb_trim warnings |
|---|---:|---:|
| 5 minutes | 29,488 | 0 |
| 1 hour | 255,639 | 0 |

No recurrence of the targeted skb_trim warning was observed during these tests.

This provided experimental support for the defensive linearization approach.

It did not establish that all RX buffer representations were now valid.

## 8. Phase VII — Discovery of incomplete A-MSDU aggregates

The one-hour test revealed additional warnings:

```text
invalid amsdu len 12502, left 10754
invalid amsdu len 3601, left 1853
invalid amsdu len 11530, left 9782
```

Each reported difference was 1748 bytes.

The investigation examined:

- HTT_RX_BUF_SIZE.
- RX descriptor layout.
- Initial RX payload capacity.
- A-MSDU fragment reconstruction.
- Firmware-provided length fields.
- Fragment-list ownership.
- Linux socket buffer length accounting.

The following values were confirmed:

```text
HTT_RX_BUF_SIZE               = 2048
sizeof(struct htt_rx_desc_v1) =  300
Initial RX payload capacity   = 1748
FCS_LEN                       =    4
```

The previously observed 1744-byte difference corresponds numerically to 1748 minus 4.

This correlation is technically significant but does not establish a causal relationship between every warning and the underlying firmware behavior.

## 9. Phase VIII — Invalid aggregate handling

Source inspection identified a path in which an incomplete monitor-mode aggregate could generate a warning while still returning success.

Two defensive changes were introduced:

- RX-002: mark inconsistent RX aggregates.
- RX-003: reject marked aggregates before normal processing.

The existing socket buffer control area was extended with an internal validity flag.

Structure inspection confirmed that the additional flag fitted within the existing structure size in the tested build.

### Validation

During the subsequent one-hour test:

- 287,755 packets were captured.
- No kernel capture drops were reported.
- Three incomplete aggregates were detected during capture.
- Three corresponding controlled rejection events were recorded.
- No skb_trim warnings were observed.

The interface remained active after the capture ended.

A total of 24 incomplete aggregate warnings and 24 corresponding rejection events were recorded, including 21 after the capture period.

This provided evidence that the newly introduced rejection path was exercised successfully.

## 10. Phase IX — Fragment accounting

Further inspection identified a discrepancy between the announced aggregate length and the amount of data actually attached to a socket buffer.

The investigation examined the Linux networking implementations of:

- skb_linearize.
- __pskb_pull_tail.
- skb_copy_bits.
- pskb_expand_head.
- Socket buffer fragment-list release.

The announced aggregate length could be used to initialize non-linear length accounting before all corresponding fragments had been attached.

This created a potential inconsistency between buffer metadata and the actual fragment chain.

RX-004 was introduced to account for attached fragment lengths incrementally.

RX-005 was introduced to release the current MSDU when reconstruction failed before the buffer had been queued.

These changes were based on source analysis.

The relevant failure paths have not yet been exhaustively reproduced through fault injection.

## 11. Phase X — HTT descriptor validation

The investigation expanded to the boundaries of firmware-provided HTT indications.

The 32-bit monitor reconstruction path could advance its descriptor pointer while processing continuation fragments.

Additional checks were introduced to constrain descriptor traversal to the available indication data.

The following changes were developed:

- RX-006: descriptor boundary validation.
- RX-007: HTT header validation.
- RX-008: detection of excess fragments.
- RX-009: recovery handling for selected malformed 32-bit indications.

The objective was to prevent unsafe descriptor access and avoid continuing RX processing with a potentially inconsistent receive ring.

The recovery behavior requires additional dedicated validation.

## 12. Phase XI — Consolidated patch set

The changes were consolidated into version v0.2.5.

The resulting modules were successfully compiled and temporarily loaded.

The module version magic matched the running kernel.

The exported symbol version information remained unchanged relative to the preceding experimental build.

### Initial validation

| Duration | Captured packets | Kernel capture drops | Monitored kernel anomalies |
|---|---:|---:|---:|
| 30 seconds | 2,486 | 0 | 0 |
| 5 minutes | 62,727 | 0 | 0 |

The five-minute test reported:

- Mean non-idle CPU usage: 0.27%.
- Maximum non-idle CPU usage: 1.00%.
- Mean free memory: 3168.6 MiB.
- No transmitted packets.
- Successful automatic interface shutdown.

CPU and memory measurements apply to the complete test virtual machine, not exclusively to the driver.

The packet counts were obtained under uncontrolled radio traffic conditions and must not be interpreted as comparative throughput measurements.

Long-duration validation remains in progress.

## 13. Phase XII — Maintainability

Version v0.2.6 is intended to document the patch set without introducing functional changes.

Each modification receives a permanent technical identifier and an explanation of:

- The observed or identified problem.
- The rationale for the modification.
- The expected invariants.
- The affected processing path.
- The remaining uncertainties.
- The associated experimental evidence.

The objective is to allow independent developers and future maintainers to understand the reasons behind each modification without relying on undocumented historical knowledge.

Detailed technical decisions are documented in [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md).

## 14. Investigation summary

| Phase | Result | Associated change |
|---|---|---|
| Initial monitor failure | Reproduced across multiple kernels | — |
| Interface configuration | Configuration changes did not restore reception | — |
| Firmware investigation | RAW reception restored | FW-001 |
| RX buffer warnings | Targeted skb_trim call site identified | RX-001 |
| Incomplete aggregates | Detection and controlled rejection | RX-002, RX-003 |
| Fragment reconstruction | Length accounting and cleanup improved | RX-004, RX-005 |
| HTT validation | Defensive structural checks introduced | RX-006 to RX-009 |
| Memory accounting review | Existing truesize behavior retained pending evidence | MEM-001 |
| Automated validation | Repeatable capture and measurement procedure | TEST-001 |
| Maintainability | Technical documentation in preparation | v0.2.6 |

## 15. Investigation conclusions

The investigation established that:

1. Monitor-mode reception could be restored using a historical RAW-capable firmware.
2. The targeted skb_trim warnings were associated with RAW undecapsulation.
3. No recurrence of the targeted skb_trim warnings was observed after defensive linearization during the reported tests.
4. Incomplete aggregates could be detected and rejected through a dedicated validation path.
5. Additional RX robustness improvements could be identified through source inspection.

The investigation did not establish:

- The internal firmware root cause.
- Complete correctness of every RX path.
- Compatibility with all ath10k hardware.
- Exhaustive reception of over-the-air traffic.
- Production readiness of the experimental patch set.

## 16. Related documentation

- [Project overview](../README.md)
- [Firmware compatibility](FIRMWARE_COMPATIBILITY.md)
- [Design decisions](DESIGN_DECISIONS.md)

---

Part of the ATH10K Monitor RX Fix experimental patch set.
