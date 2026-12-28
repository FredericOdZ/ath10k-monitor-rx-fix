# Experimental Validation

## 1. Purpose

This document records the validation methodology and experimental results of the ATH10K Monitor RX Fix patch set.

The primary objectives are to evaluate:

- Functional RAW monitor-mode reception.
- Driver stability during sustained reception.
- Recurrence of previously observed kernel warnings.
- Detection and rejection of incomplete aggregates.
- Receive buffer handling.
- Resource consumption.
- Unexpected driver recovery or firmware crashes.

This document distinguishes successful runtime observations from comprehensive verification of driver correctness.

## 2. Reference test environment

| Component | Configuration |
|---|---|
| Wireless chipset | Qualcomm Atheros QCA6174 |
| Hardware revision | hw3.2 |
| PCI device ID | 168c:003e |
| PCI subsystem ID | 168c:3361 |
| Operating system | Debian 13 |
| Kernel | 6.12.122+deb13-amd64 |
| Kernel package version | 6.12.122-1 |
| CPU architecture | x86-64 |
| Test environment | Virtual machine with PCI passthrough |
| Allocated virtual CPUs | 2 |
| Allocated memory | 4096 MiB |
| Driver | ath10k_pci |
| Firmware | RM.4.4.1.c2-00057-QCARMSWP-1 |
| Firmware API | 6 |
| HTT version | 3.56 |
| HTT descriptor architecture | 32-bit |
| frame_mode | 0 |
| cryptmode | 0 |

The test environment was not a controlled RF laboratory.

Wireless traffic originated from the surrounding radio environment.

## 3. Firmware identification

The selected historical firmware has the following SHA256 digest:

```text
cff583be465bb47d7e0b965ab17462a9746bbdeba58d13c8af9c8248b028e87e
```

The firmware binary was not modified.

Firmware selection and compatibility are documented in [FIRMWARE_COMPATIBILITY.md](FIRMWARE_COMPATIBILITY.md).

## 4. Build validation

Experimental modules were compiled against headers matching the running kernel.

Build validation included:

- Successful kernel module compilation.
- Kernel version magic inspection.
- Module dependency inspection.
- SHA256 generation.
- Comparison of exported symbol version information.
- Temporary loading of experimental modules.
- Verification of firmware initialization.
- Verification of RAW frame mode.
- Verification of hardware cryptography configuration.

The tested module version magic was:

```text
6.12.122+deb13-amd64 SMP preempt mod_unload modversions
```

Successful compilation and matching version magic do not establish complete ABI or runtime compatibility.

The experimental modules must not be reused indiscriminately with other kernel versions.

## 5. Capture configuration

The principal validation captures used the following configuration:

| Parameter | Value |
|---|---|
| Interface type | Monitor |
| Monitor flags | otherbss, control |
| Frequency | 5500 MHz |
| Channel | 100 |
| Channel width | HT20 |
| Capture application | tcpdump |
| Snapshot length | 256 bytes |
| Capture destination | /dev/null |
| Intended operation | Passive reception |

Reception was also demonstrated in the 2.4 GHz band during the initial firmware investigation.

The reported endurance tests focus on the 5 GHz configuration.

No packet capture files were retained during these validation sessions.

## 6. Validation methodology

The validation process consists of the following stages.

### Stage 1 — Pre-test verification

Record:

- Running kernel version.
- Loaded driver configuration.
- Firmware identification.
- Wireless interface configuration.
- Regulatory information.
- Initial interface statistics.
- Initial system memory information.

### Stage 2 — Monitor configuration

Configure the selected wireless interface for monitor operation.

Enable the required monitor flags.

Select the test frequency and channel width.

The test interface must be dedicated to the experiment.

### Stage 3 — Timed capture

Run a packet capture for a defined duration.

Discard captured packet data rather than storing packet payloads.

Collect system resource measurements during the capture.

### Stage 4 — Interface shutdown

Stop the capture process.

Bring the test interface down.

Record final interface statistics.

### Stage 5 — Kernel log analysis

