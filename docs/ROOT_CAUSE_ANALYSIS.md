# Root Cause Analysis

## 1. Purpose

This document describes the observed failures, identified driver-side mechanisms and remaining hypotheses behind the ATH10K Monitor RX Fix experimental patch set.

The analysis distinguishes between:

- Direct experimental observations.
- Findings established through source-code inspection.
- Findings established through compiled structure inspection.
- Hypotheses supported by numerical correlations.
- Unresolved firmware-side behavior.

The term root cause analysis does not imply that the internal Qualcomm firmware root cause has been conclusively identified.

## 2. Executive summary

The investigation identified two successive problem classes:

1. Monitor-mode reception failure with the original firmware.
2. RX buffer processing anomalies after reception was restored using a historical RAW-capable firmware.

The first problem was resolved experimentally through firmware selection and driver configuration.

The second motivated defensive modifications to the Linux ath10k driver.

The principal driver-side findings concern:

- Non-linear socket buffers reaching linear-only trim operations.
- Incomplete receive aggregates being reported without immediate rejection.
- Potential inconsistencies between announced and attached fragment lengths.
- Incomplete ownership cleanup on selected error paths.
- Insufficient explicit descriptor boundary validation.

The Qualcomm firmware binary remains unmodified.

## 3. Evidence classification

The following classifications are used throughout this document.

| Classification | Meaning |
|---|---|
| Observed | Directly recorded during testing |
| Source-confirmed | Established through inspection of the reference source code |
| Build-confirmed | Established through compiled module or structure inspection |
| Supported hypothesis | Consistent with available evidence but not conclusively demonstrated |
| Unresolved | Insufficient evidence to establish a cause or conclusion |

A successful defensive modification does not necessarily establish the original cause of the malformed input.

## 4. Reference environment

| Component | Configuration |
|---|---|
| Chipset | Qualcomm Atheros QCA6174 |
| Hardware revision | hw3.2 |
| Kernel | Debian Linux 6.12.122 |
| Driver | ath10k_pci |
| Firmware | RM.4.4.1.c2-00057-QCARMSWP-1 |
| Firmware API | 6 |
| HTT version | 3.56 |
| RX frame mode | RAW |
| Hardware cryptography | Enabled |
| HTT descriptor architecture | 32-bit |
| RX descriptor structure | htt_rx_desc_v1 |

Unless otherwise stated, source-code findings refer to the tested Debian kernel source.

## 5. Failure A — Monitor mode without reception

### 5.1 Observed symptoms

The wireless adapter initialized successfully.

Managed-mode scanning worked.

The driver advertised monitor-mode capability.

However, no packets were captured in monitor mode with the original firmware.

The failure persisted across multiple tested kernels, interface configurations and frequency selections.

**Classification: Observed.**

### 5.2 Firmware capability errors

The original firmware did not advertise RAW-mode support.

Attempts to enable RAW mode resulted in:

```text
rawmode = 1 requires support from firmware
```

Attempts to enable software cryptography resulted in:

```text
cryptmode > 0 requires raw mode support from firmware
```

These messages established that the requested configurations depended on firmware capabilities that were not available.

**Classification: Observed.**

### 5.3 Successful firmware substitution

The historical firmware:

`RM.4.4.1.c2-00057-QCARMSWP-1`

advertised RAW-mode support.

Functional monitor reception was obtained using:

```bash
modprobe ath10k_core frame_mode=0 cryptmode=0
```

Native frame mode did not restore reception in the tested configuration.

**Classification: Observed.**

### 5.4 Conclusion

Firmware selection and RAW frame configuration were sufficient to restore reception on the tested hardware.

The evidence does not establish why the original firmware failed to provide functional monitor reception internally.

It also does not establish that the absence of the RAW-mode capability flag alone explains every aspect of the original failure.

**Firmware-side root cause: Unresolved.**

**Associated decision: FW-001.**

## 6. Failure B — skb_trim warnings

### 6.1 Observed call path

After monitor reception was restored, kernel warnings were recorded during packet capture.

The relevant call path was:

```text
skb_trim
  ath10k_htt_rx_h_mpdu
    ath10k_htt_txrx_compl_task
      ath10k_pci_napi_poll
```

The warnings occurred with both hardware and software cryptography.

### 6.2 Initial observations

