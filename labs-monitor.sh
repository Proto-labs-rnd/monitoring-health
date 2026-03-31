#!/bin/bash
# labs-monitor.sh — AI-powered Docker log monitoring with gemma3:1b
# Usage: ./labs-monitor.sh [--dry-run] [--verbose] [--no-alert]
# Designed to run on synapse (where Docker + Ollama are)

set -uo pipefail

OLLAMA_URL="${OLLAMA_URL:-http://localhost:11434}"
NTFY_URL="${NTFY_URL:-https://ntfy.sh/homelab-alerts}"
LOG_DIR="/tmp/labs-monitor"
MODEL="gemma3:1b"
SINCE="${SINCE:-1h}"
TEMP_JSON="/tmp/labs-monitor-payload.json"
TEMP_RESP="/tmp/labs-monitor-response.txt"

mkdir -p "$LOG_DIR"

DRY_RUN=false
VERBOSE=false
NO_ALERT=false
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true ;;
    --verbose) VERBOSE=true ;;
    --no-alert) NO_ALERT=true ;;
  esac
done

# 1. Collect Docker logs
collect_logs() {
  echo "[*] Collecting Docker logs (last $SINCE)..."
  local output=""
  for container in $(docker ps -a --format '{{.Names}}' 2>/dev/null | sort); do
    local logs
    logs=$(docker logs --since "$SINCE" --tail 30 "$container" 2>&1 \
      | grep -iE 'error|warn|fatal|panic|OOM|kill|crash|denied|timeout|refused|unhealthy' \
      | tail -5 || true)
    if [ -n "$logs" ]; then
      output+="=== $container ===
$logs

"
    fi
  done
  [ -z "$output" ] && output="[No errors or warnings found in the last $SINCE]"
  echo "$output"
}

# 2. Analyze with gemma3:1b
analyze_logs() {
  local logs="$1"
  local timestamp
  timestamp=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
  
  # Write logs to temp file for safe handling
  local logs_file="/tmp/labs-monitor-logs.txt"
  echo "$logs" > "$logs_file"
  
  # Build JSON payload using python (handles escaping properly)
  python3 << 'PYEOF'
import json

with open("/tmp/labs-monitor-logs.txt") as f:
    logs = f.read()

import datetime
timestamp = datetime.datetime.utcnow().strftime("%Y-%m-%dT%H:%M:%SZ")

prompt = f"""You are a homelab monitoring assistant. Analyze these Docker container logs and identify anomalies.

Timestamp: {timestamp}

{logs}

Respond in EXACTLY this JSON format only, no markdown, no extra text:
{{"anomalies": [{{"severity": "critical|warning|info", "container": "name", "issue": "brief description", "action": "recommended fix"}}], "summary": "one line status"}}

Rules:
- critical: service down, OOM, data loss risk, security breach
- warning: permission errors, repeated failures, high resource usage
- info: one-time errors that self-resolved
- If healthy: {{"anomalies": [], "summary": "All systems healthy"}}
- Max 5 anomalies, most important first, descriptions under 80 chars"""

with open("/tmp/labs-monitor-payload.json", "w") as f:
    json.dump({
        "model": "gemma3:1b",
        "prompt": prompt,
        "stream": False,
        "keep_alive": "0",
        "options": {"temperature": 0.1, "num_predict": 500}
    }, f)
PYEOF

  if $VERBOSE; then
    echo "[*] Calling $MODEL..."
  fi
  
  # Call Ollama API
  curl -s --max-time 90 "$OLLAMA_URL/api/generate" \
    -d @"$TEMP_JSON" \
    -o "$TEMP_RESP" 2>&1
  
  # Parse response
  python3 << 'PYEOF2'
import json

try:
    with open("/tmp/labs-monitor-response.txt") as f:
        data = json.load(f)
    text = data.get("response", "").strip()
    
    # Strip markdown code blocks
    if "```" in text:
        parts = text.split("```")
        for p in parts:
            p = p.strip()
            if p.startswith("json"):
                p = p[4:].strip()
            if p.startswith("{"):
                text = p
                break
    
    # Validate JSON
    parsed = json.loads(text)
    print(json.dumps(parsed, indent=2))
except json.JSONDecodeError:
    # Try to extract JSON from raw text
    try:
        import re
        match = re.search(r'\{[^{}]*"anomalies"[^{}]*\}', text)
        if match:
            parsed = json.loads(match.group())
            print(json.dumps(parsed, indent=2))
        else:
            print(json.dumps({
                "anomalies": [{"severity": "warning", "container": "parse", "issue": "Could not parse LLM response", "action": "Check raw response"}],
                "summary": "Parse error"
            }))
    except:
        print(json.dumps({
            "anomalies": [{"severity": "warning", "container": "parse", "issue": "LLM response not valid JSON", "action": "Retry"}],
            "summary": "Parse error"
        }))
except Exception as e:
    print(json.dumps({
        "anomalies": [{"severity": "critical", "container": "labs-monitor", "issue": str(e), "action": "Check script"}],
        "summary": "Script error"
    }))
PYEOF2
}

