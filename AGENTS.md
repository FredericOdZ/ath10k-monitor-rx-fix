# Developer and automated assistant guidance

## Project scope

Experimental Linux ath10k raw monitor-mode RX
buffer handling and HTT descriptor validation.

## Technical references

Read these documents before modifying the driver:

- docs/INVESTIGATION.md
- docs/RX_ARCHITECTURE.md
- docs/ROOT_CAUSE_ANALYSIS.md
- docs/DESIGN_DECISIONS.md
- docs/VALIDATION.md
- docs/KNOWN_LIMITATIONS.md
- docs/REPRODUCIBILITY.md

## Source annotations

Preserve the ATH10K MONITOR RX FIX annotations
and their stable technical identifiers.

- FW-001: historical firmware selection
- RX-001: nonlinear buffer linearization
- RX-002: incomplete aggregate identification
- RX-003: controlled aggregate discard
- RX-004: fragment length accounting
- RX-005: error-path cleanup
- RX-006: descriptor bounds
- RX-007: HTT header validation
- RX-008: unexpected fragment detection
- RX-009: selected recovery handling
- MEM-001: memory accounting limitations
- TEST-001: RX validation harness

## Engineering rules

- Preserve upstream source provenance.
- Do not silently change RX ownership semantics.
- Review skb length and fragment-list invariants.
- Review descriptor bounds before dereferencing.
- Review error paths and buffer ownership.
- Keep firmware selection separate from driver changes.
- Do not infer firmware root cause from host symptoms.
- Do not claim untested compatibility.
- Document every intentional behavioral change.
- Keep diagnostic evidence distinct from hypotheses.

## Validation

Prefer small, independently testable revisions.

Record source checksums, build configuration,
runtime observations and known limitations.

Never treat a successful compilation as sufficient
runtime validation.

## Privacy

Do not publish private network identifiers, hardware
addresses, usernames, hostnames, raw logs or captures.

## Safety

Do not automatically install experimental kernel modules,
modify firmware or change regulatory configuration.

Persistent deployment requires explicit review.