| Configuration | Capture duration | Captured packets | skb_trim warnings |
|---|---:|---:|---:|
| RAW, hardware cryptography | 5 minutes | 11,479 | 2 |
| RAW, software cryptography | 5 minutes | 25,127 | 5 |

Changing cryptography mode did not eliminate the warnings.

The packet counts were obtained under uncontrolled radio conditions and do not constitute a throughput comparison.

### 6.3 Call-site identification

Disassembly of the original ath10k_core module associated the reported call site with the following operation in ath10k_htt_rx_h_undecap_raw:

```c
skb_trim(msdu, msdu->len - FCS_LEN);
```

This operation removes the frame check sequence.

FCS_LEN is four bytes.

**Classification: Source-confirmed and build-confirmed.**

### 6.4 Linux socket buffer requirements

The relevant Linux skb_trim implementation expects a linear socket buffer when trimming is required.

A non-linear skb contains data outside its initial linear data area.

Passing such a buffer to a linear-only trimming operation can trigger a warning.

The observed call site and warning behavior were consistent with this mechanism.

### 6.5 Defensive correction

RX-001 introduces a linearization check before undecapsulation.

Conceptually:

```mermaid
flowchart TD
    A["Received MSDU"]
    B{"Non-linear buffer?"}
    C["Linearize buffer"]
    D{"Success?"}
    E["Release affected MSDU"]
    F["Continue undecapsulation"]
    G["FCS removal"]

    A --> B
    B -->|No| F
    B -->|Yes| C
    C --> D
    D -->|No| E
    D -->|Yes| F
    F --> G
```

The modification prevents a non-linear buffer from entering the targeted undecapsulation path without successful linearization.

The check is placed before generic undecapsulation, so its scope extends beyond RAW monitor reception.

### 6.6 Validation

| Patched version | Duration | Captured packets | skb_trim warnings |
|---|---:|---:|---:|
| v0.1 | 5 minutes | 29,488 | 0 |
| v0.1 | 1 hour | 255,639 | 0 |
| v0.2.1 | 1 hour | 287,755 | 0 |
| v0.2.5 | 5 minutes | 62,727 | 0 |
| v0.2.5 | 1 hour | 469,281 | 0 |

No recurrence of the targeted warning was observed during these tests.

This supports the effectiveness of the defensive modification under the tested conditions.

It does not establish that the original firmware-side mechanism producing the relevant buffer representation has been corrected.

**Associated decision: RX-001.**

## 7. Failure C — Incomplete receive aggregates

### 7.1 Observed warnings

During prolonged monitor reception, the driver reported:

```text
invalid amsdu len 12502, left 10754
invalid amsdu len 3601, left 1853
invalid amsdu len 11530, left 9782
invalid amsdu len 7005, left 5257
```

The reported values exhibit a consistent relationship:

| Announced length | Remaining length | Difference |
|---:|---:|---:|
| 12502 | 10754 | 1748 |
| 3601 | 1853 | 1748 |
| 11530 | 9782 | 1748 |
| 7005 | 5257 | 1748 |

**Classification: Observed.**

### 7.2 Relevant buffer geometry

The driver defines:

```c
#define HTT_RX_BUF_SIZE 2048
```

The tested hardware uses the htt_rx_desc_v1 receive descriptor structure.

Compiled structure inspection established:

```text
sizeof(struct htt_rx_desc_v1) = 300 bytes
```

The initial payload capacity is therefore:

```text
2048 - 300 = 1748 bytes
```

Conceptual buffer layout:

```text
|<------------------ 2048 bytes ------------------>|

+----------------+----------------------------------+
| RX descriptor  | Initial payload capacity         |
| 300 bytes      | 1748 bytes                       |
+----------------+----------------------------------+
```

**Classification: Source-confirmed and build-confirmed.**

### 7.3 Reconstruction branch

The targeted 32-bit monitor reconstruction function reads the announced length and prepares the initial receive buffer.

The initial payload length is limited by the hardware-specific receive buffer capacity.

The function subtracts this initial payload length from the announced remaining length.

The examined implementation then checks whether the firmware-provided descriptor indicates the last fragment.

If the descriptor indicates termination while a non-zero announced length remains, the driver reports an invalid aggregate length.

The original branch nevertheless returns success.

**Classification: Source-confirmed.**

### 7.4 Interpretation of the 1748-byte difference

The observed difference corresponds exactly to the initial payload capacity.

