# Technical Investigation

## ath10k Monitor RX Fix

**Hardware:** Qualcomm Atheros QCA6174 hw3.2  
**Driver:** Linux ath10k  
**Endurance reference version:** v0.2.5  
**Source distribution:** v0.2.8 (v0.2.7 driver sources)  
**Last updated:** 2026-12-28  
**Status:** Experimental investigation and defensive driver modifications

---

## 1. Purpose

This document describes the technical investigation that led to the development of the experimental ath10k monitor-mode RX patch set.

The investigation initially focused on the absence of received IEEE 802.11 frames when operating a Qualcomm Atheros QCA6174 wireless adapter in monitor mode.

After restoring monitor reception through the selection of a compatible historical firmware version, additional receive-path anomalies were observed.

These anomalies motivated a progressive investigation of:

- Firmware compatibility.
- RAW monitor-mode operation.
- Linux socket buffer handling.
- Non-linear receive buffers.
- Incomplete receive aggregate reconstruction.
- Fragment length accounting.
- Socket buffer ownership.
- HTT receive descriptor validation.
- Receive-path recovery behavior.

The objective is to document the reasoning, observations and development decisions that produced the current experimental patch set.

This document does not claim to establish a definitive internal firmware root cause.

---

## 2. Investigation methodology

The investigation followed an incremental approach:

1. Establish a reproducible hardware and software configuration.
2. Reproduce the original monitor reception failure.
3. Isolate firmware compatibility from driver behavior.
4. Restore passive monitor reception.
5. Collect runtime evidence of subsequent receive-path anomalies.
6. Identify relevant driver source locations.
7. Develop narrowly scoped defensive modifications.
8. Compile and test each experimental version.
9. Preserve previous versions and rollback capabilities.
10. Consolidate experimental findings and remaining uncertainties.

Changes were introduced progressively to limit the number of simultaneous variables.

Runtime observations were distinguished from source-supported interpretations and unverified hypotheses.

### 2.1 Evidence classification

The following classifications are used throughout the investigation:

| Classification | Meaning |
|---|---|
| Observed | Directly recorded during testing |
| Confirmed | Established through source inspection, binary inspection or reproducible measurement |
| Source-supported interpretation | Consistent with available source code and runtime evidence |
| Hypothesis | Plausible explanation requiring additional evidence |
| Unresolved | Insufficient evidence to establish a conclusion |

---

## 3. Initial hardware configuration

The investigation was conducted using the following wireless hardware:

| Component | Identification |
|---|---|
| Manufacturer | Qualcomm Atheros |
| Wireless chipset | QCA6174 |
| Hardware revision | hw3.2 |
| PCI vendor ID | 168c |
| PCI device ID | 003e |
| PCI subsystem | 168c:3361 |
| PCI revision | 32 |
| Linux driver | ath10k_pci |
| Driver core | ath10k_core |
| Firmware directory | ath10k/QCA6174/hw3.0 |
| Target addressing | 32-bit |
| RX descriptor implementation | qca988x_rx_desc_ops |

The final experimental environment used a Debian 13 virtual machine with direct PCI passthrough of the wireless adapter.

The adapter was operated as a dedicated passive monitor interface.

No packet injection, active wireless probing during capture, deauthentication or other intentional frame transmission was performed as part of the validation protocol.

---

## 4. Initial problem: monitor mode without reception

### 4.1 Symptoms

The wireless adapter was correctly detected by Linux.

The ath10k driver loaded successfully, and the wireless interface could be configured in managed mode.

Managed-mode wireless scanning was functional.

The adapter also advertised monitor-mode support through the Linux wireless interface.

However, configuring the interface in monitor mode resulted in no captured IEEE 802.11 frames.

The absence of received frames persisted despite the presence of nearby wireless activity.

### 4.2 Initial configuration checks

The following potential causes were investigated:

- Incorrect wireless interface type.
- Incorrect operating frequency.
- Incorrect channel width.
- Interface administrative state.
- Monitor interface creation method.
- Monitor flags.
- Driver initialization.
- Firmware availability.
- Regulatory configuration.
- Kernel version.
- Virtualization and PCI passthrough.

Tests included direct conversion of the wireless interface to monitor mode and the creation of separate monitor interfaces.

Multiple frequencies in the 2.4 GHz and 5 GHz bands were tested.

Monitor flags included reception of other-BSS and control frames.

These configuration changes did not restore reception with the initially installed firmware.

### 4.3 Initial conclusion

The ability to perform managed-mode scanning established that the wireless adapter was not entirely non-functional.

The repeated absence of monitor-mode frames suggested a problem specific to monitor reception, firmware capabilities or the interaction between the firmware and driver.

**Classification: Observed.**

---

## 5. Kernel compatibility investigation

Multiple Linux kernel versions were evaluated to determine whether the problem was associated with a specific kernel release.

| Environment | Kernel | Monitor reception with initial firmware |
|---|---|---|
| Virtualization host | 7.0.14-36-pve | No frames observed |
| Virtualization host | 7.0.14-16-pve | No frames observed |
| Virtualization host | 6.8.12-43-pve | No frames observed |
| Debian 13 guest | 6.12.122+deb13-amd64 | No frames observed |

The monitor reception failure was reproduced both on the virtualization host and inside the Debian guest using PCI passthrough.

Changing the kernel version alone did not resolve the problem.

This reduced the likelihood that the original failure was exclusively associated with a single kernel release or the virtualized environment.

It did not eliminate the possibility of a shared driver implementation issue.

The Debian 13 guest was retained as the controlled development environment.

---

## 6. Firmware compatibility investigation

### 6.1 Initially installed firmware

The initially installed firmware was identified as:

```text
WLAN.RM.4.4.1-00309-
```

Reported characteristics:

| Property | Value |
|---|---|
| Firmware API | 6 |
| Firmware CRC32 | 0793bcf2 |
| HTT version | 3.87 |
| Reported features | wowlan, ignore-otp, mfp |
| RAW mode support advertised | No |

The firmware was obtained through the Debian firmware package.

The installed firmware and board data were compared with corresponding files from the upstream linux-firmware repository.

Their SHA-256 checksums matched the retrieved upstream files.

This excluded accidental modification of those particular firmware files as an explanation for the observed behavior.

### 6.2 RAW mode initialization failure

The driver was tested with RAW frame mode enabled.

Initialization failed because the installed firmware did not advertise the required RAW mode capability.

A representative driver error was:

```text
rawmode = 1 requires support from firmware
```

Software cryptography was also investigated.

Initialization with software cryptography and the incompatible firmware produced an error indicating that RAW mode support was required.

```text
cryptmode > 0 requires raw mode support from firmware
```

These messages established a direct dependency between the requested driver configuration and firmware-advertised capabilities.

### 6.3 Historical firmware evaluation

Historical firmware versions were investigated to identify a compatible implementation.

An API 4 firmware version was successfully loaded:

```text
WLAN.RM.2.0-00180-QCARMSWPZ-1
```

This firmware did not advertise RAW mode support and did not restore monitor reception.

Additional historical firmware references were examined.

Not every candidate could be retrieved or independently identified.

Unavailable or untested firmware versions were not classified as incompatible.

### 6.4 Compatible historical firmware

Monitor reception was restored using:

```text
RM.4.4.1.c2-00057-QCARMSWP-1
```

Reported characteristics:

| Property | Value |
|---|---|
| Firmware API | 6 |
| Firmware CRC32 | e061250a |
| HTT version | 3.56 |
| WMI operation version | 4 |
| HTT operation version | 3 |
| Reported features | wowlan, ignore-otp, no-4addr-pad, raw-mode |
| RAW mode support advertised | Yes |

