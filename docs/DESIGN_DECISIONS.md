# Design Decisions

## 1. Purpose

This document records the technical decisions behind the ATH10K Monitor RX Fix patch set.

Each decision has a permanent identifier.

Identifiers should remain stable across future revisions, even if the implementation changes.

The objective is to preserve the engineering rationale behind the modifications and enable independent maintenance, review and further development.

## 2. Design principles

The patch set follows these principles:

- Preserve upstream behavior wherever possible.
- Introduce narrowly scoped defensive changes.
- Maintain consistency between socket buffer metadata and attached data.
- Respect socket buffer ownership and lifetime.
- Validate firmware-provided data before accessing it.
- Reject inconsistent input rather than propagate it.
- Preserve recoverability.
- Distinguish demonstrated defects from suspected failure mechanisms.
- Avoid claiming compatibility beyond the tested configuration.
- Preserve original copyright notices and licensing terms.

## 3. Decision registry

| Identifier | Introduced | Description |
|---|---|---|
| FW-001 | Initial investigation | Historical firmware selection |
| RX-001 | v0.1 | Defensive RX buffer linearization |
| RX-002 | v0.2.1 | Internal invalidity marker |
| RX-003 | v0.2.1 | Controlled rejection of invalid aggregates |
| RX-004 | v0.2.2a | Actual fragment length accounting |
| RX-005 | v0.2.2a | Reconstruction failure cleanup |
| RX-006 | v0.2.2b | Descriptor boundary validation |
| RX-007 | v0.2.2b | HTT header validation |
| RX-008 | v0.2.2b | Excess fragment detection |
| RX-009 | v0.2.2c | Recovery on malformed indications |
| MEM-001 | v0.2.5 | Preserve existing truesize accounting |
| TEST-001 | v0.2.5 | Reproducible passive validation |

## FW-001 — Historical firmware selection

**Introduced:** Initial investigation.

### Problem

The original firmware advertised insufficient capabilities for the tested RAW monitor-mode configuration.

### Decision

Use the historical RM.4.4.1.c2-00057-QCARMSWP-1 firmware with RAW frame mode and hardware cryptography.

### Rationale

This configuration restored functional monitor-mode reception.

### Alternatives considered

- Retaining the original API 6 firmware.
- Using an older API 4 firmware.
- Using native frame mode.
- Using software cryptography.

None provided a better validated solution.

### Limitations

The historical firmware has not been audited.

Its internal behavior and regulatory-domain limitations remain incompletely understood.

The firmware binary itself has not been modified.

See [FIRMWARE_COMPATIBILITY.md](FIRMWARE_COMPATIBILITY.md).

## RX-001 — Defensive RX buffer linearization

**Introduced:** v0.1.

**Source file:** htt_rx.c.

**Function:** ath10k_htt_rx_h_mpdu.

### Problem

Kernel warnings were observed when skb_trim was reached through RAW undecapsulation.

The warnings were consistent with non-linear socket buffers entering a processing path requiring linear data.

The identified call site was:

```c
skb_trim(msdu, msdu->len - FCS_LEN);
```

### Decision

Linearize non-linear MSDUs before undecapsulation.

If linearization fails, unlink and release the affected MSDU.

### Expected invariant

A successfully processed MSDU entering undecapsulation through this path is linear.

### Rationale

Linearization avoids relying on downstream trim operations to handle non-linear buffer representations.

### Evidence

No recurrence of the targeted skb_trim warning was observed during subsequent five-minute and one-hour tests.

### Limitations

Linearization may require memory allocation and copying.

It assumes that the existing socket buffer metadata accurately describes the attached data.

RX-004 addresses an additional inconsistency identified during fragment reconstruction.

This modification is a defensive driver-side workaround, not a correction of the internal firmware implementation.

## RX-002 — Internal invalidity marker

**Introduced:** v0.2.1.

**Source files:** core.h, htt_rx.c.

**Locations:**

- struct ath10k_skb_rxcb.
- RX buffer allocation.
- 32-bit monitor aggregate reconstruction.

### Problem

