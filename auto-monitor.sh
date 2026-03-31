#!/bin/bash
# auto-monitor.sh — Automated log monitoring with gemma3:1b via Ollama
# Usage: ./auto-monitor.sh [--test] [--lines N] [--dry-run]
#
# Cron example: 0 * * * * /path/to/tools/auto-monitor.sh >> /var/log/auto-monitor.log 2>&1

set -euo pipefail

# --- Config ---
SYNAPSE_IP="100.120.123.110"  # Tailscale IP
OLLAMA_PORT="11434"
MODEL="gemma3:1b"
NTFY_URL="http://100.120.123.110:8085"
NTFY_TOPIC="alerts-health"
NTFY_TOKEN_FILE="${HOME}/.openclaw/workspace-labs/.secrets/ntfy-token.txt"
NTFY_TOKEN="${NTFY_TOKEN:-}"
LOG_FILE="/tmp/auto-monitor-journal.log"
MAX_LINES=${MAX_LINES:-100}
DRY_RUN=false
TEST_MODE=false

# --- Parse args ---
for arg in "$@"; do
  case "$arg" in
    --test) TEST_MODE=true ;;
    --dry-run) DRY_RUN=true ;;
    --lines) shift; MAX_LINES="${1:-100}" ;;
  esac
done

# --- Functions ---
log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE"
}

get_docker_logs() {
  # Get ERROR and WARN lines from Docker containers on synapse
  ssh synapse "docker logs --since 1h \$(docker ps -q) 2>&1 | grep -E '(ERROR|WARN|FATAL|PANIC|crash|killed|OOM)' | tail -n $MAX_LINES" 2>/dev/null || echo ""
}

get_system_alerts() {
  # Get system-level alerts (disk, temp, memory)
  ssh synapse "
    # Disk usage > 90%
    df -h / | awk 'NR==2 && int(\$5) > 90 {print \"DISK CRITICAL: \" \$5 \" used on /\"}'
    # Temperature (if available)
    cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | awk '\$1 > 75000 {print \"TEMP CRITICAL: \" \$1/1000 \"°C\"}'
    # Memory
    free -m | awk 'NR==2 && \$3/\$2 > 0.9 {print \"MEM CRITICAL: \" int(\$3/\$2*100) \"% used\"}'
  " 2>/dev/null || echo ""
}

analyze_with_llm() {
  local logs="$1"
  local system_alerts="$2"
  
  if [ -z "$logs" ] && [ -z "$system_alerts" ]; then
    echo "NO_ISSUES"
    return
  fi

  local prompt="Look at these logs and system alerts. Answer exactly one word: OK, WARN, or CRITICAL.

FATAL crash OOM killed connection_refused database_timeout = CRITICAL
certificate_expired disk>85 temp>75 = WARN  
nothing important = OK

LOGS:
$logs

SYSTEM:
$system_alerts"

  # Time the request
  local start=$(date +%s%N)
  
  local response=$(curl -s --max-time 60 "http://${SYNAPSE_IP}:${OLLAMA_PORT}/api/generate" \
    -d "$(jq -n --arg model "$MODEL" --arg prompt "$prompt" '{
      model: $model,
      prompt: $prompt,
      stream: false,
      options: {
        temperature: 0.1,
        num_predict: 200
      }
    }')" 2>/dev/null)
  
  local end=$(date +%s%N)
  local duration=$(( (end - start) / 1000000 ))
  
  local content=$(echo "$response" | jq -r '.response // "PARSE_ERROR"' 2>/dev/null)
  echo "${duration}ms|${content}"
}

send_ntfy_alert() {
  local severity="$1"
  local summary="$2"
  local details="$3"
  
  local priority="default"
  local title="ℹ️ Homelab Monitor"
  
  case "$severity" in
    CRITICAL) priority="high"; title="🔴 CRITICAL: Homelab Alert" ;;
    WARN) priority="default"; title="🟡 WARN: Homelab Monitor" ;;
  esac
  
  if [ "$DRY_RUN" = true ]; then
    log "[DRY-RUN] Would send ntfy: $title - $summary"
    return
  fi
  
  local auth_headers=()
  if [ -n "$NTFY_TOKEN" ]; then
    auth_headers+=( -H "Authorization: Bearer ${NTFY_TOKEN}" )
  fi

  curl -s -d "$details" \
    -H "Title: $title" \
    -H "Priority: $priority" \
    -H "Tags: warning,robot" \
    "${auth_headers[@]}" \
    "${NTFY_URL}/${NTFY_TOPIC}" 2>/dev/null || true
}

# --- Main ---
main() {
  if [ -z "$NTFY_TOKEN" ] && [ -f "$NTFY_TOKEN_FILE" ]; then
    NTFY_TOKEN="$(cat "$NTFY_TOKEN_FILE")"
  fi

  log "=== Auto-monitor run started ==="
  
  if [ "$TEST_MODE" = true ]; then
    log "[TEST MODE] Using synthetic test data"
    logs='[ERROR] Database connection refused: Connection timed out
[WARN] High memory usage detected: 85% utilized
[FATAL] Service nginx crashed: exit code 137
[ERROR] Certificate expired for api.example.com
[WARN] Disk usage at 88% on /data'
    system_alerts="TEMP CRITICAL: 78°C"
  else
    logs=$(get_docker_logs)
    system_alerts=$(get_system_alerts)
  fi
  
  local log_lines=$(echo "$logs" | wc -l)
  local alert_lines=$(echo "$system_alerts" | wc -l)
  log "Collected $log_lines log lines, $alert_lines system alerts"
  
  if [ "$log_lines" -eq 0 ] && [ "$alert_lines" -eq 0 ]; then
    log "No issues found. All clear. ✅"
    echo "=== Auto-monitor run complete ==="
    return
  fi
  
  log "Analyzing with $MODEL..."
  local result=$(analyze_with_llm "$logs" "$system_alerts")
  
  local latency=$(echo "$result" | cut -d'|' -f1)
  local analysis=$(echo "$result" | cut -d'|' -f2-)
  local severity=$(echo "$analysis" | head -1 | grep -oE '(OK|WARN|CRITICAL)' || echo "UNKNOWN")
  local summary=$(echo "$analysis" | tail -1)
  
  log "LLM response (${latency}): severity=$severity"
  log "Summary: $summary"
  
  # Store metrics
  echo "$(date -Iseconds)|${latency}|${severity}|${MODEL}" >> "${LOG_FILE}.metrics"
  
  case "$severity" in
    CRITICAL)
      log "🔴 CRITICAL detected! Sending alert..."
      send_ntfy_alert "CRITICAL" "$summary" "$logs"
      ;;
    WARN)
      log "🟡 WARN detected. Logging only."
      # Optional: could also send ntfy for WARN
      ;;
    OK|*)
      log "✅ No action needed."
      ;;
  esac
  
  log "=== Auto-monitor run complete ==="
}

main "$@"