Inspect kernel messages corresponding to the test interval.

Identify relevant warnings, recovery events and firmware failures.

### Stage 6 — Result preservation

Preserve the test configuration, capture counters, resource measurements and relevant kernel diagnostics.

Public reports must exclude identifying network information.

## 7. Automated validation harness

The validation harness introduced in v0.2.5 implements the TEST-001 design decision.

Its responsibilities include:

- Configuring the monitor interface.
- Checking the requested driver parameters.
- Recording capture start and end times.
- Running a bounded packet capture.
- Sampling CPU and memory usage.
- Recording interface statistics.
- Collecting kernel messages.
- Counting monitored anomaly patterns.
- Attempting automatic interface shutdown.
- Generating a test report.

A generic version of the harness is intended for publication under the tools directory.

### Harness limitations

The current harness verifies selected driver parameters but does not independently prove the identity of the loaded experimental binary.

The version identifier supplied to the harness is therefore a declared test label.

Cleanup cannot be guaranteed after a kernel crash, power failure or uncatchable process termination.

Kernel log collection is limited by the selected time interval and timestamp resolution.

## 8. Monitored anomalies

The validation procedure monitors the following categories.

| Category | Significance |
|---|---|
| invalid amsdu len | Inconsistent receive aggregate length |
| Incomplete aggregate rejection | Activation of the RX-003 rejection mechanism |
| skb_trim | Recurrence of the original buffer warning |
| WARNING | Kernel warning |
| Recovery | Driver recovery activity |
| Firmware crash | Firmware failure |
| BUG | Potential critical kernel failure |
| Interface shutdown failure | Validation cleanup failure |

An incomplete aggregate warning is not automatically equivalent to a failed test.

Its significance depends on whether the aggregate is handled correctly and whether normal operation continues.

A controlled rejection event demonstrates activation of a defensive path, but it does not prove complete correctness of that path.

## 9. Interpretation of capture counters

tcpdump reports counters including:

- Packets captured.
- Packets received by filter.
- Packets dropped by kernel.

These counters describe the capture subsystem and must be interpreted according to its implementation.

Zero reported kernel capture drops does not establish:

- Complete reception of all over-the-air traffic.
- Absence of hardware-level losses.
- Absence of firmware-level losses.
- Absence of driver-level packet rejection.
- Complete decoding of every wireless transmission.

Interface RX counters may differ from userspace capture counters.

The counters describe different processing stages and may cover slightly different time intervals.

They must not be treated as directly interchangeable.

## 10. Baseline validation

### Original firmware

The original API 6 firmware did not provide functional monitor reception under the tested configurations.

The initial absence of captured packets was reproduced across multiple kernel versions.

### Historical firmware with unmodified driver

After RAW monitor reception was restored, the following five-minute tests were performed using the unmodified driver.

| Configuration | Duration | Captured packets | Kernel capture drops | skb_trim warnings |
|---|---:|---:|---:|---:|
| RAW, hardware cryptography | 300 s | 11,479 | 0 | 2 |
| RAW, software cryptography | 300 s | 25,127 | 0 | 5 |

The targeted skb_trim warning was observed under both cryptography configurations.

These tests established the runtime baseline motivating RX-001.

## 11. Version v0.1 validation

### Introduced change

- RX-001: Defensive RX buffer linearization.

### Five-minute test

| Metric | Result |
|---|---:|
| Duration | 300 s |
| Captured packets | 29,488 |
| Packets received by filter | 29,549 |
| Kernel capture drops | 0 |
| skb_trim warnings | 0 |

### One-hour test

| Metric | Result |
|---|---:|
| Duration | 3600 s |
| Captured packets | 255,639 |
| Packets received by filter | 255,642 |
| Kernel capture drops | 0 |
| skb_trim warnings | 0 |
| Incomplete aggregate warnings during capture | 3 |

An additional incomplete aggregate warning was recorded after the capture interval while the interface remained active.

### Assessment

The targeted skb_trim warning did not recur during the reported tests.

Incomplete aggregate warnings remained present.