The firmware was retrieved from the historical upstream linux-firmware repository snapshot associated with the 20190416 tag.

SHA-256:

```text
cff583be465bb47d7e0b965ab17462a9746bbdeba58d13c8af9c8248b028e87e
```

The firmware binary was not modified.

The experimental work consists of selecting a compatible existing firmware and modifying the Linux driver.

No firmware reverse engineering or binary patching was performed.

### 6.5 Firmware compatibility summary

| Firmware | API | RAW capability | Monitor reception |
|---|---:|---|---|
| WLAN.RM.4.4.1-00309- | 6 | Not advertised | Not observed |
| WLAN.RM.2.0-00180-QCARMSWPZ-1 | 4 | Not advertised | Not observed |
| RM.4.4.1.c2-00057-QCARMSWP-1 | 6 | Advertised | Observed with RAW configuration |

These results apply to the tested hardware and software configurations.

They do not establish that the same firmware selection is required for every QCA6174 adapter.

Further firmware identification and retrieval information is available in [FIRMWARE_COMPATIBILITY.md](FIRMWARE_COMPATIBILITY.md).

**Associated design decision: FW-001.**

---

## 7. Restoration of RAW monitor reception

### 7.1 Driver configuration

The compatible historical firmware was loaded with the following driver parameters:

```text
frame_mode=0
cryptmode=0
```

This configuration enabled RAW frame handling while retaining hardware cryptography.

The driver initialization log confirmed:

```text
raw 1 hwcrypto 1
```

Monitor reception was subsequently observed.

### 7.2 Native frame mode comparison

The historical firmware was also evaluated using native frame mode.

Monitor reception was not observed under the tested native frame-mode configuration.

RAW frame mode was therefore retained for subsequent development.

### 7.3 Observed frame types

Passive capture produced IEEE 802.11 frames with radiotap headers.

Observed frame categories included:

- Beacon frames.
- Probe-related frames.
- ACK frames.
- RTS frames.
- CTS frames.
- Block ACK frames.
- Protected data frames.

Reception was demonstrated in both the 2.4 GHz and 5 GHz bands.

These observations established functional passive monitor reception.

They did not establish complete capture of all frames present in the radio environment.

### 7.4 Remaining limitations

Restored monitor reception did not imply:

- Complete support for every IEEE 802.11 physical-layer format.
- Complete visibility of all wireless traffic.
- Successful decryption of protected frames.
- Universal channel-width compatibility.
- Accurate capture of every transmitted frame.
- Correct operation of every receive-path error condition.

The investigation subsequently focused on driver stability.

---

## 8. Discovery of receive-path warnings

### 8.1 Initial runtime anomaly

After monitor reception was restored, sustained passive capture produced Linux kernel warnings associated with:

```text
skb_trim
```

The warnings occurred while processing received wireless frames.

The relevant call trace included:

```text
skb_trim
ath10k_htt_rx_h_mpdu
ath10k_htt_txrx_compl_task
ath10k_pci_napi_poll
```

The warnings did not immediately terminate the capture process.

No kernel crash was observed during these initial tests.

Nevertheless, the warnings indicated that a receive-path assumption was being violated.

### 8.2 Hardware cryptography test

A five-minute capture was performed using the historical firmware and the original driver with:

```text
frame_mode=0
cryptmode=0
```

| Metric | Result |
|---|---:|
| Capture duration | 300 s |
| Captured packets | 11,479 |
| Packets received by filter | 11,510 |
| Kernel capture drops | 0 |
| skb_trim warnings | 2 |

### 8.3 Software cryptography test

A second five-minute capture was performed with:

```text
frame_mode=0
cryptmode=1
```

| Metric | Result |
|---|---:|
| Capture duration | 300 s |
| Captured packets | 25,127 |
| Packets received by filter | 25,242 |
| Kernel capture drops | 0 |
| skb_trim warnings | 5 |

The warning persisted when software cryptography was enabled.

This established that switching from hardware to software cryptography did not eliminate the observed problem.

The different packet counts cannot be interpreted as a performance comparison because the radio traffic was uncontrolled.

Hardware cryptography was retained for subsequent experiments.

### 8.4 Development decision

The investigation moved from firmware selection to driver source analysis.

The objective was to identify the operation responsible for the warning and determine whether defensive receive-buffer handling could prevent its recurrence.

---

## 9. Establishment of the development baseline

### 9.1 Kernel and source alignment

The development environment used:

```text
6.12.122+deb13-amd64
```

The matching Debian kernel source and headers were installed.

The corresponding kernel source package version was:

```text
6.12.122-1
```

The ath10k source directory was:

```text
drivers/net/wireless/ath/ath10k/
```

The principal files investigated were:

| File | Relevance |
|---|---|
| core.h | Driver structures and RX socket buffer metadata |
| core.c | Hardware parameters and recovery mechanisms |
| htt.h | HTT protocol structures and RX buffer constants |
| htt.c | Hardware-specific RX descriptor operations |
| htt_rx.c | RX reconstruction, validation and delivery |
| pci.c | PCI transport and NAPI processing |

Relevant Linux networking implementation files were also examined, particularly:

```text
include/linux/skbuff.h
net/core/skbuff.c
```

### 9.2 Original module preservation

The original distribution-provided ath10k module was preserved for inspection and rollback.

Its module metadata and kernel compatibility information were recorded.

The original module was inspected using binary disassembly.

### 9.3 Baseline compilation

Before introducing experimental modifications, the unmodified ath10k source was compiled against the running kernel headers.

Compilation successfully produced:

```text
ath10k_core.ko
ath10k_pci.ko
ath10k_usb.ko
```

This established that the development environment could build the relevant driver modules before source modifications were introduced.

The baseline source, compiled modules and Module.symvers file were preserved.

Successful compilation did not independently establish binary identity with the original distribution-provided modules.

---

## 10. Identification of the skb_trim call site

### 10.1 Binary inspection

Disassembly of the original ath10k core module identified the relevant warning call site within:

```text
ath10k_htt_rx_h_mpdu
```

The observed function offset was:

```text
ath10k_htt_rx_h_mpdu+0x4f7
```

The corresponding source operation was identified in the RAW undecapsulation path:

```c
skb_trim(msdu, msdu->len - FCS_LEN);
```

This operation removes the frame check sequence from the receive buffer.

### 10.2 Socket buffer representation

Linux socket buffers can contain both linear and non-linear data.

Relevant fields and structures include:

```text
skb->len
skb->data_len
skb->truesize
skb_shinfo(skb)->frag_list
```

A non-linear socket buffer may contain data distributed across additional fragments rather than entirely within its linear head.

The skb_trim operation is not the appropriate general-purpose trimming operation for a non-linear buffer when trimming is required.

The Linux implementation contains a warning path associated with such usage.

### 10.3 Interpretation

The observed call trace and binary inspection established that the targeted warning originated from the RAW receive undecapsulation path.

The evidence was consistent with a non-linear receive buffer reaching an operation that expected a linear representation.

The exact origin of every affected buffer was not directly instrumented during the initial tests.

**Classification: Confirmed call site; source-supported interpretation of buffer state.**

---

## 11. Experimental version v0.1

### 11.1 Objective

Prevent non-linear receive buffers from reaching the existing undecapsulation operations without first attempting linearization.

The initial modification was deliberately limited in scope.

### 11.2 Implementation

A defensive check was introduced before receive undecapsulation within:

```text
ath10k_htt_rx_h_mpdu()
```

The relevant operation was:

```c
if (skb_is_nonlinear(msdu) && skb_linearize(msdu)) {
    temp = msdu->prev;
    __skb_unlink(msdu, amsdu);
    dev_kfree_skb_any(msdu);
    msdu = temp;
    continue;
}
```

The modification attempts to linearize non-linear receive buffers.

If linearization fails, the affected buffer is removed from the queue and released.

The implementation follows the surrounding queue traversal pattern.

### 11.3 Rationale

Linearization was selected instead of replacing only the FCS trimming operation because subsequent undecapsulation operations also manipulate the receive buffer.

This approach preserves the existing undecapsulation implementation while establishing a linear representation before it is entered.

The modification does not establish that all input metadata is valid.

### 11.4 Compilation and loading

The modified driver compiled successfully.

The experimental core module was temporarily loaded without permanently replacing the installed distribution module.

The existing firmware and RAW configuration were retained.

Rollback capabilities were preserved.

### 11.5 Five-minute validation

| Metric | Result |
|---|---:|
| Capture duration | 300 s |
| Captured packets | 29,488 |
| Packets received by filter | 29,549 |
| Kernel capture drops | 0 |
| skb_trim warnings | 0 |

### 11.6 One-hour validation

| Metric | Result |
|---|---:|
| Capture duration | 3600 s |
| Captured packets | 255,639 |
| Packets received by filter | 255,642 |
| Kernel capture drops | 0 |
| skb_trim warnings | 0 |
| Incomplete aggregate warnings during capture | 3 |

The original warning did not recur during either test.

However, additional incomplete aggregate warnings were observed during the one-hour capture.

The interface remained active for an additional period after capture termination, during which another incomplete aggregate warning was recorded.

That additional event is not included in the one-hour capture result.

### 11.7 Assessment

The results supported continued use of defensive linearization.

They did not demonstrate that linearization alone was sufficient to address every malformed or incomplete receive buffer.

The newly observed aggregate warnings motivated further investigation.

**Associated design decision: RX-001.**

---

## 12. Discovery of incomplete receive aggregates

### 12.1 Runtime observations

During v0.1 testing, the driver reported messages of the following form:

```text
invalid amsdu len 12502, left 10754
invalid amsdu len 3601, left 1853
invalid amsdu len 11530, left 9782
```

In each case, the difference between the announced length and the remaining length was:

```text
1748 bytes
```

### 12.2 Source location

The warnings originated from the monitor-mode receive reconstruction implementation.

The relevant functions included:

```text
ath10k_htt_rx_handle_amsdu_mon_32()
ath10k_htt_rx_handle_amsdu_mon_64()
```

The tested QCA6174 configuration uses the 32-bit implementation.

The reconstruction function processes receive buffers identified through HTT physical address descriptors.

The firmware-provided indication contains length and termination information used during reconstruction.

### 12.3 RX buffer geometry

Source inspection established:

```c
#define HTT_RX_BUF_SIZE 2048
```

The initial receive buffer also contains a hardware-specific receive descriptor.

Inspection of the compiled descriptor structure using pahole established:

```text
sizeof(struct htt_rx_desc_v1) = 300 bytes
```

The initial payload capacity was therefore:

```text
2048 - 300 = 1748 bytes
```

Continuation buffers can contribute up to 2048 bytes each.

### 12.4 Initial interpretation

The observed difference of 1748 bytes matched the initial receive payload capacity exactly.

The observations were consistent with reconstruction terminating after the initial buffer while the announced aggregate length remained incomplete.

The original implementation could report the incomplete length and still return success from the reconstruction function.

This allowed an incomplete receive object to remain eligible for subsequent processing.

### 12.5 Relationship to the original skb_trim warnings

The original skb_trim warning records also contained register-value differences of 1744 bytes.

The following numerical relationship was noted:

```text
1748 - 4 = 1744
```

Four bytes correspond to the frame check sequence length.

However, the warning register values were not independently established as direct measurements of the same receive-buffer quantities.

No individual incomplete aggregate was directly correlated with an original skb_trim warning.

The numerical relationship was therefore retained as an investigative observation rather than proof of a shared root cause.

---

## 13. Experimental version v0.2.1

### 13.1 Objective

Prevent incomplete receive aggregates from being delivered to subsequent receive-processing stages.

The design sought to distinguish an incomplete aggregate from a transport-level failure requiring driver recovery.

### 13.2 Receive validity marker

An internal validity marker was introduced into:

```text
struct ath10k_skb_rxcb
```

The added field was:

```c
bool rx_invalid;
```

The marker was initialized when receive buffers were allocated.

Incomplete reconstruction detected in the targeted 32-bit monitor path could then be associated with the affected socket buffer.

### 13.3 Control buffer compatibility

The size and layout of the driver-specific receive control structure were inspected.

Before the modification:

```text
sizeof(struct ath10k_skb_rxcb) = 32 bytes
```

After the modification:

```text
sizeof(struct ath10k_skb_rxcb) = 32 bytes
```

The additional boolean occupied existing padding.

The Linux socket buffer control area was confirmed to contain 48 bytes in the tested kernel configuration.

The driver-specific metadata is subsequently replaced by mac80211 receive status information before delivery.

The invalidity marker was therefore consumed before that metadata transition.

### 13.4 Controlled aggregate rejection

A helper function was introduced to inspect the extracted receive aggregate for invalidity markers.

When an invalid aggregate was identified in the targeted 32-bit monitor path, it was purged before subsequent receive processing.

The intended behavior was:

```text
Incomplete reconstruction
        |
        v
Mark receive buffer invalid
        |
        v
Complete aggregate extraction
        |
        v
Inspect aggregate validity
        |
        +-- Valid --> Continue normal processing
        |
        +-- Invalid --> Release aggregate
```

The implementation retained existing transport-level recovery behavior for other error conditions.

### 13.5 Five-minute validation

| Metric | Result |
|---|---:|
| Capture duration | 300 s |
| Captured packets | 45,242 |
| Packets received by filter | 45,270 |
| Kernel capture drops | 0 |
| skb_trim warnings | 0 |
| Incomplete aggregate warnings | 0 |

### 13.6 One-hour validation

| Metric | Result |
|---|---:|
| Capture duration | 3600 s |
| Captured packets | 287,755 |
| Packets received by filter | 287,812 |
| Kernel capture drops | 0 |
| Incomplete aggregate warnings | 3 |
| Controlled aggregate rejections | 3 |
| skb_trim warnings | 0 |
| Unexpected recovery events | 0 |
| Firmware crashes | 0 |
| Mean non-idle CPU usage | 0.24% |
| Maximum non-idle CPU usage | 1.00% |
| Mean free memory | 3269.5 MiB |
| Minimum free memory | 3262.0 MiB |

The incomplete aggregate warnings were followed by corresponding controlled rejection messages.

The interface remained active for several hours after the scheduled capture because the earlier test procedure did not guarantee immediate interface shutdown.

Twenty-one additional incomplete aggregate warnings and corresponding rejection messages were recorded after capture termination.

These additional events are excluded from the one-hour capture statistics.

### 13.7 Assessment

The runtime observations supported the validity marking and controlled rejection mechanisms.

However, source inspection revealed that incomplete reconstruction could also affect socket buffer metadata before the aggregate reached the rejection stage.

Further defensive modifications were therefore considered necessary.

**Associated design decisions: RX-002 and RX-003.**

---

## 14. Investigation of fragment accounting

### 14.1 Original reconstruction behavior

The original 32-bit monitor reconstruction implementation attaches continuation buffers to the initial socket buffer through a fragment list.

The helper:

```text
ath10k_htt_append_frag_list()
```

updates the parent socket buffer length metadata.

The original first-fragment attachment used the announced remaining aggregate length rather than exclusively the length of the fragment actually attached at that point.

