# Build reproducibility

## Scope

Version v0.2.8 is a source distribution revision
of the experimentally tested v0.2.7 driver.

It introduces no additional driver source changes.

## Reference environment

- Distribution: Debian 13
- Source package: linux-source-6.12
- Source package version: 6.12.122-1
- Kernel: 6.12.122+deb13-amd64
- Architecture: x86-64
- Compiler: GCC 14.2.0 (Debian 14.2.0-19)
- GNU Make: 4.4.1

## Source reconstruction

The cumulative patch was applied to files extracted
from the original Debian kernel source archive.

The patch applied successfully with zero fuzz.

Both modified files were byte-for-byte identical
to the validated v0.2.7 sources:

- drivers/net/wireless/ath/ath10k/core.h
- drivers/net/wireless/ath/ath10k/htt_rx.c

Reverse application restored the original files
byte-for-byte.

## Independent compilation

The following modules were successfully rebuilt:

- ath10k_core
- ath10k_pci
- ath10k_usb

The build used an independently extracted source
tree and the installed Debian kernel headers.

## Binary comparison

All examined executable section contents were
identical between the reference and independent
builds.

All 57 exported symbol interfaces and associated
version CRCs were preserved.

Undefined symbol inventories were identical.

The RX control buffer retained its 32-byte layout.

Complete ELF files were not byte-for-byte identical.

## Relocation analysis

Initial comparisons identified differences in
relocation records and local constant symbols.

Further analysis resolved referenced strings
directly from their ELF sections.

Known build-directory prefixes were normalized
when comparing path-dependent strings.

| Category | Core | PCI | USB | Total |
|---|---:|---:|---:|---:|
| Identical other records | 5641 | 672 | 168 | 6481 |
| Relocated identical strings | 581 | 65 | 0 | 646 |
| Identical string references | 508 | 33 | 12 | 553 |
| Build-path differences | 18 | 0 | 0 | 18 |
| Examined relocations | 6748 | 770 | 180 | 7698 |
| Unresolved checks | 0 | 0 | 0 | 0 |

All selected relocation checks passed.

## Interpretation

The observed executable relocation differences
were explained by string placement and known
build-directory differences.

These results establish source reproducibility
and successful independent compilation within
the tested Debian environment.

They do not establish exhaustive binary or
behavioral equivalence.

Non-string relocation targets were compared
by normalized records rather than recursively
resolving all referenced data.

## Runtime validation

The reference v0.2.7 driver was tested for
300 seconds in raw monitor mode.

- Captured packets: 22416
- Kernel capture drops: 0
- Interface TX packet delta: 0
- Monitored kernel anomalies: 0

The independently rebuilt v0.2.8 modules were
not separately loaded for runtime testing.

The v0.2.7 runtime results therefore remain
the experimental reference for these sources.

## Limitations

- No upstream kernel compatibility claim.
- No exhaustive malformed descriptor testing.
- No proof of lossless radio reception.
- No claim of complete ELF reproducibility.
- No claim of production readiness.

The project remains experimental.