This is consistent with the identified reconstruction branch processing one initial buffer while the descriptor indicates termination before the announced length has been satisfied.

The evidence supports an inconsistency between the announced length and the fragment termination information.

It does not establish whether the underlying cause is:

- Incorrect firmware-provided length information.
- Incorrect firmware-provided fragment termination information.
- A host-side interpretation mismatch.
- An unsupported firmware and driver protocol interaction.
- Another condition not yet identified.

**Classification: Supported hypothesis for the underlying mechanism.**

### 7.5 Additional evidence from v0.2.5 endurance testing

The one-hour v0.2.5 endurance test performed on 2026-12-28 provided additional evidence concerning incomplete receive aggregate reconstruction.

During this test, 469,281 packets were captured and twelve incomplete aggregates were reported.

Each incomplete aggregate warning was followed by a corresponding controlled rejection event.

Unlike earlier tests, the difference between the announced length and the remaining length was not always limited to 1748 bytes.

Three distinct values were observed:

| Announced length | Remaining length | Accounted length |
|---:|---:|---:|
| 13644 | 11896 | 1748 |
| 11835 | 10087 | 1748 |
| 9012 | 3168 | 5844 |
| 1951 | 203 | 1748 |
| 4662 | 866 | 3796 |
| 10372 | 6576 | 3796 |
| 11323 | 9575 | 1748 |
| 14393 | 12645 | 1748 |
| 15524 | 13776 | 1748 |
| 9791 | 5995 | 3796 |
| 12982 | 11234 | 1748 |
| 8935 | 7187 | 1748 |

**Classification: Observed.**

### 7.6 Multi-buffer reconstruction geometry

The observed accounted lengths correspond to the following relationship:

```text id="0w2t0h"
L = (HTT_RX_BUF_SIZE - RX_DESC_SIZE) + n * HTT_RX_BUF_SIZE

L = 1748 + n * 2048
```

Where:

- L is the difference between the announced length and the remaining length.
- RX_DESC_SIZE is 300 bytes for the tested hardware configuration.
- HTT_RX_BUF_SIZE is 2048 bytes.
- n represents the inferred number of full continuation buffers accounted for during reconstruction.

| Accounted length | Inferred continuation buffers | Occurrences |
|---:|---:|---:|
| 1748 | 0 | 8 |
| 3796 | 1 | 3 |
| 5844 | 2 | 1 |

Conceptual representation:

```text id="pp5d4n"
Case A: 1748 bytes

+------------+----------------------+
| Descriptor | Initial payload      |
| 300 bytes  | 1748 bytes           |
+------------+----------------------+

Case B: 3796 bytes

+------------+----------------------+----------------------+
| Descriptor | Initial payload      | Continuation buffer  |
| 300 bytes  | 1748 bytes           | 2048 bytes           |
+------------+----------------------+----------------------+

Case C: 5844 bytes

+------------+----------------------+----------------------+----------------------+
| Descriptor | Initial payload      | Continuation buffer  | Continuation buffer  |
| 300 bytes  | 1748 bytes           | 2048 bytes           | 2048 bytes           |
+------------+----------------------+----------------------+----------------------+
```

The numerical relationship is consistent with the buffer capacities and length-subtraction operations identified in the 32-bit monitor reconstruction function.

The additional values strengthen the interpretation that incomplete aggregates can occur after one or more continuation buffers have been processed.

**Classification: Source-supported interpretation of observed runtime data.**

### 7.7 Implications for fragment accounting

The additional observations are particularly relevant to RX-004.

The original reconstruction implementation accounted for the announced continuation length when attaching the first continuation buffer.

The modified implementation accounts for each attached fragment according to its actual length.

The v0.2.5 endurance results provide runtime evidence consistent with incomplete reconstruction involving multiple buffers.

This strengthens the justification for maintaining accurate parent socket buffer metadata throughout reconstruction, including when the aggregate cannot be completed.

However, the recorded warnings do not independently verify the values of skb len, data_len or truesize at each reconstruction stage.

Dedicated instrumentation remains necessary to verify those invariants directly.

### 7.8 Observed rejection behavior

All twelve incomplete aggregate warnings were followed by corresponding controlled rejection events.

During the same one-hour capture, the monitored kernel log contained:

