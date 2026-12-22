#!/usr/bin/env bash
set -euo pipefail

if [[ $(uname -s) != Linux || ! -r /proc/stat || ! -r /proc/meminfo ]]; then
    printf 'Error: this script requires Linux /proc/stat and /proc/meminfo.\n' >&2
    exit 1
fi

# Keep redirected output plain and honor the NO_COLOR convention.
if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
    RESET=$'\033[0m'
    BOLD=$'\033[1m'
    CYAN=$'\033[36m'
    BLUE=$'\033[34m'
    GREEN=$'\033[32m'
    YELLOW=$'\033[33m'
    RED=$'\033[31m'
else
    RESET=''
    BOLD=''
    CYAN=''
    BLUE=''
    GREEN=''
    YELLOW=''
    RED=''
fi

usage_color() {
    case $(awk -v percent="$1" 'BEGIN {
        if (percent >= 90) print "red"
        else if (percent >= 75) print "yellow"
        else print "green"
    }') in
        red) printf '%s' "$RED" ;;
        yellow) printf '%s' "$YELLOW" ;;
        *) printf '%s' "$GREEN" ;;
    esac
}

cpu_model=$(awk -F ': *' '/^(model name|Hardware|Processor)[[:space:]]*:/ { print $2; exit }' /proc/cpuinfo)
cpu_count=$(awk '/^cpu[0-9]+[[:space:]]/ { count++ } END { print count + 0 }' /proc/stat)

# /proc/stat contains cumulative CPU ticks, so sample it twice to calculate usage.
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
        else printf "%.1f", (total - idle) * 100 / total
    }')

if [[ $cpu_usage == unavailable ]]; then
    cpu_usage_color=$YELLOW
else
    cpu_usage_color=$(usage_color "$cpu_usage")
    cpu_usage="${cpu_usage}%"
fi

ram_stats=$(awk '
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
        printf "%.0f %.0f %.1f\n", used / 1024, total / 1024, used * 100 / total
    }
' /proc/meminfo)
read -r ram_used ram_total ram_percent <<<"$ram_stats"
ram_usage_color=$(usage_color "$ram_percent")

inode_report=$(df -iP /)
if ! awk 'NR == 2 && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ && $4 ~ /^[0-9]+$/ { found = 1 } END { exit !found }' <<<"$inode_report"; then
    printf 'Error: inode usage is unavailable for the root filesystem.\n' >&2
    exit 1
fi

printf '\n%s%sLINUX SYSTEM HEALTH%s\n' "$BOLD" "$CYAN" "$RESET"
printf '%s----------------------------------------%s\n\n' "$CYAN" "$RESET"
printf '%sCPU%s\n' "$BOLD$BLUE" "$RESET"
printf '  %-10s %s\n' 'Model' "${cpu_model:-unavailable}"
printf '  %-10s %s\n' 'Cores' "$cpu_count"
printf '  %-10s %s%s%s (1-second sample)\n\n' 'Usage' "$cpu_usage_color" "$cpu_usage" "$RESET"
printf '%sMEMORY%s\n' "$BOLD$BLUE" "$RESET"
printf '  RAM        %s%s%s MiB used / %s MiB total (%s%s%%%s used)\n\n' \
    "$ram_usage_color" "$ram_used" "$RESET" "$ram_total" "$ram_usage_color" "$ram_percent" "$RESET"
printf '%sINODES%s (root filesystem)\n' "$BOLD$BLUE" "$RESET"
printf '%s\n' "$inode_report"
