# Firmware Compatibility

## 1. Purpose

This document describes the firmware compatibility investigation performed on Qualcomm Atheros QCA6174 hardware using the Linux ath10k driver.

The objective was to identify a firmware and driver configuration capable of providing functional raw monitor-mode reception.

## 2. Hardware identification

| Property | Value |
|---|---|
| Chipset | Qualcomm Atheros QCA6174 |
| Hardware revision | hw3.2 |
| PCI device ID | 168c:003e |
| PCI subsystem ID | 168c:3361 |
| Firmware directory | ath10k/QCA6174/hw3.0/ |
| Driver | ath10k_pci |
| HTT descriptor architecture | 32-bit |

The results documented here should not be assumed to apply to every QCA6174 hardware revision or subsystem.

## 3. Firmware compatibility matrix

| Firmware | API | RAW capability | Monitor reception |
|---|---:|---|---|
| WLAN.RM.4.4.1-00309 | 6 | Not advertised | Unsuccessful |
| WLAN.RM.2.0-00180-QCARMSWPZ-1 | 4 | Not advertised | Unsuccessful |
| RM.4.4.1.c2-00057-QCARMSWP-1 | 6 | Advertised | Successful in RAW mode |

The compatibility results are specific to the tested hardware and software environment.

## 4. Original firmware

Firmware identification:

`WLAN.RM.4.4.1-00309`

Reported properties:

- Firmware API: 6
- HTT version: 3.87
- Firmware CRC32: 0793bcf2
- Features: wowlan, ignore-otp, mfp

SHA256:

`04d3bad5efa3f9fbe3ba53fd3e25fa9b0585ed227eea8111303b4e08861f979d`

The installed firmware was compared against the corresponding official linux-firmware file.

The wireless adapter supported managed-mode scanning and advertised monitor-mode capability. However, monitor-mode packet capture consistently returned no packets during the tested configurations.

Attempting to enable RAW mode resulted in the following driver error:

```text
rawmode = 1 requires support from firmware
```

Attempting software cryptography also resulted in a firmware capability error:

```text
cryptmode > 0 requires raw mode support from firmware
```

These observations indicated that monitor-mode capability advertised by the driver was insufficient to establish functional RAW reception with this firmware.

## 5. API 4 fallback

Firmware identification:

`WLAN.RM.2.0-00180-QCARMSWPZ-1`

Reported properties:

- Firmware API: 4
- Firmware CRC32: 75dee6c5
- RAW-mode capability: not advertised

This historical firmware did not restore monitor-mode reception in the tested configuration.

It was therefore rejected as a candidate.

## 6. Selected historical firmware

Firmware identification:

`RM.4.4.1.c2-00057-QCARMSWP-1`

Reported properties:

- Firmware API: 6
- HTT version: 3.56
- Firmware CRC32: e061250a

Advertised features:

- wowlan
- ignore-otp
- no-4addr-pad
- raw-mode

SHA256:

`cff583be465bb47d7e0b965ab17462a9746bbdeba58d13c8af9c8248b028e87e`

Historical source:

https://kernel.googlesource.com/pub/scm/linux/kernel/git/srini/linux-firmware/+/refs/tags/20190416/ath10k/QCA6174/hw3.0/firmware-6.bin?format=TEXT

The source returns the firmware file encoded in Base64.

**The firmware binary was used without modification.**

### Download and integrity verification

The following procedure downloads and verifies the historical firmware without installing it:

```bash
set -e

curl -fL \
  'https://kernel.googlesource.com/pub/scm/linux/kernel/git/srini/linux-firmware/+/refs/tags/20190416/ath10k/QCA6174/hw3.0/firmware-6.bin?format=TEXT' \
  -o firmware-6.bin.base64

base64 -d firmware-6.bin.base64 \
  > firmware-6.bin

printf '%s  %s\n' \
  'cff583be465bb47d7e0b965ab17462a9746bbdeba58d13c8af9c8248b028e87e' \
  'firmware-6.bin' | sha256sum -c -
```

Firmware installation and rollback must be performed separately.

## 7. Board data

The board-2.bin file was retained during the firmware compatibility investigation.

Reported board CRC32:

`d2863f91`

SHA256:

`66e83dde1c9af535df1fcd17c72971a96a263357300e921b358d35a353227d60`

Changing the firmware did not require replacing the tested board data.

Board data should not be copied indiscriminately between hardware variants.

## 8. Required driver configuration

Functional reception was obtained using:

```bash
modprobe ath10k_core frame_mode=0 cryptmode=0
modprobe ath10k_pci
```

These commands assume that the relevant modules are not already loaded and that the required firmware has been installed.

| Parameter | Value | Meaning |
|---|---:|---|
| frame_mode | 0 | RAW frame mode |
| cryptmode | 0 | Hardware cryptography |

The driver reported:

```text
raw 1 hwcrypto 1
```

Using native frame mode with the selected historical firmware did not restore packet capture.

Software cryptography was also tested. It did not eliminate the RX buffer warnings subsequently observed during reception.

Hardware cryptography was therefore retained.

## 9. Observed reception

Successful reception included:

- Beacon frames
- Probe frames
- ACK frames
- RTS and CTS frames
- Block ACK frames
- Protected data frames

Radiotap headers were available through the monitor interface.

Reception was demonstrated in both the 2.4 GHz and 5 GHz bands.

These observations do not establish complete reception of every frame type, modulation or wireless standard.

## 10. Firmware selection decision

**Decision identifier: FW-001.**

The historical c2-00057 firmware was selected because it exposed RAW-mode support and restored functional monitor reception on the tested hardware.

The firmware selection resolved the initial absence of captured packets.

However, subsequent testing exposed RX buffer handling issues within the driver, including skb_trim warnings and incomplete A-MSDU aggregates.

These issues motivated the driver-side patch set described in [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md).

The investigation history is documented in [INVESTIGATION.md](INVESTIGATION.md).

## 11. Regulatory and security limitations

The historical firmware reported a US regulatory domain, despite configuration of the Linux global regulatory domain.

This discrepancy remains unresolved.

Users must comply with applicable local radio regulations and must not interpret this firmware selection as authorization to bypass regulatory restrictions.

The historical firmware has not undergone a security audit.

Its age and unknown internal behavior must be considered before deployment.

Users should retain a verified backup of their original firmware and maintain a reliable rollback procedure.

## 12. Redistribution

This repository does not distribute Qualcomm firmware binaries.

The firmware remains subject to its original licensing and redistribution conditions.

No modification of Qualcomm firmware code is claimed by this project.

## 13. References

- [Linux firmware repository](https://gitlab.com/kernel-firmware/linux-firmware)
- [Historical firmware source — 20190416](https://kernel.googlesource.com/pub/scm/linux/kernel/git/srini/linux-firmware/+/refs/tags/20190416/ath10k/QCA6174/hw3.0/)
- [Linux ath10k driver documentation](https://wireless.docs.kernel.org/en/latest/en/users/drivers/ath10k.html)

---

Part of the ATH10K Monitor RX Fix experimental patch set.