| Event | Count |
|---|---:|
| Incomplete aggregate warnings | 12 |
| Controlled aggregate rejections | 12 |
| skb_trim warnings | 0 |
| Invalid HTT RX header warnings | 0 |
| Failed physical address list processing | 0 |
| Unexpected recovery events | 0 |
| Firmware crashes | 0 |
| Kernel BUG events | 0 |

The capture completed normally and the monitor interface was successfully disabled.

These observations support the effectiveness of the combined defensive handling under the tested conditions.

They do not establish that every malformed receive indication is handled correctly.

### 7.9 Updated interpretation

Earlier runtime observations primarily supported the existence of incomplete aggregates involving the initial RX buffer.

The v0.2.5 endurance test extends the available evidence to incomplete reconstruction consistent with additional continuation buffers.

The resulting failure model must therefore account for incomplete termination at multiple stages of aggregate reconstruction.

The underlying firmware-side cause remains unresolved.

Possible explanations continue to include incorrect length information, incorrect termination information, protocol interpretation differences or other unverified conditions.

No direct causal relationship between these incomplete aggregates and the original skb_trim warnings has been conclusively established.

## 8. Relationship between 1748 and 1744 bytes

### 8.1 Numerical observation

Register values recorded in the original skb_trim warning traces repeatedly exhibited a difference of 1744 bytes.

The initial RX payload capacity is 1748 bytes.

The FCS removal operation subtracts four bytes.

Therefore:

```text
HTT_RX_BUF_SIZE             = 2048
RX descriptor size          =  300
Initial payload capacity    = 1748
FCS_LEN                     =    4

1748 - 4                    = 1744
```

### 8.2 Significance

The numerical relationship is consistent with the buffer geometry and the identified FCS removal operation.

It provides a useful direction for investigating the relationship between receive buffer representation and RAW undecapsulation.

### 8.3 Limits of the evidence

The numerical correlation does not establish that:

- The same malformed aggregate produced both warning classes.
- The recorded register values directly represent the same logical fields in every warning.
- The firmware incorrectly removed or retained an FCS.
- Every 1748-byte inconsistency necessarily causes an skb_trim warning.

The relationship must remain classified as a supported hypothesis rather than a demonstrated causal chain.

Further instrumentation would be required to correlate individual HTT indications, reconstructed buffers and subsequent trim operations.

## 9. Failure D — Fragment length accounting

### 9.1 Relevant socket buffer fields

The Linux socket buffer representation distinguishes:

- len: total logical data length.
- data_len: non-linear data length.
- skb_headlen: linear data length.
- frag_list: attached socket buffer chain.

For the examined representation:

```text
len = linear length + attached non-linear length
```

These fields must describe data that actually exists.

### 9.2 Original reconstruction behavior

The examined 32-bit monitor reconstruction path initially attached a continuation fragment using the announced remaining aggregate length for parent length accounting.

Additional continuation buffers were subsequently attached.

If reconstruction completed exactly as expected, the announced remaining length could correspond to the final attached data.

However, during incomplete reconstruction, the parent metadata could describe more data than was actually attached.

**Classification: Source-confirmed potential inconsistency.**

### 9.3 Illustrative example

Consider the following hypothetical reconstruction:

```text
Announced total length:       5000 bytes
Initial payload:              1748 bytes
Announced continuation:       3252 bytes
Actually attached fragment:   2048 bytes
Missing data:                 1204 bytes
```

The inconsistent representation would describe:

```text
Parent len:                   5000 bytes
Parent data_len:              3252 bytes
Actual attached data:         2048 bytes
```

The consistent representation would describe:

```text
Parent len:                   3796 bytes
Parent data_len:              2048 bytes
Actual attached data:         2048 bytes
```

The aggregate remains incomplete in either case.

The second representation accurately describes the available data and can be marked invalid for controlled rejection.

These numbers are illustrative, not an experimentally recorded aggregate.

### 9.4 Consequences for linearization

The Linux skb_linearize operation relies on the socket buffer's non-linear data representation.

The relevant implementation uses __pskb_pull_tail to bring non-linear data into the linear area.

The examined __pskb_pull_tail implementation contains a consistency assertion associated with skb_copy_bits.

If buffer metadata requests data that does not exist in the attached representation, linearization may encounter a more serious failure than an ordinary allocation error.

No such kernel crash was observed during the reported tests.

This is a potential failure mechanism identified through source analysis.

### 9.5 Defensive correction

