# Public test harness validation

## Reference test

Date: 2026-12-28

Driver source revision: v0.2.7

Distribution revision: v0.2.8

Kernel: 6.12.122+deb13-amd64

ShellCheck: 0.10.0

Duration: 30 seconds

Frequency: 5500 MHz, HT20

Firmware: RM.4.4.1.c2-00057-QCARMSWP-1

Frame mode: RAW

Hardware cryptography: enabled

## Capture results

| Metric | Result |
|---|---:|
| Captured packets | 2090 |
| Packets received by filter | 2098 |
| Kernel capture drops | 0 |
| Interface RX packet delta | 2099 |
| Interface RX byte delta | 374624 |
| Interface RX errors | 0 |
| Interface RX drops | 0 |
| Interface TX packet delta | 0 |
| Capture exit code | 124 |
| Interface shutdown code | 0 |
| Journal collection code | 0 |
| Collection status | 0 |

## Monitored kernel diagnostics

All nine monitored diagnostic patterns had zero matches.

## Resource observations

- Mean non-idle CPU: 1.33%
- Peak non-idle CPU: 5.00%
- Mean free memory: 2418.5 MiB
- Minimum free memory: 2368.1 MiB
- Interval samples: 6

These measurements describe the whole test system,
not isolated driver resource consumption.

## Harness verification

- Bash syntax check passed.
- ShellCheck reported no findings.
- Journal cursor collection succeeded.
- Promiscuous mode entry and exit were recorded.
- Journal synchronization succeeded.
- Interface counter deltas were generated.
- Report directory permissions were 0700.
- Report file permissions were 0600.
- Reports were owned by root.
- No packet capture files were retained.
- Interface was down after the test.
- Public workspace checksums remained valid.

## Scope

This was a nominal functional test of the public
test harness, not a new driver endurance test.

Raw logs and identifying metadata are not published.

The independently rebuilt v0.2.8 modules were not
separately loaded for this test.