The results motivated further investigation of monitor-mode aggregate reconstruction.

## 12. Version v0.2.1 validation

### Introduced changes

- RX-002: Internal invalidity marker.
- RX-003: Controlled rejection of invalid aggregates.

### Five-minute test

| Metric | Result |
|---|---:|
| Duration | 300 s |
| Captured packets | 45,242 |
| Packets received by filter | 45,270 |
| Kernel capture drops | 0 |
| skb_trim warnings | 0 |
| Incomplete aggregate warnings | 0 |
| Controlled aggregate rejections | 0 |

### One-hour test

| Metric | Result |
|---|---:|
| Duration | 3600 s |
| Captured packets | 287,755 |
| Packets received by filter | 287,812 |
| Kernel capture drops | 0 |
| skb_trim warnings | 0 |
| Incomplete aggregate warnings during capture | 3 |
| Controlled aggregate rejections during capture | 3 |
| Recorded firmware crashes | 0 |
| Recorded recovery events | 0 |

### Extended observation after capture

The monitor interface remained active after the one-hour capture.

The extended observation recorded:

| Event | During capture | After capture | Total |
|---|---:|---:|---:|
| Incomplete aggregate warnings | 3 | 21 | 24 |
| Corresponding rejection events | 3 | 21 | 24 |

These additional events must not be included in the one-hour capture statistics.

They nevertheless provide evidence that the targeted aggregate rejection path was exercised repeatedly.

### Resource measurements

| Metric | Result |
|---|---:|
| Sampling interval | 10 s |
| Measurement samples | 360 |
| Mean non-idle CPU usage | 0.24% |
| Maximum non-idle CPU usage | 1.00% |
| Mean free memory | 3269.5 MiB |
| Minimum free memory | 3262.0 MiB |

CPU and memory measurements describe the complete test virtual machine.

They do not isolate driver-specific resource consumption.

### Assessment

The targeted incomplete aggregate warnings were accompanied by corresponding controlled rejection events.

No recurrence of the targeted skb_trim warning was observed.

The test did not establish comprehensive correctness of the aggregate rejection path.

## 13. Intermediate development versions

The following intermediate versions introduced additional defensive changes.

| Version | Changes |
|---|---|
| v0.2.2a | RX-004, RX-005 |
| v0.2.2b | RX-006, RX-007, RX-008 |
| v0.2.2c | RX-009 |

These changes were subsequently consolidated into v0.2.5.

They were developed through source inspection and incremental build verification.

No separate endurance results are claimed for each intermediate version.

## 14. Version v0.2.5 validation

### Consolidated changes

Version v0.2.5 includes RX-001 through RX-009.

The existing truesize behavior is retained under MEM-001.

The automated validation harness implements TEST-001.

### Module identification

The following SHA256 digests identify the archived experimental build.

| Module | SHA256 |
|---|---|
| ath10k_core.ko | 5f4082d27f094b0eede1aa5a58ddf5f69970eadeefaf6bbead1dcf44725d6bab |
| ath10k_pci.ko | 41fb413294fb9b29aca51b6e8fd14444c1e8e55a04b719d551c0853ee7dbc464 |
| ath10k_usb.ko | 00dfa64f9105d5a409ce6b720cb1c1ae0061b0726f1948f101c758871409a022 |

These digests identify the archived build artifacts only.

They are not expected to match independently compiled modules in different build environments.

The USB module was compiled but was not used for the PCI-based runtime validation.

### Thirty-second smoke test

| Metric | Result |
|---|---:|
| Duration | 30 s |
| Captured packets | 2,486 |
| Packets received by filter | 2,510 |
| Kernel capture drops | 0 |
| skb_trim warnings | 0 |
| Incomplete aggregate warnings | 0 |
| Controlled aggregate rejections | 0 |
| Recorded recovery events | 0 |
| Recorded firmware crashes | 0 |
| Mean non-idle CPU usage | 0.17% |
| Maximum non-idle CPU usage | 1.00% |
| Mean free memory | 3160.5 MiB |
| Minimum free memory | 3159.2 MiB |
| Interface TX packets | 0 |
| Automatic interface shutdown | Successful |