RX-004 changes the reconstruction strategy to:

1. Account for the actual length of the first attached fragment.
2. Increment parent length fields as subsequent fragments are attached.
3. Explicitly terminate fragment links.
4. Mark incomplete aggregates invalid.

This establishes the intended relationship between metadata and attached data independently of whether reconstruction ultimately succeeds.

**Associated decision: RX-004.**

## 10. Failure E — Incomplete aggregates continuing through RX processing

### 10.1 Original behavior

The examined reconstruction branch could detect an incomplete aggregate, issue a warning and return success.

The caller could subsequently queue the resulting buffer.

This created a path through which an inconsistent receive unit could reach normal processing.

**Classification: Source-confirmed.**

### 10.2 Defensive correction

RX-002 introduces an internal invalidity marker.

RX-003 checks that marker after aggregate extraction and before normal PPDU and MPDU processing.

```mermaid
flowchart TD
    A["Reconstructed receive buffer"]
    B{"Length or fragment inconsistency?"}
    C["Set rx_invalid"]
    D["Extract aggregate"]
    E{"Any invalid member?"}
    F["Release aggregate"]
    G["Continue normal RX processing"]

    A --> B
    B -->|Yes| C
    B -->|No| D
    C --> D
    D --> E
    E -->|Yes| F
    E -->|No| G
```

The control marker is initialized during allocation and remains internal to ath10k until aggregate validation.

### 10.3 Runtime evidence

During and after a prolonged v0.2.1 validation session:

| Event | Count |
|---|---:|
| Incomplete aggregate warnings | 24 |
| Corresponding controlled rejection events | 24 |
| skb_trim warnings | 0 |
| Recorded firmware crashes | 0 |
| Recorded recovery events | 0 |

Three incomplete aggregates occurred during the one-hour capture.

The remaining twenty-one occurred after capture termination while the monitor interface remained active.

The matching warning and rejection events demonstrate that the targeted validation path was exercised.

They do not establish that every malformed receive unit can be detected.

### 10.4 Remaining concern

The aggregate is rejected before normal PPDU processing.

The effect of this rejection on PPDU state has not been fully established.

**Associated decisions: RX-002 and RX-003.**

## 11. Failure F — Reconstruction error ownership

### 11.1 Original ownership sequence

The 32-bit receive path obtains the current MSDU from the RX ring before calling the monitor reconstruction function.

The current MSDU is queued only after successful reconstruction.

If reconstruction fails, the original error branch purges the output queue.

However, the current MSDU has not yet been inserted into that queue.

### 11.2 Potential consequence

Purging the output queue does not release a buffer that is not a member of the queue.

The current MSDU and any fragments already attached to it may therefore remain unreleased on the examined failure path.

**Classification: Source-confirmed potential resource leak.**

A reproducible runtime memory leak has not been demonstrated.

### 11.3 Defensive correction

RX-005 explicitly releases the current MSDU before purging the queued buffers.

```mermaid
flowchart TD
    A["Current MSDU removed from RX ring"]
    B["Attempt reconstruction"]
    C{"Successful?"}
    D["Queue current MSDU"]
    E["Release current MSDU and owned fragments"]
    F["Purge previously queued buffers"]
    G["Return reconstruction error"]

    A --> B
    B --> C
    C -->|Yes| D
    C -->|No| E
    E --> F
    F --> G
```

Normal socket buffer destruction releases the owned fragment list.

Dedicated error-path and allocation-failure testing remains necessary.

**Associated decision: RX-005.**

## 12. Failure G — Descriptor traversal boundaries

### 12.1 Structural concern

The in-order receive indication contains an array of firmware-provided descriptors.

The 32-bit monitor reconstruction function may advance its descriptor pointer while consuming continuation fragments.

The logical MSDU count alone may not represent the complete number of physical descriptors traversed.

### 12.2 Potential consequence

Without explicit checks against the accessible indication boundary, an inconsistent continuation sequence may lead to descriptor access beyond the available message data.

**Classification: Source-confirmed validation gap.**

No corresponding out-of-bounds access has been demonstrated during the reported runtime tests.

### 12.3 Defensive correction

RX-006 derives a descriptor boundary from the available indication length.

The targeted reconstruction function receives that boundary and checks it before advancing to subsequent descriptors.

The outer descriptor traversal also validates its current position.

### 12.4 Limitations

