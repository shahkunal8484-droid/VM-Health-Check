#!/usr/bin/env bash
set -euo pipefail

threshold=60
filesystem="/"
filesystem_set=false
explain=false

for argument in "$@"; do
    if [[ "$argument" == "explain" ]]; then
        explain=true
    elif [[ "$filesystem_set" == false ]]; then
        filesystem="$argument"
        filesystem_set=true
    else
        printf 'Usage: %s [filesystem-path] [explain]\n' "$0" >&2
        exit 2
    fi
done

if [[ ! -r /proc/stat || ! -r /proc/meminfo ]]; then
    printf 'Error: this script requires Linux /proc data.\n' >&2
    exit 1
fi

read_cpu_counters() {
    awk '/^cpu / {
        total = 0
        for (i = 2; i <= 9 && i <= NF; i++) {
            total += $i
        }
        idle = $5 + $6
        printf "%.0f %.0f\n", total, idle
        exit
    }' /proc/stat
}

read -r previous_total previous_idle <<< "$(read_cpu_counters)"
sleep 1
read -r current_total current_idle <<< "$(read_cpu_counters)"

total_delta=$((current_total - previous_total))
idle_delta=$((current_idle - previous_idle))
if (( total_delta <= 0 )); then
    printf 'Error: unable to calculate CPU utilization.\n' >&2
    exit 1
fi
cpu_utilization=$(awk -v total="$total_delta" -v idle="$idle_delta" \
    'BEGIN { printf "%.2f", (total - idle) * 100 / total }')

memory_utilization=$(awk '
    /^MemTotal:/ { total = $2; have_total = 1 }
    /^MemAvailable:/ { available = $2; have_available = 1 }
    /^MemFree:/ { free = $2; have_free = 1 }
    /^Buffers:/ { buffers = $2 }
    /^Cached:/ { cached = $2 }
    /^SReclaimable:/ { reclaimable = $2 }
    /^Shmem:/ { shared = $2 }
    END {
        if (!have_total || total <= 0) {
            exit 1
        }
        if (!have_available) {
            if (!have_free) {
                exit 1
            }
            available = free + buffers + cached + reclaimable - shared
        }
        if (available < 0) {
            available = 0
        }
        printf "%.2f", (total - available) * 100 / total
    }
' /proc/meminfo) || {
    printf 'Error: unable to calculate memory utilization.\n' >&2
    exit 1
}

disk_utilization=$(df -P "$filesystem" | awk '
    NR > 1 {
        for (i = 1; i <= NF; i++) {
            if ($i ~ /^[0-9]+%$/) {
                gsub(/%/, "", $i)
                print $i
                exit
            }
        }
    }
')
if [[ ! "$disk_utilization" =~ ^[0-9]+$ ]]; then
    printf 'Error: unable to calculate disk utilization for %s.\n' "$filesystem" >&2
    exit 1
fi

printf 'CPU utilization: %s%%\n' "$cpu_utilization"
printf 'Memory utilization: %s%%\n' "$memory_utilization"
printf 'Disk utilization (%s): %s%%\n' "$filesystem" "$disk_utilization"

unhealthy_reasons=()
for resource in "CPU:$cpu_utilization" "Memory:$memory_utilization" "Disk:$disk_utilization"; do
    name="${resource%%:*}"
    utilization="${resource#*:}"
    if ! awk -v value="$utilization" -v threshold="$threshold" \
        'BEGIN { exit !(value < threshold) }'
    then
        unhealthy_reasons+=("$name utilization is ${utilization}%, which is not below the ${threshold}% threshold.")
    fi
done

if (( ${#unhealthy_reasons[@]} == 0 )); then
    printf 'VM state: healthy\n'
    if [[ "$explain" == true ]]; then
        printf 'Reason: CPU, memory, and disk utilization are all below %s%%.\n' "$threshold"
    fi
else
    printf 'VM state: unhealthy\n'
    if [[ "$explain" == true ]]; then
        for reason in "${unhealthy_reasons[@]}"; do
            printf 'Reason: %s\n' "$reason"
        done
    fi
fi
