# Changelog

## v0.3.0 - RX health observability (experimental)

- Add 24 per-device atomic diagnostic counters and schema version 1.
- Expose read-only statistics through generic debugfs independently of ath10k and cfg80211 debugfs options.
- Preserve the existing RX correction logic; rebuild all related modules because the internal ABI changes.
- Five-minute nominal capture: 6,658 packets, 9,295 processed MSDUs, 61 concurrent telemetry samples.
- PCI detach/reattach test: old diagnostic path removed, old file descriptor read rejected with EIO, counters recreated and reset.
- Post-reattach 30-second capture: 910 packets, zero reported capture drops and TX packets.
- Incremental source patch reconstructed and reversed exactly against the archived v0.2.7 source reference.
- Malformed-input, fragmentation and recovery branches remain unexercised in these nominal v0.3.0 tests.
- No firmware modification, persistent installation, or independent v0.3.0 compilation claim.

## v0.2.8 - Source distribution preparation

- Cumulative source patch against Debian Linux 6.12.122.
- Exact forward and reverse source reconstruction.
- Independent compilation of three ath10k modules.
- Analysis of 7698 executable relocations.
- Zero unresolved selected relocation checks.
- Standalone public RX test harness.
- Build, rollback and licensing documentation.
- No additional driver source changes from v0.2.7.
- Public harness validated for nominal collection; error-path limitations documented.

## v0.2.7 - Neutral project naming

- Neutral internal helper and diagnostic names.
- Five-minute regression test completed.

## v0.2.6 - Source documentation

- Stable technical change identifiers.
- Inline rationale and scope annotations.
- No intentional executable code changes.
- Comparative compilation and regression testing.

## v0.2.5 - Consolidated RX corrections

- Consolidated intermediate RX corrections.
- One-hour endurance test completed.
- 469281 packets captured during endurance testing.
- Twelve incomplete aggregate diagnostics and
  twelve corresponding controlled-discard diagnostics.
- No observed skb_trim warning or firmware crash.

## v0.2.2c

- Recovery handling for selected short HTT indications.

## v0.2.2b

- Selected HTT header and descriptor bounds checks.
- Additional malformed fragment detection.

## v0.2.2a

- Fragment length accounting corrections.
- Error-path buffer cleanup.

## v0.2.1

- Incomplete aggregate identification.
- Controlled discard before further RX processing.

## v0.1

- Linearization of nonlinear RX buffers before undecap.
- Initial experimental regression and endurance testing.
