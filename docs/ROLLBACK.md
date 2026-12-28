# Rollback and recovery

## Scope

This procedure applies to temporary loading of the
experimental ath10k PCI and core modules.

It assumes the distribution-provided modules have
not been overwritten.

## Restore distribution modules

Use an independent management connection.

Stop all captures and bring the affected interfaces down.

```bash
sudo ip link set wlan0 down
sudo modprobe -r ath10k_pci ath10k_core
sudo modprobe ath10k_pci
```

Do not force module removal.

If the experimental modules cannot be unloaded safely,
reboot using the original distribution kernel and
module configuration.

## Restore firmware separately

If firmware was replaced, restoring the original
driver modules does not restore the original firmware.

Restore the exact firmware files backed up before
the experiment, using the original firmware paths.

Verify their checksums.

Reload the driver or reboot as appropriate.

If firmware was included in a modified initramfs,
restore that configuration as well.

## Verify recovery

```bash
lsmod | grep ath10k
sudo dmesg | grep -i ath10k | tail -n 40
sudo iw dev
```

Restore the interface type and network-management
configuration appropriate to the original system.

## Reverse the source patch

In the patched source tree:

```bash
patch --dry-run --fuzz=0 -R -p1 < "$PATCH"
patch --fuzz=0 -R -p1 < "$PATCH"
```

Verify the original source checksums against
SOURCE_PROVENANCE.md.

Reversing a source patch does not modify a module
that is already loaded in the running kernel.