This change establishes an explicit accessible-data boundary.

It does not establish that every descriptor within that boundary is semantically valid.

The complete firmware descriptor protocol, including possible trailing data and count semantics, remains incompletely understood.

**Associated decision: RX-006.**

## 13. Failure H — HTT header accessibility

### 13.1 Structural concern

The generic HTT handler interprets message header information.

The in-order receive handler subsequently interprets the receive indication header and descriptor array.

These operations require sufficient accessible data.

### 13.2 Defensive correction

RX-007 introduces:

- A minimum linear-length check for the generic HTT header.
- A complete linear-header requirement for in-order receive indications.

The latter rejects non-linear indication messages rather than attempting to linearize them in the examined processing context.

### 13.3 Limitations

These checks affect shared processing paths beyond the targeted monitor configuration.

Their compatibility with other HTT message types and hardware configurations requires additional review.

**Associated decision: RX-007.**

## 14. Failure I — Excess continuation fragments

### 14.1 Structural concern

The announced remaining receive length may reach zero while the descriptor sequence still indicates additional fragments.

This represents an inconsistency between length accounting and fragment termination.

### 14.2 Defensive correction

RX-008 marks the aggregate invalid when additional continuation fragments are encountered after the announced remaining length has been exhausted.

Descriptor consumption remains bounded by RX-006.

The resulting invalid aggregate is rejected through RX-003.

### 14.3 Limitations

This strategy preserves the existing descriptor-consumption approach.

The appropriate behavior for every possible malformed continuation sequence has not been established.

Dedicated malformed-input testing remains necessary.

**Associated decision: RX-008.**

## 15. Failure J — Receive-ring consistency after structural errors

### 15.1 Structural concern

A malformed receive indication may reference buffers that the host cannot safely identify or consume.

Simply rejecting the indication may not be sufficient to establish receive-ring consistency.

### 15.2 Defensive correction

RX-009 extends the existing recovery strategy to selected malformed 32-bit indications.

The relevant recovery sequence is:

```c
htt->rx_confused = true;
ath10k_core_start_recovery(ar);
return -EIO;
```

The intention is to prevent continued normal RX processing when consistency cannot be established.

### 15.3 Limitations

Recovery is potentially disruptive.

The absence of recovery events during ordinary capture tests does not establish recovery-path correctness.

Controlled recovery testing is still required.

**Associated decision: RX-009.**

## 16. Combined failure model

The investigation supports the following conceptual model:

```mermaid
flowchart TD
    A["Firmware-provided RX data and metadata"]
    B["Potential length or termination inconsistency"]
    C["Incomplete aggregate"]
    D["Potential mismatch between skb metadata and attached data"]
    E["Non-linear RX representation"]
    F["Normal downstream processing"]
    G["Linear-only trim operation"]
    H["Observed skb_trim warning"]
    I["Potential linearization consistency failure"]
    J["RX-002 and RX-003: invalid aggregate rejection"]
    K["RX-004: actual fragment accounting"]
    L["RX-001: defensive linearization"]

    A -.-> B
    B --> C
    C -.-> D
    A --> E
    C -.-> F
    E --> F
    F --> G
    G --> H
    D -.-> I
    C --> J
    D --> K
    E --> L
```

Solid and dashed connections illustrate processing relationships and proposed failure mechanisms.

The diagram is not proof that all observed anomalies originated from one common firmware defect.

## 17. Memory accounting and truesize

The truesize field serves a different purpose from len and data_len.

It relates to socket buffer memory accounting rather than logical packet length alone.

The investigation considered adding attached fragment memory costs to the parent buffer.

However, subsequent linearization and fragment consumption also affect buffer lifetime and memory accounting.

An isolated increase in parent truesize without corresponding adjustments could introduce new accounting inconsistencies.

The current patch set therefore retains the existing truesize behavior.

No specific truesize defect has been demonstrated.

This remains an open investigation item.

**Associated decision: MEM-001.**

## 18. Evidence matrix