Incomplete aggregates could be detected during reconstruction without a persistent indication that later processing should reject them.

### Decision

Add an internal rx_invalid flag to the ath10k RX socket buffer control structure.

Initialize the flag when allocating RX buffers.

Set the flag when selected reconstruction inconsistencies are detected.

### Expected invariant

The validity marker remains associated with the buffer until aggregate validation.

### Rationale

A persistent marker allows reconstruction and rejection to occur at separate processing stages.

### Memory layout

The control structure remained 32 bytes in the tested compilation.

The additional flag occupied previously unused padding.

This was verified through compiled structure inspection.

### Limitations

The control area is subsequently reused by mac80211.

The marker must not be accessed after ownership or control-area semantics change.

Structure layout must be verified when porting the patch to another kernel version or architecture.

## RX-003 — Controlled rejection of invalid aggregates

**Introduced:** v0.2.1.

**Source file:** htt_rx.c.

**Function:** ath10k_htt_rx_in_ord_ind.

### Problem

An aggregate marked as incomplete should not continue through normal RX processing.

### Decision

Inspect extracted aggregates for invalidity markers.

Purge the aggregate if an invalid member is detected.

The rejection path is restricted to the targeted 32-bit monitor RX configuration.

### Expected invariant

Aggregates marked invalid by the targeted 32-bit monitor reconstruction path do not reach normal undecapsulation.

### Evidence

Twenty-four incomplete aggregate warnings were associated with twenty-four controlled rejection events during and after a prolonged validation session.

Three events occurred during the one-hour capture period.

The remaining twenty-one occurred after the capture ended while the monitor interface remained active.

### Limitations

Rejection occurs before normal PPDU processing.

The potential effect on PPDU state requires further investigation.

Controlled rejection does not establish that every malformed aggregate can be identified.

## RX-004 — Actual fragment length accounting

**Introduced:** v0.2.2a.

**Source file:** htt_rx.c.

**Function:** ath10k_htt_rx_handle_amsdu_mon_32.

### Problem

The original reconstruction path could account for the announced remaining aggregate length before all corresponding fragments had been attached.

The actual fragment chain could therefore differ from the length represented by the parent socket buffer.

### Decision

Account for the first attached fragment using its actual length.

Increment the parent len and data_len fields as subsequent fragments are attached.

Terminate fragment links explicitly.

Mark incomplete aggregates as invalid.

### Expected invariants

For the reconstructed fragment-list representation:

- Parent data_len reflects attached non-linear data.
- Parent len reflects linear data plus attached non-linear data.
- Fragment links terminate correctly.
- Announced but unavailable data is not represented as attached data.

### Rationale

Linux socket buffer operations depend on consistency between length metadata and the underlying data representation.

Defensive linearization alone cannot guarantee safety when the metadata itself is inconsistent.

The implementation of __pskb_pull_tail relies on skb_copy_bits to retrieve the requested data.

An inconsistency between declared lengths and available data may therefore have consequences beyond incorrect packet reconstruction.

### Limitations

The implementation has not undergone exhaustive malformed-fragment testing.

Memory accounting through truesize remains a separate concern.

See MEM-001.

## RX-005 — Reconstruction failure cleanup

**Introduced:** v0.2.2a.

**Source file:** htt_rx.c.

**Function:** ath10k_htt_rx_pop_paddr32_list.

### Problem

The current MSDU may not yet belong to the output queue when reconstruction fails.

Purging the output queue alone does not release that current buffer.

### Decision

Release the current MSDU before purging the queued buffers and returning the reconstruction error.

### Expected invariant

A reconstruction failure does not leave the current MSDU unowned on the targeted error path.

### Rationale

The current MSDU owns any fragment list already attached to it.

Releasing the parent buffer also releases its owned fragment list through normal socket buffer destruction.

### Limitations

The complete set of allocation and ownership failure paths requires dedicated testing.

This change addresses a potential resource leak identified through source inspection.

A reproducible runtime memory leak has not been demonstrated.

## RX-006 — Descriptor boundary validation

**Introduced:** v0.2.2b.

**Source file:** htt_rx.c.

