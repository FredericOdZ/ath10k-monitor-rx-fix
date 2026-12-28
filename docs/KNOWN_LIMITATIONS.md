# Known limitations

## Hardware and kernel scope

Validation is limited to the tested QCA6174 hw3.2
PCI device and Debian Linux 6.12.122 environment.

Compatibility with other ath10k devices, transports,
firmware versions and kernels is not established.

## Firmware

The historical firmware used for testing is unmodified.

Its security status has not been comprehensively audited.

Firmware-side causes of malformed RX indications
remain unconfirmed.

The patch does not implement missing firmware features.

Regulatory behavior of historical firmware requires
separate verification.

## RX buffer handling

The patch addresses observed nonlinear RX buffers,
incomplete aggregates, fragment accounting and
selected HTT descriptor bounds.

It is not a comprehensive audit of the HTT protocol.

The 64-bit descriptor path and non-monitor paths
have not received equivalent runtime validation.

Zero-length and unexpected descriptor sequences
require additional investigation.

## Memory accounting

The patch corrects selected skb length accounting.

It does not introduce additional truesize adjustments.

Long-term memory accounting remains an open question.

## PPDU state

The effects of discarding incomplete aggregates before
PPDU processing require further investigation.

## Recovery

Selected malformed indications trigger existing
driver recovery mechanisms.

Recovery behavior has not been exhaustively tested
using controlled malformed descriptor injection.

## Capture completeness

Zero tcpdump kernel drops do not establish lossless
radio reception.

Driver-level discards, firmware filtering, unsupported
PHY formats and off-channel traffic are not represented
by that counter.

## Test harness

The public test harness has passed ShellCheck and a
30-second nominal runtime test.

Not all error and interruption paths have been tested. In particular,
failed or incomplete sysfs counter reads and report-generation failures
may not be reliably reflected in the collection exit status. Inspect the
counter records, diagnostics and the capture summary manually; a zero
packet capture is not evidence that monitor RX is functioning.

The harness does not attest the exact identity of
the loaded module binary.

Its journal analysis is based on diagnostic strings.

A successful collection exit status is not a guarantee
that the driver is free of defects.

Journal retention and rate limiting may affect results.

Reports may contain private hardware identifiers.

## Reproducibility

Source reconstruction and independent compilation
have been demonstrated in the reference environment.

Selected executable relocation checks passed.

Complete ELF reproducibility and exhaustive behavioral
equivalence have not been established.

## Deployment

No production-readiness claim is made.

Persistent installation and automated kernel-update
integration remain outside the current release scope.
