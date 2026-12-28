# Build and temporary installation

## Experimental status

This patch is experimental.

Use a dedicated test system with an independent management
connection and a tested recovery procedure.

Do not deploy it directly on production systems.

## Supported reference environment

- Debian 13
- Linux source package: linux-source-6.12
- Source package version: 6.12.122-1
- Kernel: 6.12.122+deb13-amd64
- Architecture: x86-64
- Qualcomm Atheros QCA6174 hw3.2
- PCI transport
- 32-bit HTT RX descriptors

Other environments have not been validated.

## Prerequisites

Install matching kernel headers, kernel sources and
the required build tools.

On the reference Debian system:

```bash
sudo apt-get install \
    build-essential \
    linux-source-6.12=6.12.122-1 \
    linux-headers-$(uname -r) \
    bc bison flex libelf-dev libssl-dev \
    dwarves xz-utils patch
```

The historical package version may no longer be
available from current distribution mirrors.

Verify that the source and headers match the
running kernel before proceeding.

See [SOURCE_PROVENANCE.md](SOURCE_PROVENANCE.md) for source checksums.

## Prepare a clean source tree

Run the following from the root of this repository. Verify the archive before extraction:

```bash
REPO="$PWD"

BUILD="$(mktemp -d)"

printf '%s  %s\n' \
    '94750bb0029a02d6a20f6753ea8de9433c791590dc74546eb9ad030bbd4ed6cd' \
    /usr/src/linux-source-6.12.tar.xz | sha256sum -c -

tar -xf /usr/src/linux-source-6.12.tar.xz \
    -C "$BUILD" \
    linux-source-6.12/drivers/net/wireless/ath

TREE="$BUILD/linux-source-6.12"

DRIVER="$TREE/drivers/net/wireless/ath/ath10k"
```

## Apply the patch

```bash
PATCH="$REPO/patches/linux-6.12.122/ath10k-monitor-rx-fix.patch"

patch --dry-run --fuzz=0 -p1 \
    -d "$TREE" < "$PATCH"

patch --fuzz=0 -p1 \
    -d "$TREE" < "$PATCH"
```

Do not ignore failed hunks or unexpected source differences. Verify both reconstructed files against [SOURCE_PROVENANCE.md](SOURCE_PROVENANCE.md) before compiling.

## Compile

```bash
make -C "/lib/modules/$(uname -r)/build" \
    M="$DRIVER" -j2 modules
```

Expected modules in the reference configuration:

- ath10k_core.ko
- ath10k_pci.ko
- ath10k_usb.ko

## Verify the build

```bash
sudo modinfo "$DRIVER/ath10k_core.ko"
sudo modinfo "$DRIVER/ath10k_pci.ko"

sha256sum "$DRIVER/"*.ko

strings "$DRIVER/ath10k_core.ko" |
    grep -F "monitor rx:"
```

Verify the vermagic against the running kernel and
the distribution-provided modules.

A matching vermagic alone does not establish complete
ABI compatibility.

## Firmware compatibility

The driver patch does not add raw monitor support
to firmware that lacks the required capability.

See FIRMWARE_COMPATIBILITY.md.

Firmware replacement is a separate operation and must
have its own backup and rollback procedure.

## Temporary module loading

WARNING: Unloading ath10k can disconnect every interface
using this driver.

Use an independent wired or console connection.

The following procedure assumes a dedicated PCI test
device, compatible firmware and no active ath10k users.

Replace wlan0 with the actual test interface.

```bash
sudo ip link set wlan0 down

sudo modprobe -r ath10k_pci ath10k_core

sudo modprobe cfg80211
sudo modprobe mac80211
sudo modprobe ath

sudo insmod "$DRIVER/ath10k_core.ko" \
    frame_mode=0 cryptmode=0

sudo insmod "$DRIVER/ath10k_pci.ko"
```

If other transports depend on ath10k_core, module
removal may fail. Do not force module unloading.

Unsigned modules may be rejected by Secure Boot,
lockdown or module-signature enforcement.

Do not disable security controls merely to load
this experimental driver.

## Configure the test interface

Re-identify the interface after loading the modules.

```bash
sudo iw dev

sudo ip link set wlan0 down
sudo iw dev wlan0 set type monitor
```

The public test harness expects the interface to be
in monitor mode and administratively down.

```bash
sudo bash "$REPO/tools/rx-test.sh" wlan0 30 5500
```

Select a frequency permitted by the local regulatory
configuration and supported by the device.

The harness does not modify the regulatory domain.

## Persistent installation

Persistent installation, DKMS integration, automatic
module replacement and initramfs modification are
outside the scope of v0.2.8.

The temporary procedure does not overwrite the
distribution-provided kernel modules.

See ROLLBACK.md before loading experimental modules.