This meant that the parent socket buffer could temporarily describe data that had not yet been attached.

If reconstruction completed normally, the final representation could be consistent.

If reconstruction terminated prematurely, the parent metadata could remain inconsistent with the available fragment chain.

### 14.2 Socket buffer invariants

The investigation focused on the relationship between:

```text
skb->len
skb->data_len
actual attached fragment lengths
```

For the targeted reconstruction path, the parent socket buffer should describe the data actually represented by its linear portion and attached fragments.

An announced future length is not equivalent to an already attached data length.

### 14.3 Interaction with linearization

The Linux implementation of skb_linearize ultimately relies on:

```text
__pskb_pull_tail()
```

The implementation uses socket buffer length metadata when copying non-linear data into the linear head.

The investigated implementation includes a BUG_ON condition associated with failure of skb_copy_bits during that operation.

Consequently, inconsistent fragment metadata could potentially make defensive linearization unsafe.

No such BUG_ON was observed during the reported tests.

This concern was identified through source analysis rather than a reproduced kernel crash.

### 14.4 Design implication

Rejecting an incomplete aggregate after reconstruction is not sufficient justification for allowing inconsistent socket buffer metadata during reconstruction.

The implementation should account for fragments as they are actually attached.

---

## 15. Experimental version v0.2.2a

### 15.1 Actual fragment length accounting

The first continuation buffer attachment was modified to account for the actual fragment length.

Conceptually:

```text
Original approach:

Parent length += announced remaining aggregate length

Modified approach:

Parent length += actual attached fragment length
```

Each subsequent attached fragment contributes its actual length to the parent socket buffer metadata.

The implementation updates:

```text
msdu->len
msdu->data_len
```

The fragment chain is explicitly terminated as fragments are attached.

### 15.2 Incomplete multi-buffer reconstruction

The incomplete aggregate validity marker was extended to cover reconstruction that terminates with remaining data after continuation buffers have been processed.

This complements the earlier invalidity marking of incomplete initial-buffer reconstruction.

### 15.3 Error-path ownership

Source inspection identified a potential ownership issue in the 32-bit monitor receive path.

When reconstruction returned an error, the current socket buffer had not necessarily been inserted into the surrounding receive queue.

Purging the queue alone would therefore not necessarily release the current buffer.

An explicit release of the current socket buffer was added before purging the surrounding queue.

The intent is to release the current reconstruction object, including its attached fragment chain, when ownership has not yet been transferred to the queue.

### 15.4 Assessment

The changes addressed two additional source-supported robustness concerns:

- Premature accounting of unattached continuation data.
- Potential omission of the current receive buffer from error-path cleanup.

These concerns were identified through source inspection.

Dedicated runtime reproduction of the ownership failure was not performed.

**Associated design decisions: RX-004 and RX-005.**

---

## 16. Investigation of HTT descriptor boundaries

### 16.1 HTT receive indications

The monitor receive reconstruction path uses HTT receive indications containing physical address descriptors.

The descriptor structures differ according to target addressing width.

| Descriptor format | Size |
|---|---:|
| 32-bit physical address descriptor | 8 bytes |
| 64-bit physical address descriptor | 12 bytes |

The tested QCA6174 hardware uses the 32-bit format.

### 16.2 Logical MSDUs and physical descriptors

The receive indication contains an MSDU count.

Monitor reconstruction may consume additional physical descriptors when continuation buffers are present.

The investigation identified a need to distinguish:

- The number of logical receive objects being processed.
- The number of physical descriptors available in the indication.
- The number of descriptors consumed during reconstruction.

The exact firmware-side semantics of every indication field were not independently established from a complete protocol specification.

The experimental changes therefore use the available indication length to establish a defensive descriptor boundary.

### 16.3 Header validation

Source inspection also identified receive indication fields being accessed before complete validation of the available header length.

This motivated additional validation before parsing the targeted HTT receive indication.

### 16.4 Error handling

An invalid or incomplete transport indication may leave the receive ring and firmware state inconsistent.

Such conditions require different handling from an incomplete aggregate that can be safely discarded after reconstruction.

The distinction between controlled aggregate rejection and transport-level recovery was retained.

---

## 17. Experimental version v0.2.2b

### 17.1 Descriptor boundary checks

An explicit end boundary was introduced for the available 32-bit receive descriptors.

The monitor reconstruction function was modified to receive that boundary.

Before advancing to a continuation descriptor, the implementation checks that the next descriptor remains within the available indication.

The surrounding 32-bit physical address processing loop also checks the descriptor boundary before processing another receive object.

### 17.2 HTT header validation

A minimum header-length check was introduced before generic HTT message-type processing.

Additional validation was introduced before parsing the in-order receive indication.

The targeted validation checks include:

- Sufficient linear header data.
- Expected linear representation of the receive indication.
- Sufficient space for the relevant receive indication header.

Malformed receive indication headers trigger the existing recovery mechanism in the targeted in-order processing path.

### 17.3 Unexpected continuation fragments

The reconstruction implementation was also modified to mark an aggregate invalid when continuation processing encounters a condition in which the announced remaining length has already been exhausted.

The objective is to prevent such a reconstruction from being treated as an ordinary valid aggregate.

### 17.4 Scope

The changes primarily target the 32-bit monitor reconstruction implementation used by the tested hardware.

Some header validation changes affect shared HTT processing.

The 64-bit monitor implementation was not comprehensively hardened or validated.

### 17.5 Assessment

The changes compiled successfully as part of the subsequent consolidated version.

The specific malformed-header and descriptor-boundary failure paths have not yet been exercised through dedicated fault injection.

**Associated design decisions: RX-006, RX-007 and RX-008.**

---

## 18. Experimental version v0.2.2c

### 18.1 Short receive descriptor indication

The existing in-order receive processing function contains a check for insufficient receive descriptor data.

Source inspection identified that the original failure path returned an invalid-argument error without necessarily initiating the receive recovery mechanism.

### 18.2 Recovery handling

The targeted 32-bit failure path was modified to:

1. Mark the receive state as confused.
2. Initiate the existing ath10k recovery mechanism.
3. Return an I/O error.

The implementation reuses the driver's existing recovery infrastructure.

It does not introduce a separate recovery mechanism.

### 18.3 Assessment

The change is intended to prevent ordinary receive processing from continuing after a potentially inconsistent transport indication.

Its specific recovery behavior remains to be validated through controlled malformed-indication testing.

No recovery event was triggered during the subsequent ordinary capture tests.

**Associated design decision: RX-009.**

---

## 19. Investigation of memory accounting

### 19.1 truesize consideration

The Linux socket buffer truesize field was investigated during the fragment accounting review.

Unlike the logical data length, truesize represents memory-accounting information associated with a socket buffer.

The investigation considered whether the parent socket buffer should additionally account for the allocation sizes of attached continuation buffers.

### 19.2 Relevant source behavior

The following mechanisms were examined:

```text
skb_len_add()
skb_release_data()
skb_drop_list()
__pskb_pull_tail()
pskb_expand_head()
skb_try_coalesce()
```

These functions illustrate that socket buffer memory accounting depends on ownership, allocation and transformation behavior.

Simply adding the truesize of every independently allocated fragment to the parent socket buffer was not established as correct for the targeted reconstruction path.

In particular, subsequent fragment consumption and linearization could require corresponding accounting adjustments.

### 19.3 Development decision

No additional truesize modification was introduced.

The patch set retains the existing memory-accounting behavior while correcting the identified logical fragment length accounting.

This avoids introducing an unverified memory-accounting change.

### 19.4 Remaining uncertainty