### Five-minute test

| Metric | Result |
|---|---:|
| Duration | 300 s |
| Captured packets | 62,727 |
| Packets received by filter | 62,801 |
| Kernel capture drops | 0 |
| skb_trim warnings | 0 |
| Incomplete aggregate warnings | 0 |
| Controlled aggregate rejections | 0 |
| Recorded recovery events | 0 |
| Recorded firmware crashes | 0 |
| Mean non-idle CPU usage | 0.27% |
| Maximum non-idle CPU usage | 1.00% |
| Mean free memory | 3168.6 MiB |
| Minimum free memory | 3158.3 MiB |
| Interface TX packets | 0 |
| Automatic interface shutdown | Successful |

### Endurance testing

The one-hour v0.2.5 endurance test is pending result verification.

No endurance result is claimed until the corresponding report has been reviewed.

### Assessment

The initial v0.2.5 tests demonstrated functional reception and successful automated test completion.

No monitored kernel anomalies were recorded during the reported capture intervals.

Because no incomplete aggregates were observed during these initial tests, the modified rejection path was not demonstrated by those particular captures.

Dedicated error-path validation remains necessary.

## 15. Consolidated capture results

| Version | Duration | Captured packets | Kernel capture drops | skb_trim warnings |
|---|---:|---:|---:|---:|
| Unmodified driver, HW crypto | 300 s | 11,479 | 0 | 2 |
| Unmodified driver, SW crypto | 300 s | 25,127 | 0 | 5 |
| v0.1 | 300 s | 29,488 | 0 | 0 |
| v0.1 | 3600 s | 255,639 | 0 | 0 |
| v0.2.1 | 300 s | 45,242 | 0 | 0 |
| v0.2.1 | 3600 s | 287,755 | 0 | 0 |
| v0.2.5 | 30 s | 2,486 | 0 | 0 |
| v0.2.5 | 300 s | 62,727 | 0 | 0 |

These results must not be interpreted as comparative throughput benchmarks.

The wireless traffic conditions were uncontrolled.

Higher captured packet counts do not independently establish improved driver performance or reception sensitivity.

## 16. Resource measurement methodology

The automated validation harness samples system resource usage using vmstat.

The initial vmstat sample is excluded because it may represent statistics accumulated since system startup rather than the defined measurement interval.

Non-idle CPU usage is calculated as:

```text
Non-idle CPU percentage = 100 - idle percentage
```

This metric may include CPU execution, I/O wait and other non-idle states depending on the reported fields.

Free memory is converted from KiB to MiB.

Free memory must not be confused with total available memory or driver-specific memory consumption.

The measurements are intended to identify obvious resource anomalies rather than provide a comprehensive performance profile.

## 17. Validation criteria

The following criteria are used to assess ordinary capture tests.

| Criterion | Expected result |
|---|---|
| Firmware initialization | Successful |
| Monitor interface configuration | Successful |
| Packet reception | Functional |
| Timed capture | Completes as expected |
| Original skb_trim warning | No recurrence |
| Kernel BUG or crash | None observed |
| Unexpected firmware crash | None observed |
| Unexpected recovery | None observed |
| Invalid aggregate handling | Controlled rejection when encountered |
| Interface TX counters | No increase during passive test |
| Interface shutdown | Successful |
| Resource behavior | No obvious instability |

Passing these criteria establishes only that the corresponding test completed successfully under the recorded conditions.

It does not establish production readiness.

Recovery events during dedicated fault-injection tests must be evaluated separately from unexpected recovery during ordinary capture.

## 18. Validation coverage by decision

