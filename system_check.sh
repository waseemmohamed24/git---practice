#!/usr/bin/env bash
set -euo pipefail

if [[ $(uname -s) != Linux || ! -r /proc/stat || ! -r /proc/meminfo ]]; then
    printf 'Error: this script requires Linux /proc/stat and /proc/meminfo.\n' >&2
    exit 1
fi

cpu_model=$(awk -F ': *' '/^(model name|Hardware|Processor)[[:space:]]*:/ { print $2; exit }' /proc/cpuinfo)
cpu_count=$(awk '/^cpu[0-9]+[[:space:]]/ { count++ } END { print count + 0 }' /proc/stat)

read_cpu_counters() {
    awk '/^cpu[[:space:]]/ {
        total = 0
        for (i = 2; i <= NF; i++) {
            if (i != 10 && i != 11) total += $i
        }
        print total, $5 + $6
        exit
    }' /proc/stat
}

read -r total_before idle_before < <(read_cpu_counters)
sleep 1
read -r total_after idle_after < <(read_cpu_counters)

cpu_usage=$(awk \
    -v total="$((total_after - total_before))" \
    -v idle="$((idle_after - idle_before))" \
    'BEGIN {
        if (total <= 0) print "unavailable"
        else printf "%.1f%%", (total - idle) * 100 / total
    }')

printf 'CPU model: %s\n' "${cpu_model:-unavailable}"
printf 'CPU cores: %s\n' "$cpu_count"
printf 'CPU usage (1-second sample): %s\n' "$cpu_usage"

awk '
    /^MemTotal:/ { total = $2 }
    /^MemAvailable:/ { available = $2; has_available = 1 }
    /^MemFree:/ { free = $2; has_free = 1 }
    /^Buffers:/ { buffers = $2 }
    /^Cached:/ { cached = $2 }
    /^SReclaimable:/ { reclaimable = $2 }
    /^Shmem:/ { shared = $2 }
    END {
        if (!total || (!has_available && !has_free)) {
            print "Error: could not read memory totals from /proc/meminfo." > "/dev/stderr"
            exit 1
        }
        if (!has_available) available = free + buffers + cached + reclaimable - shared
        if (available < 0) available = 0
        if (available > total) available = total
        used = total - available
        printf "RAM: %.0f MiB used / %.0f MiB total (%.1f%% used)\n", \
            used / 1024, total / 1024, used * 100 / total
    }
' /proc/meminfo

printf 'Inode usage for /:\n'
inode_report=$(df -iP /)
if ! awk 'NR == 2 && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ && $4 ~ /^[0-9]+$/ { found = 1 } END { exit !found }' <<<"$inode_report"; then
    printf 'Error: inode usage is unavailable for the root filesystem.\n' >&2
    exit 1
fi
printf '%s\n' "$inode_report"