The absence of visible memory exhaustion during ordinary capture does not establish complete memory-accounting correctness.

Dedicated instrumentation and longer-duration testing remain necessary.

**Associated design decision: MEM-001.**

---

## 20. Consolidated experimental version v0.2.5

### 20.1 Purpose

Version v0.2.5 consolidates the preceding experimental modifications into a single reference implementation.

The version includes:

| Decision | Modification |
|---|---|
| RX-001 | Defensive RX buffer linearization |
| RX-002 | Internal invalidity marker |
| RX-003 | Controlled aggregate rejection |
| RX-004 | Actual fragment length accounting |
| RX-005 | Error-path ownership cleanup |
| RX-006 | Descriptor boundary validation |
| RX-007 | HTT header validation |
| RX-008 | Unexpected continuation fragment handling |
| RX-009 | Recovery on targeted malformed indications |

The decision not to modify truesize remains documented as MEM-001.

### 20.2 Source and binary preservation

The consolidated source files, compiled modules, incremental patches and module symbol information were preserved.

Checksums were generated for the archived files.

The patch was checked for reversibility against the corresponding source state.

### 20.3 Compilation results

The consolidated driver compiled successfully against:

```text
6.12.122+deb13-amd64
```

The module version information matched the running kernel.

The exported module symbol information remained unchanged relative to the preceding experimental baseline.

This does not independently establish complete ABI compatibility with every external consumer or kernel configuration.

### 20.4 Module checksums

The experimental modules produced the following SHA-256 checksums.

ath10k_core.ko:

```text
5f4082d27f094b0eede1aa5a58ddf5f69970eadeefaf6bbead1dcf44725d6bab
```

ath10k_pci.ko:

```text
41fb413294fb9b29aca51b6e8fd14444c1e8e55a04b719d551c0853ee7dbc464
```

ath10k_usb.ko:

```text
00dfa64f9105d5a409ce6b720cb1c1ae0061b0726f1948f101c758871409a022
```

The PCI and USB modules were rebuilt as part of the development process.

The experimental source modifications were concentrated in the driver core receive implementation and its internal metadata structure.

The USB module was not runtime-tested.

### 20.5 Temporary module loading

The consolidated core and PCI modules were temporarily loaded.

The historical firmware was retained.

The initialization log confirmed:

```text
raw 1 hwcrypto 1
```

The wireless interface was subsequently configured for passive monitor reception.

No permanent system-wide driver replacement was required for these experiments.

---

## 21. Automated validation harness

### 21.1 Motivation

Earlier capture tests required multiple manual operations.

These included:

- Configuring monitor mode.
- Starting capture.
- Recording resource measurements.
- Recording kernel messages.
- Stopping capture.
- Disabling the wireless interface.
- Collecting the final report.

The manual procedure allowed the interface to remain active after capture termination.

This complicated the distinction between events recorded during the capture and events occurring afterward.

### 21.2 Automated procedure

A reusable validation harness was introduced.

Its responsibilities include:

1. Validate the requested test configuration.
2. Check the loaded driver parameters.
3. Configure the monitor interface.
4. Set the requested frequency and channel width.
5. Record initial interface counters.
6. Record the test start time.
7. Start resource measurements.
8. Perform a timed passive capture.
9. Stop resource measurements.
10. Disable the monitor interface.
11. Record final interface counters.
12. Collect relevant kernel messages.
13. Generate a consolidated report.

### 21.3 Capture configuration

The harness uses tcpdump with a snapshot length of 256 bytes.

Captured data is written to:

```text
/dev/null
```

This allows receive-path validation without retaining packet payloads.

### 21.4 Recorded artifacts

Each test produces a separate result directory containing files such as:

```text
TEST_START
TEST_END
capture.txt
interface-before.txt
interface-after.txt
kernel.txt
kernel-version.txt
memory-before.txt
memory-after.txt
regdomain.txt
report.txt
vmstat.txt
wifi-info.txt
```

These artifacts preserve the information required to review the reported test results.

Raw environment-specific artifacts require sanitization before public distribution.

### 21.5 Monitored anomalies

The validation harness monitors kernel messages associated with:

- Incomplete aggregate warnings.
- Controlled aggregate rejections.
- Invalid HTT receive headers.
- Failed physical address list processing.
- skb_trim warnings.
- Other kernel warnings.
- Recovery events.
- Firmware crashes.
- Kernel BUG events.

The monitored message patterns are not an exhaustive detector of all possible driver failures.

### 21.6 Resource measurements

CPU and memory statistics are collected using vmstat.

The initial cumulative sample is excluded from the interval-based resource calculation.

CPU non-idle usage is calculated from the reported idle percentage.

The resulting measurements represent the overall test environment rather than isolated ath10k driver resource consumption.

### 21.7 Known harness limitations

The current harness does not independently verify the identity of the loaded module binary.

The version recorded in the report is supplied by the operator.

The harness verifies relevant module parameters but does not establish that the loaded binary matches a particular archived checksum.

Additional limitations include:

- No periodic progress indicator during capture.
- Cleanup cannot be guaranteed following a kernel crash or SIGKILL.
- Kernel log collection uses timestamp boundaries with limited resolution.
- Radio traffic is not controlled.
- Capture completeness cannot be independently established.

**Associated design decision: TEST-001.**

---

## 22. Initial v0.2.5 validation

### 22.1 Thirty-second smoke test

| Metric | Result |
|---|---:|
| Date | 2026-12-28 |
| Duration | 30 s |
| Frequency | 5500 MHz |
| Channel width | HT20 |
| Captured packets | 2,486 |
| Packets received by filter | 2,510 |
| Kernel capture drops | 0 |
| Incomplete aggregate warnings | 0 |
| skb_trim warnings | 0 |
| Unexpected recovery events | 0 |
| Firmware crashes | 0 |
| Mean non-idle CPU usage | 0.17% |
| Maximum non-idle CPU usage | 1.00% |
| Mean free memory | 3160.5 MiB |
| Minimum free memory | 3159.2 MiB |
| Automatic interface shutdown | Successful |

The smoke test confirmed ordinary monitor reception and successful operation of the automated validation harness.

### 22.2 Five-minute capture test

| Metric | Result |
|---|---:|
| Date | 2026-12-28 |
| Duration | 300 s |
| Frequency | 5500 MHz |
| Channel width | HT20 |
| Captured packets | 62,727 |
| Packets received by filter | 62,801 |
| Kernel capture drops | 0 |
| Incomplete aggregate warnings | 0 |
| skb_trim warnings | 0 |
| Unexpected recovery events | 0 |
| Firmware crashes | 0 |
| Mean non-idle CPU usage | 0.27% |
| Maximum non-idle CPU usage | 1.00% |
| Mean free memory | 3168.6 MiB |
| Minimum free memory | 3158.3 MiB |
| Automatic interface shutdown | Successful |

The five-minute test completed normally.

No monitored receive-path anomalies were recorded.

However, the absence of incomplete aggregates meant that the rejection mechanism was not exercised during these initial v0.2.5 tests.

An extended capture was therefore performed.

---

## 23. v0.2.5 one-hour endurance test

### 23.1 Objective

The endurance test was intended to evaluate:

- Sustained passive monitor reception.
- Recurrence of the original skb_trim warning.
- Handling of incomplete receive aggregates.
- Unexpected driver recovery.
- Firmware stability.
- Resource consumption.
- Automatic capture termination.
- Automatic interface shutdown.

No additional firmware or driver modifications were introduced between the initial v0.2.5 tests and the endurance test.

### 23.2 Test configuration