| Decision | Current evidence |
|---|---|
| FW-001 | Functional monitor reception demonstrated |
| RX-001 | Targeted warning absent in subsequent runtime tests |
| RX-002 | Validity marker exercised during v0.2.1 testing |
| RX-003 | Corresponding aggregate rejection events observed |
| RX-004 | Source review, compilation and ordinary capture testing |
| RX-005 | Source review and compilation |
| RX-006 | Source review and compilation |
| RX-007 | Source review, compilation and ordinary capture testing |
| RX-008 | Source review and compilation |
| RX-009 | Source review and compilation |
| MEM-001 | Existing behavior retained pending further investigation |
| TEST-001 | Automated capture and shutdown demonstrated |

Ordinary capture testing does not establish that every newly introduced error branch has been exercised.

## 19. Planned validation stages

| Stage | Objective | Status |
|---|---|---|
| 30-second smoke test | Basic initialization and reception | Completed for v0.2.5 |
| 5-minute capture | Short-duration stability | Completed for v0.2.5 |
| 1-hour capture | Extended runtime stability | Pending v0.2.5 result verification |
| 24-hour capture | Long-duration stability | Planned |
| Repeated initialization | Module and interface lifecycle | Planned |
| Incomplete fragment testing | Controlled rejection | Partially demonstrated |
| Excess fragment testing | RX-008 validation | Planned |
| Truncated indication testing | RX-006 and RX-007 validation | Planned |
| Allocation-failure testing | RX-001 and RX-005 error handling | Planned |
| Recovery testing | RX-009 validation | Planned |
| PPDU state review | Rejection side effects | Planned |
| Memory-accounting review | MEM-001 investigation | Planned |
| Other frequencies | Broader reception validation | Partial |
| Other hardware | Compatibility assessment | Planned |

Planned tests must not be represented as completed tests.

## 20. Reporting format

Future validation reports should include:

```text
Test identifier:
Patch version:
Kernel version:
Module identification:
Hardware revision:
PCI device ID:
PCI subsystem ID:
Firmware version:
Firmware SHA256:
HTT version:
Driver parameters:
Frequency:
Channel width:
Capture duration:

Packets captured:
Packets received by filter:
Kernel capture drops:

Initial RX counters:
Final RX counters:
Initial TX counters:
Final TX counters:

Incomplete aggregate warnings:
Controlled rejection events:
skb_trim warnings:
Other kernel warnings:
Recovery events:
Firmware crashes:

CPU sampling interval:
Mean non-idle CPU usage:
Maximum non-idle CPU usage:
Mean free memory:
Minimum free memory:

Capture exit status:
Interface shutdown status:

Unexpected observations:
Known test limitations:
Assessment:
```

A report should preserve unexpected observations even when the test otherwise completes successfully.

## 21. Privacy and reproducibility

Public validation reports should contain the technical information necessary to reproduce and review the experiment.

They should exclude:

- Wireless network names.
- MAC addresses.
- IP addresses.
- Hostnames.
- Usernames.
- Private filesystem paths.
- Packet payloads.
- Unrelated system logs.
- Identifying information about the surrounding network.

Original experimental records may contain additional information that is not required for public technical review.

Only reviewed and appropriately sanitized reports should be included in the public repository.

## 22. Conclusion

The reported experimental results demonstrate that:

- RAW monitor reception was restored on the tested QCA6174 configuration.
- The targeted skb_trim warnings did not recur during the reported patched-driver tests.
- The v0.2.1 aggregate rejection mechanism was exercised during prolonged reception.
- The consolidated v0.2.5 build completed initial smoke and short-duration tests.
- Automated capture and interface shutdown were demonstrated.

The results support continued development and independent technical review.

They do not establish complete driver correctness, comprehensive error-path validation, universal hardware compatibility or production readiness.

## 23. Related documentation

- [Project overview](../README.md)
- [Firmware compatibility](FIRMWARE_COMPATIBILITY.md)
- [Investigation history](INVESTIGATION.md)
- [Design decisions](DESIGN_DECISIONS.md)
- [RX architecture](RX_ARCHITECTURE.md)
- [Root cause analysis](ROOT_CAUSE_ANALYSIS.md)
- [Known limitations](KNOWN_LIMITATIONS.md)

---

Part of the ATH10K Monitor RX Fix experimental patch set.
