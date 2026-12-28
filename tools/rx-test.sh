#!/usr/bin/env bash
# SPDX-License-Identifier: ISC
# ATH10K MONITOR RX FIX
# TEST-001: Passive RX validation harness.
#
# Requires a dedicated monitor interface.
# Does not install drivers or firmware.
# Does not retain captured packet payloads.

set -Eeuo pipefail
export LC_ALL=C
umask 077

usage() {
    cat <<'HELP'
Usage:
  sudo bash rx-test.sh INTERFACE DURATION FREQUENCY

Arguments:
  INTERFACE   Dedicated monitor-mode interface, initially down
  DURATION    Capture duration in seconds (10-86400)
  FREQUENCY   Center frequency in MHz, using HT20

Example:
  sudo bash rx-test.sh wlan0 300 5500

The existing regulatory configuration is preserved.
The interface is left down after the test.
Reports are private by default and may contain
hardware addresses and other identifying metadata.
No packet capture file is retained.
HELP
}

die() {
    echo "ERROR: $*" >&2
    exit 1
}

if [[ "${1:-}" == "--help" ]]; then
    usage
    exit 0
fi

[[ $# -eq 3 ]] || {
    usage >&2
    exit 1
}

[[ "$EUID" -eq 0 ]] || die "Root privileges required."

IFACE="$1"
DURATION="$2"
FREQ="$3"

[[ "$IFACE" =~ ^[a-zA-Z0-9_.-]{1,15}$ ]] ||
    die "Invalid interface name."

[[ "$DURATION" =~ ^[0-9]{1,5}$ ]] ||
    die "Invalid duration."

DURATION=$((10#$DURATION))

(( DURATION >= 10 && DURATION <= 86400 )) ||
    die "Duration outside supported range."

[[ "$FREQ" =~ ^[0-9]{4,5}$ ]] ||
    die "Invalid frequency."

FREQ=$((10#$FREQ))

for CMD in iw ip tcpdump timeout journalctl vmstat \
    awk grep mktemp date readlink free; do
    command -v "$CMD" >/dev/null ||
        die "Missing dependency: $CMD"
done

[[ -d "/sys/class/net/$IFACE" ]] ||
    die "Interface not found."

DRIVER="$(readlink -f \
    "/sys/class/net/$IFACE/device/driver")"

[[ "${DRIVER##*/}" == "ath10k_pci" ]] ||
    die "Expected ath10k_pci interface."

[[ "$(cat /sys/module/ath10k_core/parameters/frame_mode)" == 0 ]] ||
    die "RAW frame mode is required."

iw dev "$IFACE" info |
    grep -Eq '^[[:space:]]*type monitor$' ||
    die "Interface must already be in monitor mode."

FLAGS="$(cat "/sys/class/net/$IFACE/flags")"

(( (FLAGS & 1) == 0 )) ||
    die "Interface must initially be down."

DIR="$(mktemp -d /var/tmp/ath10k-rx-test.XXXXXXXX)"

echo "Private report directory: $DIR"

VMSTAT_PID=""
CURSOR=""
START=""
END=""
CAPTURE_RC=255
DOWN_RC=255
JOURNAL_RC=255

read_counter() {
    cat "/sys/class/net/$IFACE/statistics/$1"
}

save_counters() {
    local OUTPUT="$1"

    for KEY in rx_packets rx_bytes rx_errors \
        rx_dropped tx_packets tx_bytes \
        tx_errors tx_dropped; do

        printf '%s %s\n' "$KEY" "$(read_counter "$KEY")"
    done > "$OUTPUT"
}

cleanup() {
    local SCRIPT_RC=$?
    local FINAL_RC="$SCRIPT_RC"

    trap - EXIT INT TERM
    set +e

    ip link set "$IFACE" down
    DOWN_RC=$?

    END="$(date --iso-8601=seconds)"

    if [[ -n "$VMSTAT_PID" ]]; then
        kill "$VMSTAT_PID" 2>/dev/null
        wait "$VMSTAT_PID" 2>/dev/null
    fi

    ip -s link show "$IFACE" \
        > "$DIR/interface-after.txt"

    save_counters "$DIR/counters-after.txt"
    COUNTER_RC=$?

    free -m > "$DIR/memory-after.txt"

    if [[ -n "$CURSOR" ]]; then
        journalctl --sync \
            > "$DIR/journal-sync.txt" 2>&1

        SYNC_RC=$?

        journalctl -k -b \
            --after-cursor="$CURSOR" \
            --no-pager \
            > "$DIR/kernel.txt" \
            2> "$DIR/journal-errors.txt"

        JOURNAL_RC=$?

        if (( SYNC_RC != 0 )); then
            JOURNAL_RC="$SYNC_RC"
        fi
    fi

    if (( DOWN_RC != 0 || JOURNAL_RC != 0 ||
          COUNTER_RC != 0 || CAPTURE_RC != 124 )); then
        FINAL_RC=1
    fi

    {
        echo "ATH10K MONITOR RX FIX - TEST REPORT"
        echo
        echo "Kernel: $(uname -r)"
        echo "Interface: $IFACE"
        echo "Requested duration: $DURATION seconds"
        echo "Frequency: $FREQ MHz"
        echo "Start: $START"
        echo "End: $END"
        echo "Capture exit code: $CAPTURE_RC"
        echo "Interface shutdown code: $DOWN_RC"
        echo "Journal collection code: $JOURNAL_RC"

        echo
        echo "=== CAPTURE ==="

        if [[ -f "$DIR/capture.txt" ]]; then
            cat "$DIR/capture.txt"
        else
            echo "Capture unavailable."
        fi

        echo
        echo "=== INTERFACE COUNTER DELTAS ==="

        if [[ -s "$DIR/counters-before.txt" &&
              -s "$DIR/counters-after.txt" ]]; then

            awk '
                NR == FNR {
                    before[$1] = $2
                    next
                }
                $1 in before {
                    printf "%-16s %.0f\n",
                        $1, $2 - before[$1]
                }
            ' "$DIR/counters-before.txt" \
              "$DIR/counters-after.txt" \
              > "$DIR/counter-deltas.txt"

            cat "$DIR/counter-deltas.txt"

            if awk '
                $2 < 0 {bad=1}
                $1 == "tx_packets" && $2 != 0 {bad=1}
                END {exit bad ? 0 : 1}
            ' "$DIR/counter-deltas.txt"; then
                echo "Unexpected counter change."
                FINAL_RC=1
            fi
        else
            echo "Counter comparison unavailable."
            FINAL_RC=1
        fi

        echo
        echo "=== KERNEL DIAGNOSTICS ==="

        if (( JOURNAL_RC == 0 )); then
            for PATTERN in \
                "invalid amsdu len" \
                "dropping incomplete amsdu" \
                "invalid HTT RX header" \
                "failed to pop paddr list" \
                "skb_trim" \
                "WARNING:" \
                "recovery" \
                "firmware crashed" \
                "BUG:"; do

                COUNT="$(grep -icF \
                    "$PATTERN" "$DIR/kernel.txt")"

                GREP_RC=$?

                if (( GREP_RC > 1 )); then
                    COUNT="UNAVAILABLE"
                    FINAL_RC=1
                fi

                printf '%-40s %s\n' "$PATTERN" "$COUNT"
            done
        else
            echo "UNAVAILABLE: journal collection failed."
        fi

        echo
        echo "=== CPU AND MEMORY ==="

        if [[ -s "$DIR/vmstat.txt" ]]; then
            awk '
                $1 ~ /^[0-9]+$/ && NF >= 17 {
                    if (++rows == 1) next
                    cpu = 100 - $15
                    mem = $4 / 1024
                    sum_cpu += cpu
                    sum_mem += mem

                    if (n == 0 || cpu > max_cpu)
                        max_cpu = cpu

                    if (n == 0 || mem < min_mem)
                        min_mem = mem

                    n++
                }
                END {
                    if (n == 0) {
                        print "No valid interval samples."
                    } else {
                        printf "Mean non-idle CPU: %.2f%%\n",
                            sum_cpu/n
                        printf "Peak non-idle CPU: %.2f%%\n",
                            max_cpu
                        printf "Mean free memory: %.1f MiB\n",
                            sum_mem/n
                        printf "Minimum free memory: %.1f MiB\n",
                            min_mem
                        printf "Samples: %d\n", n
                    }
                }
            ' "$DIR/vmstat.txt"
        fi

        echo
        echo "=== RESULT ==="
        echo "Collection status: $FINAL_RC"
        echo "Manual diagnostic review required."
        echo "Capture drops exclude driver-level discards."
        echo "RF reception completeness is not established."
        echo "Reports may contain private identifiers."
        echo "Report directory: $DIR"

    } > "$DIR/report.txt"

    cat "$DIR/report.txt"

    exit "$FINAL_RC"
}

echo "=== Record initial environment ==="

uname -r > "$DIR/kernel-version.txt"
iw reg get > "$DIR/regdomain.txt"
free -m > "$DIR/memory-before.txt"

CURSOR="$(
    journalctl -k -b -n 1 \
        --show-cursor --no-pager |
        awk '/^-- cursor: / {
            sub(/^-- cursor: /, "")
            print
        }'
)"

[[ -n "$CURSOR" ]] ||
    die "Unable to establish kernel journal cursor."

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "=== Configure passive capture ==="

iw dev "$IFACE" set monitor otherbss control
ip link set "$IFACE" up
iw dev "$IFACE" set freq "$FREQ" HT20

iw dev "$IFACE" info > "$DIR/wifi-info.txt"
ip -s link show "$IFACE" > "$DIR/interface-before.txt"

save_counters "$DIR/counters-before.txt"

START="$(date --iso-8601=seconds)"

vmstat -n 5 > "$DIR/vmstat.txt" &
VMSTAT_PID=$!

echo "=== Capture for $DURATION seconds ==="

CAPTURE_RC=0

timeout --signal=INT --kill-after=10s \
    "$DURATION" \
    tcpdump -i "$IFACE" -s 256 -w /dev/null \
    > "$DIR/capture.txt" 2>&1 ||
    CAPTURE_RC=$?

if (( CAPTURE_RC != 124 )); then
    die "Unexpected capture termination: $CAPTURE_RC"
fi

echo "Capture completed."