| Parameter | Value |
|---|---|
| Date | 2026-12-28 |
| Experimental version | v0.2.5 |
| Kernel | 6.12.122+deb13-amd64 |
| Hardware | QCA6174 hw3.2 |
| Firmware | RM.4.4.1.c2-00057-QCARMSWP-1 |
| Frame mode | RAW |
| Cryptography | Hardware |
| Frequency | 5500 MHz |
| Channel | 100 |
| Channel width | HT20 |
| Requested duration | 3600 s |
| Snapshot length | 256 bytes |
| Capture destination | /dev/null |

### 23.3 Initial concern during testing

The automated validation harness did not display periodic progress information.

This initially raised concern that the capture process might have stalled.

A separate diagnostic session was used to inspect:

- Running capture processes.
- Test output files.
- Interface state.
- Receive counters.
- Kernel messages.
- Resource measurements.

The diagnostic established that the capture had completed normally.

The interface had been automatically disabled and the final report had been generated.

This identified an observability limitation in the validation harness rather than a driver failure.

A periodic progress indicator remains a future improvement.

### 23.4 Final results

| Metric | Result |
|---|---:|
| Effective duration | 3600 s |
| Captured packets | 469,281 |
| Packets received by filter | 469,281 |
| Kernel capture drops | 0 |
| Initial interface RX packets | 65,335 |
| Final interface RX packets | 534,620 |
| Interface RX packet increase | 469,285 |
| Initial interface RX bytes | 6,076,305 |
| Final interface RX bytes | 50,708,165 |
| Interface RX byte increase | 44,631,860 |
| Interface RX errors | 0 |
| Interface RX drops | 0 |
| Interface TX packet increase | 0 |
| Incomplete aggregate warnings | 12 |
| Controlled aggregate rejections | 12 |
| skb_trim warnings | 0 |
| Invalid HTT RX header warnings | 0 |
| Failed physical address list processing | 0 |
| Other monitored kernel warnings | 0 |
| Unexpected recovery events | 0 |
| Firmware crashes | 0 |
| Kernel BUG events | 0 |
| Mean non-idle CPU usage | 0.33% |
| Maximum non-idle CPU usage | 6.00% |
| Mean free memory | 3152.7 MiB |
| Minimum free memory | 3147.2 MiB |
| Resource measurement samples | 719 |
| Capture exit status | 124 — expected timeout |
| Test script exit status | 0 |
| Interface shutdown exit status | 0 |

The capture completed after the requested duration.

The exit status of 124 corresponds to the expected expiration of the timeout command.

The test script completed successfully.

### 23.5 Capture counter interpretation

The difference between the interface RX packet increase and the number of captured packets was four packets.

This small difference does not establish a driver failure.

Interface counters and packet capture counters are measured at different points in the receive path and over slightly different intervals.

The reported zero kernel capture drops refers specifically to the packet capture mechanism.

It does not establish zero radio-layer loss or zero driver-side rejection.

The twelve incomplete aggregates were explicitly rejected before ordinary delivery.

---

## 24. Discovery of incomplete multi-buffer reconstruction

### 24.1 New runtime evidence

Earlier incomplete aggregate warnings consistently exhibited a difference of 1748 bytes between the announced length and the remaining length.

During the v0.2.5 endurance test, two additional values were observed:

```text
3796 bytes
5844 bytes
```

These values extended the investigation beyond the initial receive buffer.

### 24.2 Complete anomaly dataset

| Event | Announced length | Remaining length | Accounted length |
|---:|---:|---:|---:|
| 1 | 13644 | 11896 | 1748 |
| 2 | 11835 | 10087 | 1748 |
| 3 | 9012 | 3168 | 5844 |
| 4 | 1951 | 203 | 1748 |
| 5 | 4662 | 866 | 3796 |
| 6 | 10372 | 6576 | 3796 |
| 7 | 11323 | 9575 | 1748 |
| 8 | 14393 | 12645 | 1748 |
| 9 | 15524 | 13776 | 1748 |
| 10 | 9791 | 5995 | 3796 |
| 11 | 12982 | 11234 | 1748 |
| 12 | 8935 | 7187 | 1748 |

Each incomplete aggregate warning was followed by a corresponding controlled rejection message.

### 24.3 Established numerical relationship

All twelve observations follow:

```text
Accounted length = 1748 + n * 2048
```

The observed values are:

```text
1748 + 0 * 2048 = 1748
1748 + 1 * 2048 = 3796
1748 + 2 * 2048 = 5844
```

This relationship matches the previously established receive buffer geometry.

### 24.4 Distribution

| Accounted length | Inferred continuation buffers | Occurrences | Proportion |
|---:|---:|---:|---:|
| 1748 bytes | 0 | 8 | 66.7% |
| 3796 bytes | 1 | 3 | 25.0% |
| 5844 bytes | 2 | 1 | 8.3% |
| Total | — | 12 | 100% |

### 24.5 Conceptual buffer representation

The initial buffer contains a 300-byte receive descriptor and up to 1748 bytes of payload.

Continuation buffers can contain up to 2048 bytes of additional data.

```text
Initial RX buffer:

+------------+----------------------+
| Descriptor | Initial payload      |
| 300 bytes  | 1748 bytes           |
+------------+----------------------+
             Total buffer: 2048 bytes
```

The observed accounted lengths are consistent with the following reconstruction patterns:

```text
Pattern A:

[1748]

Accounted length: 1748 bytes


Pattern B:

[1748] + [2048]

Accounted length: 3796 bytes


Pattern C:

[1748] + [2048] + [2048]

Accounted length: 5844 bytes
```

The diagrams describe inferred data representation, not directly instrumented individual DMA transactions.

### 24.6 Chronology of the anomalies

The twelve anomalies were concentrated in two groups.

| Event | Elapsed capture time | Accounted length |
|---:|---|---:|
| 1 | 00:20:37 | 1748 |
| 2 | 00:20:47 | 1748 |
| 3 | 00:21:30 | 5844 |
| 4 | 00:21:33 | 1748 |
| 5 | 00:21:57 | 3796 |
| 6 | 00:22:02 | 3796 |
| 7 | 00:22:03 | 1748 |
| 8 | 00:22:11 | 1748 |
| 9 | 00:22:23 | 1748 |
| 10 | 00:54:48 | 3796 |
| 11 | 00:55:06 | 1748 |
| 12 | 00:55:22 | 1748 |

The first group contained nine events over 106 seconds.

The second group contained three events over 34 seconds.

The capture remained active after both groups and completed normally.

### 24.7 Interpretation of temporal clustering

The concentration of anomalies into two relatively short intervals is an experimental observation.

Possible explanations include:

- Changes in radio traffic characteristics.
- Changes in aggregate size distribution.
- Particular receive indication sequences.
- Firmware state changes.
- Other unobserved environmental or implementation conditions.

No available measurement establishes which explanation is correct.

The temporal clustering is retained as a potential subject for future investigation.

### 24.8 Implications for RX-004

The additional accounted lengths are consistent with incomplete reconstruction occurring after one or more continuation buffers have been processed.

This strengthens the justification for accounting for actual attached fragment lengths throughout reconstruction.

The observations support the relevance of RX-004 beyond the initial-buffer-only failure pattern.

However, the recorded warnings do not independently verify the values of:

```text
skb->len
skb->data_len
skb->truesize
```

at every reconstruction stage.

Dedicated instrumentation remains necessary to verify those invariants directly.

### 24.9 Implications for RX-002 and RX-003

All twelve incomplete aggregate warnings were followed by controlled rejection events.

The targeted skb_trim warning did not recur.

No unexpected recovery event or firmware crash was recorded.

The results provide additional runtime evidence supporting the combined validity marking and rejection mechanisms.