**Functions:**

- ath10k_htt_rx_handle_amsdu_mon_32.
- ath10k_htt_rx_pop_paddr32_list.
- ath10k_htt_rx_in_ord_ind.

### Problem

Continuation-fragment processing advances the HTT descriptor pointer.

The available indication data must constrain that traversal.

The logical MSDU count alone may not describe the number of physical descriptors consumed during fragment reconstruction.

### Decision

Derive the number of accessible 32-bit descriptors from the available indication length.

Pass the descriptor boundary into the monitor reconstruction function.

Check the boundary before accessing subsequent descriptors.

### Expected invariant

The targeted 32-bit reconstruction path does not intentionally dereference a descriptor beyond the calculated indication boundary.

### Limitations

The complete firmware descriptor protocol has not been independently established.

The relationship between logical MSDU counts, physical descriptors and possible trailing data requires further investigation.

The 64-bit path requires a separate review.

## RX-007 — HTT header validation

**Introduced:** v0.2.2b.

**Source file:** htt_rx.c.

**Locations:**

- Generic HTT message handling.
- ath10k_htt_rx_in_ord_ind.

### Problem

Header fields must not be accessed before sufficient linear data is available.

### Decision

Validate the generic HTT header before reading its fields.

Require a complete linear RX indication header before processing the in-order RX message.

### Rationale

Header validation establishes minimum structural prerequisites for subsequent descriptor interpretation.

### Trade-off

Non-linear RX indication messages are rejected rather than linearized within the targeted processing context.

This avoids introducing an additional allocation operation into that path.

### Limitations

The generic header check affects more than the monitor RX path.

Compatibility with other HTT message types requires further review.

The RX indication header validation also requires review across supported hardware configurations.

## RX-008 — Excess fragment detection

**Introduced:** v0.2.2b.

**Source file:** htt_rx.c.

**Function:** ath10k_htt_rx_handle_amsdu_mon_32.

### Problem

The announced remaining aggregate length may reach zero before the firmware indicates the final fragment.

### Decision

Mark the aggregate invalid when additional fragments are encountered after the announced length has been exhausted.

Continue bounded descriptor consumption and reject the aggregate through the existing validation mechanism.

### Rationale

This preserves the existing descriptor-consumption strategy while preventing the inconsistent aggregate from reaching normal processing.

### Dependencies

- RX-002 provides the invalidity marker.
- RX-003 provides controlled rejection.
- RX-004 maintains actual fragment length accounting.
- RX-006 constrains descriptor traversal.

### Limitations

The correct recovery behavior for every possible malformed descriptor sequence has not been established.

Dedicated malformed-input testing remains necessary.

## RX-009 — Recovery on malformed indications

**Introduced:** v0.2.2c.

**Source file:** htt_rx.c.

**Function:** ath10k_htt_rx_in_ord_ind.

### Problem

Certain structurally invalid RX indications may leave the receive ring inconsistent if normal processing continues.

### Decision

For selected malformed 32-bit indications:

- Mark the RX state as confused.
- Request driver recovery.
- Return an RX processing error.

### Rationale

Recovery is preferred over continued processing when receive-ring consistency cannot be established.

The modification follows the existing ath10k recovery strategy used for selected RX processing failures.

### Limitations

Recovery is disruptive.

Its frequency, reliability and impact require dedicated validation.

The absence of recovery events during ordinary capture tests does not demonstrate that the recovery path works correctly when exercised.

## MEM-001 — Preserve existing truesize accounting

**Introduced:** v0.2.5 design review.

### Problem

Fragment-list reconstruction raises questions concerning socket buffer memory accounting.

The len and data_len fields describe data representation.

The truesize field serves a different purpose related to memory accounting.

### Alternatives considered

- Add each attached fragment's truesize to the parent.
- Introduce symmetric accounting during fragment consumption.
- Preserve the existing truesize behavior pending further evidence.

### Decision

Do not modify truesize in the current patch set.

### Rationale

The existing linearization and buffer-expansion paths already perform specific memory-accounting operations.

