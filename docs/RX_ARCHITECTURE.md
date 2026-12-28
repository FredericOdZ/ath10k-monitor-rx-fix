# RX Architecture

## 1. Purpose

This document describes the Linux ath10k receive architecture relevant to the ATH10K Monitor RX Fix experimental patch set.

It focuses on:

- Firmware-to-host communication.
- HTT receive indications.
- DMA receive buffers.
- Linux socket buffer representation.
- Monitor-mode fragment reconstruction.
- Aggregate validation.
- RAW frame undecapsulation.
- Delivery to mac80211.
- Error handling and recovery.

The reference implementation is the ath10k driver from the tested Debian Linux 6.12.122 kernel source.

This document describes the relevant processing paths rather than the complete ath10k architecture.

## 2. System architecture

The ath10k driver operates between Qualcomm wireless hardware, its embedded firmware and the Linux wireless networking subsystem.

```mermaid
flowchart TD
    RF["Wireless RF environment"]
    HW["Qualcomm QCA6174 hardware"]
    FW["Embedded Qualcomm firmware"]
    DMA["PCIe and DMA receive buffers"]
    PCI["ath10k_pci"]
    CORE["ath10k_core"]
    HTT["HTT RX processing"]
    MAC["mac80211"]
    MON["Linux monitor interface"]
    USER["Userspace packet capture"]

    RF --> HW
    HW --> FW
    FW --> DMA
    DMA --> PCI
    PCI --> CORE
    CORE --> HTT
    HTT --> MAC
    MAC --> MON
    MON --> USER
```

The firmware controls significant parts of wireless frame reception and processing.

The host driver receives data and metadata from the firmware and translates them into representations expected by the Linux networking subsystem.

The experimental patch set modifies the Linux driver only.

The embedded Qualcomm firmware is not modified.

## 3. Driver components

The relevant source files are located under:

`drivers/net/wireless/ath/ath10k/`

| File | Relevant responsibility |
|---|---|
| core.h | Driver structures and RX buffer control information |
| core.c | Hardware configuration, firmware initialization and recovery |
| pci.c | PCI transport and interrupt-related processing |
| htt.h | HTT protocol structures and RX buffer definitions |
| htt.c | HTT configuration and hardware-specific descriptor operations |
| htt_rx.c | RX indications, reconstruction, validation and delivery |

The experimental functional changes are concentrated in:

- core.h
- htt_rx.c

The PCI module is rebuilt alongside the core module when required to maintain build consistency.

No functional modification to pci.c is introduced by the current patch set.

## 4. Firmware and host communication

HTT stands for Host Target Transport.

The host is the Linux system.

The target is the wireless device and its firmware.

HTT messages communicate information required for transmit and receive processing.

The receive path examined in this project includes firmware indications identifying RX buffers by their physical DMA addresses.

The driver uses these addresses to locate buffers previously made available to the device.

```mermaid
sequenceDiagram
    participant H as Host driver
    participant R as RX ring
    participant F as Firmware
    participant P as RX processing

    H->>R: Allocate and DMA-map RX buffers
    H->>F: Make RX buffers available
    F->>R: Populate receive data
    F->>H: Send HTT RX indication
    H->>R: Locate indicated buffer
    H->>R: Remove buffer from ring
    H->>P: Process received buffer
    H->>R: Replenish RX buffers
```

This diagram is conceptual. Actual synchronization, replenishment and completion processing involve additional implementation details.

## 5. RX ring and buffer ownership

The receive ring contains buffers prepared by the host driver for device reception.

The relevant lifecycle includes:

1. Allocate a socket buffer.
2. Prepare the receive descriptor area.
3. Map the buffer for DMA.
4. Record the DMA address.
5. Register the buffer in the RX ring and lookup structures.
6. Receive an HTT indication referencing the buffer.
7. Remove the buffer from the lookup structures.
8. Unmap the DMA mapping.
9. Process, queue or release the buffer.

Once a buffer has been removed from the RX ring, its ownership must remain explicit.

A buffer must eventually be transferred to another valid owner or released.

Failure paths must account for both the current buffer and any buffers already queued or attached to it.

RX-005 addresses a potential ownership gap identified during monitor-mode reconstruction failure.

## 6. Hardware-specific RX descriptors

ath10k supports multiple hardware families and descriptor formats.

The tested QCA6174 configuration uses:

| Property | Value |
|---|---|
| Hardware revision | hw3.2 |
| target_64bit | false |
| RX descriptor operations | qca988x_rx_desc_ops |
| RX descriptor structure | htt_rx_desc_v1 |
| RX descriptor size | 300 bytes |
| HTT RX buffer size | 2048 bytes |