They do not establish correct handling of every malformed receive indication.

### 24.10 Updated failure model

The investigation must now account for incomplete reconstruction consistent with termination at multiple stages:

```text
Initial receive buffer
        |
        +-- Incomplete termination
        |
        v
First continuation buffer
        |
        +-- Incomplete termination
        |
        v
Additional continuation buffers
        |
        +-- Incomplete termination
        |
        v
Complete reconstruction
```

The internal firmware-side mechanism responsible for the observed conditions remains unresolved.

Further analysis is available in [ROOT_CAUSE_ANALYSIS.md](ROOT_CAUSE_ANALYSIS.md).

---

## 25. Consolidated experimental results

### 25.1 Original driver with compatible historical firmware

| Configuration | Duration | Captured packets | Kernel capture drops | skb_trim warnings |
|---|---:|---:|---:|---:|
| Hardware cryptography | 300 s | 11,479 | 0 | 2 |
| Software cryptography | 300 s | 25,127 | 0 | 5 |
| Total | 600 s | 36,606 | 0 | 7 |

These tests established that restoring monitor reception did not eliminate the receive-path warning.

### 25.2 Patched-driver tests

| Version | Duration | Captured packets | Kernel capture drops | skb_trim warnings |
|---|---:|---:|---:|---:|
| v0.1 | 300 s | 29,488 | 0 | 0 |
| v0.1 | 3600 s | 255,639 | 0 | 0 |
| v0.2.1 | 300 s | 45,242 | 0 | 0 |
| v0.2.1 | 3600 s | 287,755 | 0 | 0 |
| v0.2.5 | 30 s | 2,486 | 0 | 0 |
| v0.2.5 | 300 s | 62,727 | 0 | 0 |
| v0.2.5 | 3600 s | 469,281 | 0 | 0 |
| Total | 11,730 s | 1,152,618 | 0 | 0 |

The reported patched-driver capture duration totals 3 hours, 15 minutes and 30 seconds.

The original targeted warning did not recur during these reported patched-driver tests.

### 25.3 Controlled aggregate rejection

| Version | Test duration | Incomplete aggregate warnings | Controlled rejections |
|---|---:|---:|---:|
| v0.1 | 3600 s | 3 | Not implemented |
| v0.2.1 | 3600 s | 3 | 3 |
| v0.2.5 | 3600 s | 12 | 12 |

Additional events recorded outside scheduled capture intervals are excluded from this table.

### 25.4 Consolidated v0.2.5 results

| Test | Duration | Captured packets | Kernel capture drops | Controlled rejections | skb_trim warnings |
|---|---:|---:|---:|---:|---:|
| Smoke test | 30 s | 2,486 | 0 | 0 | 0 |
| Short-duration test | 300 s | 62,727 | 0 | 0 | 0 |
| Endurance test | 3600 s | 469,281 | 0 | 12 | 0 |
| Total | 3930 s | 534,494 | 0 | 12 | 0 |

All three v0.2.5 tests completed normally.

All three tests successfully disabled the monitor interface after capture.

No unexpected recovery events or firmware crashes were recorded.

### 25.5 Performance interpretation

The different packet counts observed across driver versions must not be interpreted as comparative throughput measurements.

The radio environment was uncontrolled.

Differences in capture volume may reflect changes in nearby wireless activity rather than changes in driver performance.

The resource measurements establish observed system behavior during the reported tests.

They do not constitute an isolated driver performance benchmark.

---

## 26. Investigation timeline

| Stage | Finding | Resulting decision |
|---|---|---|
| Initial monitor testing | Monitor interface available but no frames received | Investigate firmware and driver configuration |
| Kernel comparison | Failure reproduced across multiple kernels | Retain a controlled development environment |
| Firmware inspection | Initially installed firmware did not advertise RAW support | Investigate historical firmware |
| Historical firmware selection | RAW monitor reception restored | FW-001 |
| Sustained capture | skb_trim warnings observed | Investigate RX undecapsulation |
| Binary and source inspection | Relevant FCS trimming operation identified | RX-001 |
| v0.1 validation | Targeted warning absent; incomplete aggregates observed | Investigate reconstruction |
| RX descriptor inspection | Initial payload capacity established as 1748 bytes | Refine failure model |
| v0.2.1 | Invalidity marker and controlled rejection implemented | RX-002, RX-003 |
| Fragment source review | Announced continuation length accounted prematurely | RX-004 |
| Ownership review | Current reconstruction buffer potentially omitted from error cleanup | RX-005 |
| Descriptor review | Additional descriptor boundaries required | RX-006 |
| Header review | Additional HTT header validation required | RX-007 |
| Continuation review | Unexpected continuation conditions identified | RX-008 |
| Recovery review | Targeted malformed indications require recovery handling | RX-009 |
| Memory-accounting review | Additional truesize changes not sufficiently justified | MEM-001 |
| Validation procedure review | Manual capture termination introduced ambiguity | TEST-001 |
| v0.2.5 consolidation | Combined defensive implementation compiled and loaded | Experimental reference version |
| Initial v0.2.5 tests | Ordinary reception and automated shutdown demonstrated | Proceed to endurance testing |
| One-hour endurance test | 469,281 packets captured and 12 incomplete aggregates rejected | Retain v0.2.5 |
| Multi-buffer evidence | Accounted lengths of 1748, 3796 and 5844 observed | Strengthen reconstruction failure model |
| Documentation phase | Technical history and limitations consolidated | Prepare independently reviewable patch set |

---

## 27. Design decision traceability

| Identifier | Subject | Current evidence |
|---|---|---|
| FW-001 | Historical RAW-capable firmware selection | Monitor reception restored experimentally |
| RX-001 | Defensive RX buffer linearization | Targeted warning absent during reported patched-driver tests |
| RX-002 | Internal invalidity marker | Runtime evidence from incomplete aggregate handling |
| RX-003 | Controlled aggregate rejection | Corresponding rejection events observed |
| RX-004 | Actual fragment length accounting | Source analysis and runtime evidence consistent with incomplete multi-buffer reconstruction |
| RX-005 | Error-path ownership cleanup | Source review and compilation |
| RX-006 | Descriptor boundary validation | Source review and compilation |
| RX-007 | HTT header validation | Source review, compilation and ordinary runtime operation |
| RX-008 | Unexpected continuation fragment handling | Source review and compilation |
| RX-009 | Recovery on targeted malformed indications | Source review and compilation |
| MEM-001 | Preserve existing truesize behavior | Documented source-supported development decision |
| TEST-001 | Automated validation harness | Successful execution of three v0.2.5 tests |

The absence of a runtime failure is not equivalent to direct validation of the corresponding defensive error path.

Further rationale is available in [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md).

---

## 28. Established findings

The investigation established the following findings for the tested configuration:

- Monitor reception was not observed with the initially installed firmware.
- The initially installed firmware did not advertise RAW mode support.
- A compatible historical firmware restored RAW monitor reception.
- The original driver produced skb_trim warnings during sustained capture.
- Switching to software cryptography did not eliminate the warnings.
- The relevant warning call site was identified through binary and source inspection.
- The warning did not recur during the reported patched-driver tests.
- The hardware-specific initial receive payload capacity is 1748 bytes.
- Continuation buffers can contribute up to 2048 bytes.
- Incomplete aggregate warnings exhibited accounted lengths of 1748, 3796 and 5844 bytes.
- All twelve incomplete aggregate warnings during the v0.2.5 endurance test were followed by controlled rejection messages.
- Version v0.2.5 completed thirty-second, five-minute and one-hour capture tests.
- The automated validation harness successfully disabled the monitor interface after all three v0.2.5 tests.

