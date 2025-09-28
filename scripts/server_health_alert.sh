#!/usr/bin/env bash

set -euo pipefail

# Configuration
SLACK_WEBHOOK_URL=${SLACK_WEBHOOK_URL:-""}  # Or hardcode here if preferred
CPU_THRESHOLD=${CPU_THRESHOLD:-80}
RAM_THRESHOLD=${RAM_THRESHOLD:-80}
DISK_THRESHOLD=${DISK_THRESHOLD:-85}
DISK_PATHS=${DISK_PATHS:-"/"}
SLACK_MENTION=${SLACK_MENTION:-""}   # e.g., "<!here>" or "<@U12345>" or "#ops"
ALERT_COOLDOWN_MIN=${ALERT_COOLDOWN_MIN:-30}
HOSTNAME=$(hostname)

if [[ -z "$SLACK_WEBHOOK_URL" ]]; then
  echo "Error: SLACK_WEBHOOK_URL is not set. Export it or set in script." >&2
  exit 2
fi

# Helpers
percent_int() {
  # Round a floating percentage string to integer (e.g., 12.7 -> 13)
  awk '{printf("%d\n", ($1+0.5))}'
}

get_cpu_usage() {
  # Portable CPU usage using top (Darwin/Linux)
  if top -l 1 -n 0 2>/dev/null | grep -q "CPU usage"; then
    # macOS format: "CPU usage: 7.28% user, 6.05% sys, 86.65% idle"
    top -l 1 -n 0 | awk -F',' '/CPU usage/ {gsub("%"," "); for(i=1;i<=NF;i++){if($i~/%/){gsub("%","",$i)}}; \
      for(i=1;i<=NF;i++){if($i~/(user|sys)/){sum+=0+$i}; if($i~/(idle)/){idle=$i}}; \
      printf("%.2f\n", sum)}'
  else
    # Linux format via top -bn2 (discard first sample), then parse id field
    top -bn2 -d 0.2 | awk -v RS="" '/Cpu\(s\)/{line=$0} END{ \
      match(line, /([0-9]+\.?[0-9]*) id/ , m); idle=m[1]; if(idle=="") idle=0; \
      printf("%.2f\n", 100-idle); }'
  fi
}

get_ram_usage() {
  # Return used RAM percent (approx) for macOS/Linux
  if command -v vm_stat >/dev/null 2>&1; then
    # macOS using vm_stat (values are in pages)
    # Used = total - free - speculative - purgeable (approx)
    page_size=$(vm_stat | awk '/page size of/ {print $8}')
    page_size=${page_size:-4096}
    free=$(vm_stat | awk '/Pages free/ {gsub(".","",$3); print $3}')
    speculative=$(vm_stat | awk '/Pages speculative/ {gsub(".","",$3); print $3}')
    purgeable=$(vm_stat | awk '/Pages purgeable/ {gsub(".","",$3); print $3}')
    active=$(vm_stat | awk '/Pages active/ {gsub(".","",$3); print $3}')
    inactive=$(vm_stat | awk '/Pages inactive/ {gsub(".","",$3); print $3}')
    wired=$(vm_stat | awk '/Pages wired down/ {gsub(".","",$4); print $4}')
    total=$((free + speculative + purgeable + active + inactive + wired))
    used=$((active + inactive + wired))
    awk -v u="$used" -v t="$total" 'BEGIN{ if(t==0){print 0}else{printf("%.2f\n", (u*100.0)/t)} }'
  else
    # Linux via /proc/meminfo: MemTotal, MemAvailable
    awk '/MemTotal:/ {total=$2} /MemAvailable:/ {avail=$2} END { if(total>0){printf("%.2f\n", (100*(total-avail))/total)} else {print 0} }' /proc/meminfo
  fi
}

post_to_slack() {
  local title="$1"; shift
  local text="$1"; shift
  local color="$1"; shift
  local payload
  payload=$(cat <<EOF
{
  "attachments": [
    {
      "fallback": "${title}",
      "color": "${color}",
      "title": "${title}",
      "text": "${text}",
      "mrkdwn_in": ["text", "pretext"]
    }
  ]
}
EOF
)

  curl -sS -X POST -H 'Content-type: application/json' \
    --data "$payload" "$SLACK_WEBHOOK_URL" >/dev/null || true
}

main() {
  cpu=$(get_cpu_usage)
  ram=$(get_ram_usage)
  cpu_int=$(printf "%s" "$cpu" | percent_int)
  ram_int=$(printf "%s" "$ram" | percent_int)

  alert_needed=false
  message_lines=()
  severity=0

  if (( cpu_int >= CPU_THRESHOLD )); then
    alert_needed=true
    message_lines+=("CPU usage: ${cpu_int}% (threshold ${CPU_THRESHOLD}%)")
    (( severity = cpu_int > severity ? cpu_int : severity ))
  fi

  if (( ram_int >= RAM_THRESHOLD )); then
    alert_needed=true
    message_lines+=("RAM usage: ${ram_int}% (threshold ${RAM_THRESHOLD}%)")
    (( severity = ram_int > severity ? ram_int : severity ))
  fi

  # Disk checks
  highest_disk=0
  IFS=',' read -r -a paths <<< "$DISK_PATHS"
  for p in "${paths[@]}"; do
    p_trimmed=$(echo "$p" | sed 's/^\s*//;s/\s*$//')
    [[ -z "$p_trimmed" ]] && continue
    if command -v df >/dev/null 2>&1; then
      usage=$(df -P "$p_trimmed" 2>/dev/null | awk 'NR==2{gsub("%","",$5); print $5}')
      if [[ -n "$usage" ]] && (( usage >= DISK_THRESHOLD )); then
        alert_needed=true
        message_lines+=("Disk usage on ${p_trimmed}: ${usage}% (threshold ${DISK_THRESHOLD}%)")
        (( highest_disk = usage > highest_disk ? usage : highest_disk ))
      fi
    fi
  done
  (( severity = highest_disk > severity ? highest_disk : severity ))

  if [[ "$alert_needed" == true ]]; then
    joined=$(printf '%s\n' "${message_lines[@]}" | sed ':a;N;$!ba;s/\n/\\n/g')
    title="Server Health Alert on ${HOSTNAME}"
    color="#d72d2d"
    # Prepend mention if provided
    if [[ -n "$SLACK_MENTION" ]]; then
      joined="${SLACK_MENTION}\\n${joined}"
    fi
    # Rate limiting using state file in /tmp
    state_dir="/tmp/server_health_alert"
    mkdir -p "$state_dir"
    state_file="$state_dir/${HOSTNAME}.state"
    now=$(date +%s)
    send=true
    if [[ -f "$state_file" ]]; then
      last_time=$(awk -F',' 'NR==1{print $1}' "$state_file" 2>/dev/null || echo 0)
      last_sev=$(awk -F',' 'NR==1{print $2}' "$state_file" 2>/dev/null || echo 0)
      cooldown=$(( ALERT_COOLDOWN_MIN * 60 ))
      if (( now - last_time < cooldown )) && (( severity <= last_sev )); then
        send=false
      fi
    fi
    if [[ "$send" == true ]]; then
      post_to_slack "$title" "$joined" "$color"
      printf "%s,%s\n" "$now" "$severity" > "$state_file" || true
    fi
  fi
}

main "$@"