The descriptor size was confirmed through compiled structure inspection.

The initial RX payload capacity is calculated by subtracting the hardware-specific descriptor size from HTT_RX_BUF_SIZE.

For the tested configuration:

```text
2048 - 300 = 1748 bytes
```

Conceptual layout:

```text
Initial RX buffer: 2048 bytes

+----------------------+-----------------------------+
| RX descriptor        | Initial payload capacity    |
| 300 bytes            | 1748 bytes                  |
+----------------------+-----------------------------+
```

The descriptor contains information used by subsequent receive processing.

Continuation buffers may carry additional payload data.

The values documented here must not be generalized to other ath10k hardware without checking its descriptor operations and buffer configuration.

## 7. HTT in-order RX indications

The relevant message type is:

`HTT_T2H_MSG_TYPE_RX_IN_ORD_PADDR_IND`

The message is queued for subsequent completion processing.

The targeted processing function is:

`ath10k_htt_rx_in_ord_ind()`

The indication includes information such as:

- Peer identifier.
- Virtual device identifier.
- MSDU count.
- Receive flags.
- RX buffer descriptors.

The 32-bit descriptor representation contains:

| Field | Type | Size |
|---|---|---:|
| paddr | __le32 | 4 bytes |
| msdu_len | __le16 | 2 bytes |
| fw_desc | u8 | 1 byte |
| reserved | u8 | 1 byte |

Total packed descriptor size: 8 bytes.

The corresponding 64-bit descriptor uses a 64-bit physical address and has a packed size of 12 bytes.

The 32-bit and 64-bit paths must therefore be reviewed separately.

The field named reserved is used by the examined monitor reconstruction implementation to determine fragment termination.

Its complete firmware-side semantics have not been independently established.

## 8. Receive completion processing

The relevant receive completion path includes:

```mermaid
flowchart TD
    A["ath10k_pci_napi_poll"]
    B["ath10k_htt_txrx_compl_task"]
    C["Dequeue in-order RX indication"]
    D["ath10k_htt_rx_in_ord_ind"]
    E{"Target address format"}
    F["ath10k_htt_rx_pop_paddr32_list"]
    G["ath10k_htt_rx_pop_paddr64_list"]
    H["Extract and process aggregates"]

    A --> B
    B --> C
    C --> D
    D --> E
    E -->|32-bit| F
    E -->|64-bit| G
    F --> H
    G --> H
```

The experimental patch set primarily targets the 32-bit monitor RX branch.

Some header validation changes affect shared processing paths.

The 64-bit path has not received equivalent comprehensive validation.

## 9. Linux socket buffers

Linux represents network packets using the sk_buff structure, commonly referred to as an skb.

An skb contains metadata describing packet data, memory ownership and relationships with other buffers.

Relevant fields include:

| Field | Purpose |
|---|---|
| head | Beginning of the allocated head buffer |
| data | Beginning of currently accessible linear packet data |
| tail | End of linear packet data |
| end | End of the allocated head data area |
| len | Total logical packet data length |
| data_len | Length of non-linear packet data |
| truesize | Memory-accounting value |
| cb | Control area available to the current owning subsystem |

The control area is reused by different networking subsystems.

Its interpretation depends on the current owner and processing stage.

### Linear socket buffer

```text
head       data                     tail        end
  |          |                        |           |
  v          v                        v           v
  +----------+------------------------+-----------+
  | Headroom | Linear packet data     | Tailroom  |
  +----------+------------------------+-----------+

len      = linear packet length
data_len = 0
```

### Non-linear socket buffer

```text
Parent skb

+--------------------------------+
| Linear packet data             |
+--------------------------------+
              |
              | skb_shared_info.frag_list
              v
       +-------------+
       | Fragment 1  |
       +-------------+
              |
              v
       +-------------+
       | Fragment 2  |
       +-------------+
              |
              v
             NULL
```

For the fragment-list representation examined here:

```text
len = linear data length + non-linear data length

data_len = sum of attached non-linear data lengths

skb_headlen(skb) = len - data_len
```

Linux also supports page-backed fragments and other non-linear representations.

The diagram above specifically illustrates the fragment-list mechanism relevant to the examined monitor reconstruction path.

## 10. Monitor-mode fragment reconstruction

The targeted reconstruction function is:

`ath10k_htt_rx_handle_amsdu_mon_32()`

Its responsibilities include:

1. Read the announced receive length.
2. Prepare the initial RX buffer.
3. Remove the descriptor from the accessible packet data.
4. Account for the initial payload.
5. Determine whether continuation fragments are indicated.
6. Locate additional RX buffers.
7. Attach continuation buffers to the parent skb.
8. Update the remaining announced length.
9. Return the reconstructed buffer to the caller.

```mermaid
flowchart TD
    A["Initial RX buffer"]
    B["Read announced length"]
    C["Prepare initial payload"]
    D{"Last fragment?"}
    E{"Remaining length is zero?"}
    F["Return reconstructed buffer"]
    G["Incomplete aggregate"]
    H["Read next descriptor"]
    I["Locate continuation buffer"]
    J["Attach fragment"]
    K["Update remaining length"]

    A --> B
    B --> C
    C --> D
    D -->|Yes| E
    E -->|Yes| F
    E -->|No| G
    D -->|No| H
    H --> I
    I --> J
    J --> K
    K --> D
```

This is a simplified representation of the reconstruction logic.

The original implementation could report an incomplete aggregate while still returning success.

The experimental patch set introduces additional validity tracking and rejection.

## 11. Announced length versus attached data

The firmware-provided aggregate length describes the expected amount of receive data.

It must not be confused with the amount of data actually attached to a socket buffer.

Consider an illustrative aggregate:

```text
Announced total length:       5000 bytes
Initial payload:              1748 bytes
Expected continuation data:   3252 bytes
```

Suppose only one continuation buffer containing 2048 bytes is attached.

The actual attached data is:

```text
Linear data:                  1748 bytes
Attached non-linear data:     2048 bytes
Actual represented data:      3796 bytes
Missing announced data:       1204 bytes
```

The parent skb must describe the data that actually exists.

It must not represent the missing 1204 bytes as attached non-linear data.

```mermaid
flowchart TD
    A["Announced length: 5000"]
    B["Initial payload: 1748"]
    C["Expected continuation: 3252"]
    D["Attached continuation: 2048"]
    E["Missing data: 1204"]
    F["Actual skb len: 3796"]
    G["Actual skb data_len: 2048"]
    H["Mark aggregate invalid"]

    A --> B
    A --> C
    C --> D
    C --> E
    B --> F
    D --> F
    D --> G
    E --> H
```

These numerical values are illustrative rather than a recorded experimental event.

RX-004 changes the targeted reconstruction path to account for attached fragment lengths incrementally.

RX-002 and RX-003 provide the mechanism for marking and rejecting inconsistent aggregates.

## 12. RX buffer control information

The driver uses an internal structure stored in skb->cb:

`struct ath10k_skb_rxcb`

Relevant fields include:

- DMA address.
- Hash-list node.
- Endpoint identifier.

RX-002 introduces:

```c
bool rx_invalid;
```

The flag is initialized during RX buffer allocation.

It is set when selected inconsistencies are detected during reconstruction.

The compiled structure remained 32 bytes in the tested environment.

The additional flag occupied previously unused padding.

The flag must remain valid only while the control area is owned and interpreted by ath10k.

Before delivery to mac80211, the control area is reused for wireless RX status information.

The internal validity marker must not be accessed after that transition.

## 13. Aggregate extraction and validation

The receive processing path collects buffers and extracts aggregates using:

`ath10k_htt_rx_extract_amsdu()`

The extraction function examines descriptor information to determine aggregate boundaries.

After successful extraction, the experimental RX-003 validation checks the internal invalidity markers before normal processing.

```mermaid
flowchart TD
    A["Reconstructed RX buffer list"]
    B["Extract aggregate"]
    C{"Extraction successful?"}
    D["Existing extraction error handling"]
    E{"Targeted monitor RX path?"}
    F{"Any invalid member?"}
    G["Release aggregate"]
    H["Normal PPDU processing"]
    I["RX filtering"]
    J["MPDU processing"]

    A --> B
    B --> C
    C -->|No| D
    C -->|Yes| E
    E -->|No| H
    E -->|Yes| F
    F -->|Yes| G
    F -->|No| H
    H --> I
    I --> J
```

Rejecting an aggregate prevents its normal downstream processing.

However, rejection before PPDU processing may affect state tracking.

This remains an open validation item.

## 14. PPDU, MPDU, MSDU and A-MSDU

These terms describe different layers of wireless data representation.

| Term | Meaning |
|---|---|
| PPDU | Physical Layer Protocol Data Unit |
| MPDU | MAC Protocol Data Unit |
| MSDU | MAC Service Data Unit |
| A-MSDU | Aggregated MAC Service Data Unit |
| A-MPDU | Aggregated MAC Protocol Data Unit |