Adding fragment truesize without corresponding adjustments during consumption could introduce over-accounting.

No specific truesize defect has been demonstrated.

### Status

Open for further investigation.

This decision is not a claim that the current memory accounting is universally correct.

Future modifications should be supported by explicit ownership analysis and memory-accounting validation.

## TEST-001 — Reproducible passive validation

**Introduced:** v0.2.5.

### Problem

Manual testing produced inconsistent measurement periods and occasionally left the monitor interface active after capture.

### Decision

Use an automated validation harness to record:

- Kernel version.
- Wireless interface configuration.
- Regulatory information.
- Capture start and end times.
- Packet capture counters.
- Interface RX and TX counters.
- CPU and memory measurements.
- Kernel warnings and recovery events.
- Interface shutdown status.

Packet payloads are not retained.

### Rationale

Automated measurements improve repeatability and simplify comparison between experimental builds.

Automatic interface shutdown reduces unintended activity outside the defined test period.

### Limitations

The harness does not independently establish the identity of the loaded experimental binary.

Reported CPU usage concerns the complete test system.

Zero reported kernel capture drops does not establish complete radio reception.

Cleanup cannot be guaranteed following a kernel crash or an uncatchable process termination.

Radio traffic conditions are uncontrolled.

Packet counts must not be interpreted as comparative throughput benchmarks.

## 4. Relationships between modifications

The modifications address complementary stages of RX processing.

```mermaid
flowchart TD
    FW001["FW-001: RAW-capable firmware"]
    RX007["RX-007: Header validation"]
    RX009["RX-009: Recovery on selected malformed indications"]
    RX006["RX-006: Descriptor boundaries"]
    RX004["RX-004: Fragment accounting"]
    RX005["RX-005: Failure cleanup"]
    RX008["RX-008: Excess fragment detection"]
    RX002["RX-002: Invalidity marker"]
    RX003["RX-003: Aggregate rejection"]
    RX001["RX-001: Defensive linearization"]
    RX["Normal RX processing"]

    FW001 --> RX007
    RX007 --> RX006
    RX007 -.-> RX009
    RX006 --> RX004
    RX006 -.-> RX005
    RX004 --> RX008
    RX004 --> RX002
    RX008 --> RX002
    RX002 --> RX003
    RX003 -->|Valid aggregate| RX001
    RX001 --> RX
```

This diagram illustrates conceptual relationships between decisions.

It is not an exact representation of every function call or error path in the driver.

## 5. Source-code documentation convention

Modified source sections should use the following technical signature:

`ATH10K MONITOR RX FIX`

Each modification should reference its corresponding decision identifier.

Example:

```c
/*
 * ATH10K MONITOR RX FIX - RX-001
 *
 * Observed issue:
 * skb_trim() warnings during RAW RX undecapsulation
 * when processing non-linear receive buffers.
 *
 * Rationale:
 * Ensure buffer linearity before undecapsulation.
 *
 * This is a defensive driver-side workaround.
 * The underlying firmware behavior remains unverified.
 */
```

Comments should explain why a modification exists rather than merely restating what the code does.

Original upstream copyright notices and licensing information must be preserved.

## 6. Future changes

Future modifications should reference the relevant decision identifier.

A decision should be revised when new evidence contradicts its assumptions.

A defensive workaround should not be removed solely because the original warning has not recently reappeared.

Functional changes must be separated from documentation-only changes.

Changes affecting socket buffer ownership, memory accounting, descriptor traversal or recovery behavior require particular attention.

## 7. Validation status

Successful compilation and observed runtime stability are necessary but insufficient conditions for production readiness.

Additional work is required in:

- Long-duration testing.
- Malformed-input testing.
- Allocation-failure testing.
- Recovery-path validation.
- PPDU state validation.
- Memory-accounting review.
- Compatibility testing.
- Upstream technical review.

## 8. Related documentation

- [Project overview](../README.md)
- [Firmware compatibility](FIRMWARE_COMPATIBILITY.md)
- [Investigation history](INVESTIGATION.md)

---

Part of the ATH10K Monitor RX Fix experimental patch set.