These findings are limited to the reported hardware, firmware, kernel and experimental configurations.

---

## 29. Remaining uncertainties

### 29.1 Firmware-side cause

The internal firmware mechanism responsible for incomplete receive aggregate reconstruction remains unresolved.

The investigation does not establish whether the underlying condition originates from:

- Incorrect firmware-provided length information.
- Incorrect termination information.
- Firmware and driver protocol interpretation differences.
- Receive indication sequencing.
- Another unverified condition.

### 29.2 Relationship between warning types

No direct per-buffer correlation has established that the original skb_trim warnings and subsequent incomplete aggregate warnings share an identical underlying cause.

The available evidence supports investigation of both mechanisms but does not establish definitive causality.

### 29.3 Socket buffer invariants

The experimental implementation has not been instrumented to verify every intermediate value of:

```text
skb->len
skb->data_len
skb->truesize
```

The correctness of all fragment ownership and memory-accounting transitions remains to be established.

### 29.4 PPDU state handling

The controlled rejection mechanism discards invalid aggregates before subsequent PPDU and MPDU processing.

The implications of skipping those processing stages for receive state tracking require additional review.

### 29.5 Error-path coverage

Dedicated runtime validation remains necessary for:

- Allocation and linearization failures.
- Missing physical address buffers.
- Truncated HTT headers.
- Descriptor boundary violations.
- Unexpected continuation descriptors.
- Empty or inconsistent receive indications.
- Recovery behavior following malformed indications.

### 29.6 Hardware and driver coverage

The experimental work primarily targets the 32-bit monitor receive path of the tested QCA6174 hardware.

The following configurations remain insufficiently validated:

- Other QCA6174 hardware revisions.
- Other ath10k-supported chipsets.
- The 64-bit monitor reconstruction implementation.
- USB transport.
- Other kernel versions using the modified driver.
- Managed-mode operation using the complete patch set.
- Alternative firmware and cryptography configurations.

### 29.7 Regulatory behavior

The historical firmware and board configuration reported a device regulatory domain differing from the configured global regulatory domain.

The implications of this discrepancy were not resolved during the investigation.

Validation remained restricted to passive reception on the selected frequencies.

No regulatory restriction bypass was introduced.

### 29.8 Historical firmware security

The selected firmware originates from a historical linux-firmware repository snapshot.

Its age may introduce compatibility, maintenance and security concerns.

The investigation does not establish that this firmware is suitable for general-purpose or security-sensitive deployment.

### 29.9 Long-duration stability

The longest individual controlled v0.2.5 capture test lasted one hour.

A twenty-four-hour endurance test was considered but deferred because of practical time constraints.

Longer-duration stability remains unverified.

---

## 30. Current development status

Version v0.2.5 remains the endurance-test reference version.

The immediate development objectives are:

- Preserve the investigation history.
- Maintain reproducible source and patch archives.
- Document modification rationale directly within the source files.
- Maintain traceability between source modifications and design decisions.
- Prepare neutral, independently reviewable source modifications.
- Preserve upstream copyright and licensing information.
- Perform non-regression validation following documentation and repository preparation.

Subsequent revisions completed the source annotations (v0.2.6), neutralized helper and diagnostic names (v0.2.7), and prepared the cumulative source distribution (v0.2.8). Short regression tests passed for v0.2.6 and v0.2.7; v0.2.8 was independently reconstructed and compiled but not separately loaded. See [build reproducibility](REPRODUCIBILITY.md) and [changelog](../CHANGELOG.md).

---

## 31. Future investigation

Future work should prioritize direct verification of the receive-path invariants and targeted error conditions.

| Investigation | Objective |
|---|---|
| Per-buffer instrumentation | Verify actual fragment lengths and parent metadata |
| Fault injection | Exercise malformed receive indications and error paths |
| Memory-accounting review | Establish truesize and ownership correctness |
| PPDU state review | Evaluate the consequences of aggregate rejection |
| Recovery testing | Validate recovery after targeted transport errors |
| Capture progress reporting | Improve validation harness observability |
| Module identity verification | Associate runtime results with a verified binary |
| Long-duration capture | Evaluate stability beyond one hour |
| Managed-mode regression testing | Identify unintended effects outside monitor operation |
| Hardware compatibility testing | Establish applicability beyond the tested adapter |
| Firmware comparison | Identify relevant differences between firmware implementations |
| Upstream review | Obtain independent technical assessment |

These activities remain future validation objectives.

They are not represented as completed work.

---

## 32. Conclusion

The investigation began with a wireless adapter that advertised monitor-mode support but did not deliver captured frames under the initially installed firmware.

The selection of a compatible historical RAW-capable firmware restored passive monitor reception.

Subsequent testing exposed receive-path warnings associated with the existing RAW undecapsulation implementation.

Progressive source analysis identified additional robustness concerns involving non-linear socket buffers, incomplete aggregate reconstruction, fragment length accounting, buffer ownership and HTT descriptor validation.

The experimental modifications were developed incrementally and consolidated into version v0.2.5.

Across the reported patched-driver tests through v0.2.5, 1,152,618 packets were captured without recurrence of the targeted skb_trim warning.

Version v0.2.5 accounted for 534,494 of those packets across three completed capture tests.

The one-hour v0.2.5 endurance test provided additional runtime evidence consistent with incomplete multi-buffer reconstruction.

The observed accounted lengths follow the established receive buffer geometry:

```text
Accounted length = 1748 + n * 2048
```

Twelve incomplete aggregates were reported and followed by corresponding controlled rejection events.

The capture completed without recorded firmware crashes, unexpected recovery events or recurrence of the targeted skb_trim warning.

These results support continued development and independent technical review of the experimental patch set.

They do not establish complete driver correctness, universal hardware compatibility, comprehensive error-path validation or production readiness.

The internal firmware-side root cause remains unresolved.

Version v0.2.5 remains the endurance-test reference version. Later short regressions and source reconstruction are recorded in [validation](VALIDATION.md) and [reproducibility](REPRODUCIBILITY.md).

---

## 33. Related documentation

- [Firmware compatibility](FIRMWARE_COMPATIBILITY.md)
- [RX architecture](RX_ARCHITECTURE.md)
- [Root cause analysis](ROOT_CAUSE_ANALYSIS.md)
- [Design decisions](DESIGN_DECISIONS.md)
- [Validation methodology and results](VALIDATION.md)
- [Known limitations](KNOWN_LIMITATIONS.md)
- [Build and installation](BUILD_AND_INSTALL.md)
- [Rollback procedure](ROLLBACK.md)

---

## 34. Upstream references

### Linux kernel

- [Linux kernel source repository](https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/)
- [ath10k driver source directory](https://github.com/torvalds/linux/tree/master/drivers/net/wireless/ath/ath10k)
- [Linux socket buffer documentation](https://docs.kernel.org/networking/skbuff.html)

### Linux wireless documentation

- [ath10k driver documentation](https://wireless.docs.kernel.org/en/latest/en/users/drivers/ath10k.html)

### Firmware

- [Upstream linux-firmware repository](https://gitlab.com/kernel-firmware/linux-firmware)
- [Historical linux-firmware snapshot — 20190416](https://kernel.googlesource.com/pub/scm/linux/kernel/git/srini/linux-firmware/+/refs/tags/20190416/)

The exact development baseline is the Debian kernel source package corresponding to kernel 6.12.122+deb13-amd64.

References to current upstream source are provided for general technical context and must not be interpreted as exact source identity with the tested kernel version.

---

*Independent experimental investigation. This project is not an official Qualcomm firmware release or an upstream Linux kernel driver release.*