A simplified aggregation relationship is:

```text
PPDU
  |
  +-- One MPDU or an A-MPDU
         |
         +-- MPDU
         |     |
         |     +-- MSDU or A-MSDU
         |
         +-- Additional MPDUs, when aggregated
```

An A-MSDU contains multiple MSDU subframes within an MPDU.

An A-MPDU contains multiple MPDUs.

These protocol-level aggregation concepts must be distinguished from the fragmentation of data across host DMA buffers.

A single logical receive unit may require multiple host buffers without representing multiple independent wireless frames.

## 15. RAW undecapsulation

The driver supports multiple receive encapsulation formats.

The relevant RAW processing function is:

`ath10k_htt_rx_h_undecap_raw()`

It is reached through:

`ath10k_htt_rx_h_undecap()`

The RAW processing path performs operations that may include:

- Inspecting receive descriptor flags.
- Removing the frame check sequence.
- Reconstructing header information.
- Processing cryptographic metadata.
- Adjusting packet headers and lengths.

The warning investigated in this project was associated with:

```c
skb_trim(msdu, msdu->len - FCS_LEN);
```

FCS_LEN is four bytes.

The observed warning was consistent with a non-linear skb reaching a trim operation expecting linear data.

## 16. Defensive linearization

RX-001 introduces defensive linearization before undecapsulation in:

`ath10k_htt_rx_h_mpdu()`

```mermaid
flowchart TD
    A["MSDU entering undecapsulation"]
    B{"Non-linear skb?"}
    C["skb_linearize"]
    D{"Linearization successful?"}
    E["Unlink and release MSDU"]
    F["Continue undecapsulation"]

    A --> B
    B -->|No| F
    B -->|Yes| C
    C --> D
    D -->|Yes| F
    D -->|No| E
```

Linearization converts non-linear packet data into a linear representation.

It may require additional memory allocation and data copying.

Its correctness depends on the existing skb metadata accurately describing the underlying data.

This is why RX-004 complements RX-001.

The current implementation places the linearization check before the generic undecapsulation call, rather than restricting it exclusively to the RAW monitor branch.

Its impact on other receive configurations requires review.

## 17. Descriptor and header validation

Firmware-provided messages must contain sufficient accessible data before the driver interprets their structures.

RX-006 introduces descriptor boundary checks in the targeted 32-bit receive path.

RX-007 introduces minimum header validation.

RX-008 marks aggregates invalid when additional fragments are encountered after the announced remaining length reaches zero.

The intended processing sequence is:

```mermaid
flowchart TD
    A["HTT message"]
    B{"Generic header accessible?"}
    C["Reject message"]
    D{"RX indication header valid?"}
    E["Request recovery"]
    F["Calculate available descriptor boundary"]
    G{"Descriptor accessible?"}
    H["Reconstruction error handling"]
    I["Process descriptor"]
    J{"Additional fragment required?"}

    A --> B
    B -->|No| C
    B -->|Yes| D
    D -->|No| E
    D -->|Yes| F
    F --> G
    G -->|No| H
    G -->|Yes| I
    I --> J
    J -->|Yes| G
    J -->|No| K["Continue RX processing"]
```

This diagram describes the defensive intent rather than every exact branch of the implementation.

The available message length constrains descriptor access.

It does not independently establish that all firmware-provided descriptor values are semantically correct.

## 18. Error handling and recovery

Two different classes of failure are distinguished.

### Invalid aggregate with known ownership

When the relevant buffers have been reconstructed and an aggregate is marked invalid, the aggregate can be released without normal downstream processing.

This is the RX-003 rejection mechanism.

### Structural RX processing failure

When descriptor traversal or receive-ring consistency cannot be established, continuing normal processing may be unsafe.

The existing driver recovery strategy includes:

```c
htt->rx_confused = true;
ath10k_core_start_recovery(ar);
return -EIO;
```

RX-009 extends this strategy to selected malformed 32-bit indications.

Other structural validation failures introduced by the patch set also use existing recovery mechanisms.

Recovery is not equivalent to dropping a single packet.

It may interrupt device operation and requires separate validation.

## 19. Delivery to mac80211

After successful receive processing, the driver prepares wireless RX status information and queues buffers for delivery to mac80211.

mac80211 provides the Linux wireless networking integration required for monitor interfaces and other wireless operating modes.

Userspace capture applications can receive frames exposed through the monitor interface.

Radiotap metadata may accompany these frames.