| Finding | Evidence | Status |
|---|---|---|
| Monitor reception absent with original firmware | Repeated capture tests | Observed |
| RAW-capable historical firmware restores reception | Firmware substitution tests | Observed |
| skb_trim warning associated with FCS removal | Source and disassembly inspection | Confirmed |
| Warning absent after defensive linearization | Subsequent capture tests | Observed |
| RX descriptor size is 300 bytes | Compiled structure inspection | Confirmed for tested build |
| Initial payload capacity is 1748 bytes | Source and structure inspection | Confirmed for tested configuration |
| Incomplete aggregate difference is 1748 bytes | Kernel warnings | Observed |
| Warning register difference is 1744 bytes | Kernel warning traces | Observed |
| Both numerical patterns share one causal mechanism | Numerical correlation | Unconfirmed |
| Original reconstruction may overstate attached data | Source inspection | Potential defect identified |
| Current MSDU may remain unreleased on failure | Ownership analysis | Potential defect identified |
| Descriptor traversal lacks selected explicit checks | Source inspection | Validation gap identified |
| Internal firmware root cause | Insufficient evidence | Unresolved |
| Incomplete aggregate differences of 3796 and 5844 bytes | v0.2.5 endurance test | Observed |
| All observed accounted lengths follow 1748 + n * 2048 | Runtime measurements and source analysis | Confirmed numerical relationship |
| Incomplete reconstruction involving continuation buffers | Runtime measurements and buffer geometry | Strongly supported interpretation |
| Twelve incomplete aggregates rejected during v0.2.5 endurance testing | Corresponding kernel log events | Observed |
| Correctness of all socket buffer invariants during incomplete reconstruction | Insufficient direct instrumentation | Unconfirmed |
| Internal firmware mechanism producing incomplete aggregates | Insufficient evidence | Unresolved |

## 19. Further investigation

The following work would improve confidence in the proposed mechanisms:

- Correlate individual HTT indications with reconstructed buffers.
- Record announced and actual fragment lengths.
- Record fragment termination information.
- Validate skb length invariants before linearization.
- Exercise incomplete and excess fragment sequences.
- Test truncated HTT indications.
- Test allocation failures.
- Verify current-buffer and fragment ownership on every error path.
- Review minimum valid RAW frame lengths.
- Review PPDU state following aggregate rejection.
- Validate receive-ring recovery.
- Review memory accounting under repeated reconstruction.
- Extend validation to other firmware versions and hardware.

Diagnostic instrumentation should avoid retaining packet payloads unless explicitly required for an authorized and controlled test.

## 20. Conclusion

The investigation established a reproducible method for restoring monitor reception on the tested QCA6174 configuration.

It identified a relevant driver-side mechanism associated with the observed skb_trim warnings and several additional robustness concerns through source inspection.

The experimental modifications address those mechanisms through defensive linearization, validity tracking, fragment accounting, ownership cleanup, descriptor validation and recovery handling.

The v0.2.5 endurance test provided additional runtime evidence consistent with incomplete multi-buffer reconstruction.

The observed accounted lengths of 1748, 3796 and 5844 bytes follow the established RX buffer geometry:

```text id="ckwm26"
Accounted length = 1748 + n * 2048
```

All twelve reported incomplete aggregates were followed by controlled rejection events.

The one-hour capture completed without recurrence of the targeted skb_trim warning, recorded firmware crashes or unexpected recovery events.

These results strengthen the experimental justification for accurate fragment accounting and controlled aggregate rejection.

Version v0.2.5 remains the endurance-test reference; the v0.2.8 source distribution contains the short-regression-tested v0.2.7 sources. The underlying firmware-side cause remains unconfirmed. See [reproducibility](REPRODUCIBILITY.md).

The available evidence supports continued development and independent technical review.

It does not establish complete correctness of the patch set, production readiness or a definitive internal Qualcomm firmware root cause.

Direct instrumentation of socket buffer invariants, dedicated malformed-input testing and broader compatibility validation remain necessary.

## 21. Related documentation

- [Project overview](../README.md)
- [Firmware compatibility](FIRMWARE_COMPATIBILITY.md)
- [Investigation history](INVESTIGATION.md)
- [Design decisions](DESIGN_DECISIONS.md)
- [RX architecture](RX_ARCHITECTURE.md)
- [Validation](VALIDATION.md)
- [Known limitations](KNOWN_LIMITATIONS.md)

## 22. Upstream references

- [Linux kernel source](https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/)
- [Linux socket buffer documentation](https://docs.kernel.org/networking/skbuff.html)
- [Linux ath10k documentation](https://wireless.docs.kernel.org/en/latest/en/users/drivers/ath10k.html)

---

Part of the ATH10K Monitor RX Fix experimental patch set.