# 3. Send alert via ntfy
send_alert() {
  local analysis="$1"
  
  local counts
  counts=$(echo "$analysis" | python3 -c "
import sys,json
d=json.load(sys.stdin)
a=d.get('anomalies',[])
c=sum(1 for x in a if x['severity']=='critical')
w=sum(1 for x in a if x['severity']=='warning')
print(f'{c} {w} {len(a)}')
" 2>/dev/null || echo "0 0 0")
  
  read -r critical warning total <<< "$counts"
  
  if [ "$total" -eq 0 ]; then
    echo "[✓] All healthy, no alert"
    return 0
  fi
  
  local emoji="⚠️" priority="low" tags="warning,server"
  [ "$critical" -gt 0 ] && { emoji="🔴"; priority="high"; tags="critical,server"; }
  
  local title="${emoji} Labs: ${critical} critical, ${warning} warnings"
  
  local body
  body=$(echo "$analysis" | python3 -c "
import sys,json
d=json.load(sys.stdin)
lines=[d.get('summary','')]
for a in d.get('anomalies',[]):
    lines.append(f\"• [{a['severity'].upper()}] {a['container']}: {a['issue']}\")
    if a.get('action'): lines.append(f\"  → {a['action']}\")
print('\n'.join(lines))
" 2>/dev/null)
  
  echo "[!] $title"
  
  if $DRY_RUN || $NO_ALERT; then
    local mode="DRY-RUN"
    $NO_ALERT && ! $DRY_RUN && mode="NO-ALERT"
    echo "[$mode] Title: $title"
    echo "$body" | sed 's/^/  /'
    return 0
  fi
  
  curl -s -d "$body" -H "Title: $title" -H "Priority: $priority" -H "Tags: $tags" \
    "$NTFY_URL" >/dev/null 2>&1 && echo "[✓] Alert sent" || echo "[✗] Send failed"
}

# 4. Save result
save_result() {
  local analysis="$1"
  local ts
  ts=$(date -u +"%Y%m%dT%H%M%SZ")
  echo "$analysis" > "$LOG_DIR/$ts.json"
  echo "[*] Saved: $LOG_DIR/$ts.json"
}

# Main
main() {
  echo "=== Labs Monitor ($(date -u)) ==="
  echo "Model: $MODEL | Since: $SINCE"
  echo ""
  
  local logs analysis
  logs=$(collect_logs)
  
  $VERBOSE && { echo "--- Logs ---"; echo "$logs"; echo "---"; echo ""; }
  
  analysis=$(analyze_logs "$logs")
  
  echo "--- Result ---"
  echo "$analysis"
  echo "---"
  echo ""
  
  save_result "$analysis"
  send_alert "$analysis"
  echo ""
  echo "=== Done ==="
}

main