```mermaid
flowchart LR
    A["ath10k RX processing"]
    B["RX status metadata"]
    C["mac80211"]
    D["Monitor interface"]
    E["libpcap"]
    F["tcpdump or Wireshark"]

    A --> B
    B --> C
    C --> D
    D --> E
    E --> F
```

Packet capture statistics describe packets reaching the relevant capture subsystem.

They do not measure every frame transmitted over the air.

## 20. Complete conceptual RX path

```mermaid
flowchart TD
    A["Firmware HTT indication"]
    B["Generic HTT header validation - RX-007"]
    C["RX indication validation - RX-007"]
    D["Descriptor traversal - RX-006"]
    E["RX buffer lookup and ownership"]
    F["Monitor fragment reconstruction - RX-004"]
    G["Incomplete or excess fragment marking - RX-002 and RX-008"]
    H["Aggregate extraction"]
    I{"Invalid aggregate? - RX-003"}
    J["Release aggregate"]
    K["PPDU processing and filtering"]
    L["MPDU processing"]
    M["Defensive linearization - RX-001"]
    N["Undecapsulation"]
    O["RX status and delivery"]
    P["mac80211"]
    Q["Monitor interface"]
    R["Failure cleanup - RX-005"]
    S["Recovery handling - RX-009"]

    A --> B
    B --> C
    C --> D
    D --> E
    E --> F
    F --> G
    G --> H
    H --> I
    I -->|Yes| J
    I -->|No| K
    K --> L
    L --> M
    M --> N
    N --> O
    O --> P
    P --> Q
    D -.->|Structural failure| S
    F -.->|Reconstruction failure| R
    R -.-> S
    C -.->|Selected malformed indications| S
```

This diagram combines the principal processing stages and experimental modifications.

It is not a complete call graph and does not represent every hardware-specific or offload branch.

## 21. Modification locations

| ID | Processing stage | Source location |
|---|---|---|
| RX-001 | Pre-undecapsulation linearization | ath10k_htt_rx_h_mpdu |
| RX-002 | Internal validity tracking | RX control structure, allocation and reconstruction |
| RX-003 | Aggregate rejection | ath10k_htt_rx_in_ord_ind |
| RX-004 | Fragment length accounting | ath10k_htt_rx_handle_amsdu_mon_32 |
| RX-005 | Reconstruction failure cleanup | ath10k_htt_rx_pop_paddr32_list |
| RX-006 | Descriptor boundary validation | 32-bit descriptor traversal and indication processing |
| RX-007 | Header validation | Generic HTT and in-order indication handling |
| RX-008 | Excess fragment detection | ath10k_htt_rx_handle_amsdu_mon_32 |
| RX-009 | Selected structural error recovery | ath10k_htt_rx_in_ord_ind |

## 22. Architectural invariants

The experimental patch set is intended to preserve the following invariants:

- RX buffers have identifiable owners.
- Released buffers are not subsequently accessed.
- Descriptor traversal remains within calculated message boundaries.
- skb length metadata describes attached data.
- Fragment lists terminate correctly.
- Invalid aggregates do not enter normal processing through the targeted rejection path.
- Linearization occurs before the targeted undecapsulation operations.
- Structural errors do not silently propagate through an inconsistent RX state.
- Internal control metadata is not accessed after ownership semantics change.

These are design objectives.

Their inclusion in this document does not establish that every invariant has been formally verified.

## 23. Remaining architectural questions

Further investigation is required in the following areas:

- Exact firmware-side continuation descriptor semantics.
- Relationship between logical MSDU counts and physical descriptors.
- Minimum valid RAW frame lengths.
- PPDU state after controlled aggregate rejection.
- Socket buffer truesize accounting.
- Allocation-failure behavior.
- Recovery-path reliability.
- Shared header validation across HTT message types.
- Compatibility with non-monitor receive paths.
- Equivalent validation of the 64-bit descriptor path.

## 24. Related documentation

- [Project overview](../README.md)
- [Firmware compatibility](FIRMWARE_COMPATIBILITY.md)
- [Investigation history](INVESTIGATION.md)
- [Design decisions](DESIGN_DECISIONS.md)
- [Root cause analysis](ROOT_CAUSE_ANALYSIS.md)

## 25. Upstream references

- [Linux kernel source repository](https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/)
- [Linux ath10k documentation](https://wireless.docs.kernel.org/en/latest/en/users/drivers/ath10k.html)
- [Linux socket buffer documentation](https://docs.kernel.org/networking/skbuff.html)

---

Part of the ATH10K Monitor RX Fix experimental patch set.
