#!/bin/bash

# hybrid-monitor.sh — Combined hybrid monitoring with Ollama + fallback provider switching
# Hybrid monitoring: uses Ollama as primary, transparently falls back to alternative provider.
# Unlike single-provider monitors, this combines BOTH providers for resilient 24/7 coverage.
# Usage: ./hybrid-monitor.sh [--duration MINUTES] [--test]

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_DIR="/tmp/hybrid-monitor"
mkdir -p "$LOG_DIR"

# Configuration
DURATION=${1:-60}  # Default 60 minutes
TEST_MODE=false
MODE_CHECK_INTERVAL=10  # Check mode every 10 seconds
MONITOR_INTERVAL=60   # Run full monitoring check every 60 seconds

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --duration)
            DURATION="$2"
            shift 2
            ;;
        --test)
            TEST_MODE=true
            shift
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

# Logging function
log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_DIR/hybrid-monitor.log"
}

# Send ntfy notification
send_ntfy() {
    local level="$1"
    local title="$2"
    local message="$3"
    
    local priority="normal"
    case $level in
        "CRITICAL") priority="high" ;;
        "WARN") priority="normal" ;;
        "OK") priority="low" ;;
    esac
    
    curl -s -H "Content-Type: text/plain" \
         -H "Priority: $priority" \
         -H "Title: $title" \
         -d "$message" \
         "https://ntfy.sh/homelab-alerts" || true
}

# Check Ollama availability
check_ollama() {
    local url="$1"
    local timeout=5
    
    if curl -s --max-time "$timeout" "$url/api/tags" | grep -q "models"; then
        return 0  # Available
    else
        return 1  # Not available
    fi
}

# Get current monitoring mode
get_current_mode() {
    local mode_file="$LOG_DIR/current_mode"
    if [[ -f "$mode_file" ]]; then
        cat "$mode_file"
    else
        echo "ollama"  # Default to Ollama mode
    fi
}

# Set monitoring mode
set_mode() {
    local mode="$1"
    echo "$mode" > "$LOG_DIR/current_mode"
    log "🔄 Monitoring mode set to: $mode"
}

# Run Ollama monitoring
run_ollama_monitor() {
    local mode="$1"
    
    if [[ "$mode" == "ollama" ]]; then
        log "🧠 Running gemma3:1b LLM monitoring..."
        
        # Use the original auto-monitor script with LLM
        if [[ -f "$SCRIPT_DIR/auto-monitor.sh" ]]; then
            cd "$SCRIPT_DIR"
            if ./auto-monitor.sh --dry-run; then
                log "✅ Ollama monitoring test successful"
                return 0
            else
                log "❌ Ollama monitoring test failed"
                return 1
            fi
        else
            log "⚠️  auto-monitor.sh not found, running basic check"
            # Fallback to basic system check
            return 1
        fi
    fi
}

# Run fallback monitoring
run_fallback_monitor() {
    log "📦 Running fallback deterministic monitoring..."
    
    if [[ -f "$SCRIPT_DIR/monitoring-fallback-rules.py" ]]; then
        cd "$SCRIPT_DIR"
        python3 monitoring-fallback-rules.py --duration 1 --interval 30
    else
        log "❌ Fallback monitoring script not found"
        return 1
    fi
}

# Hybrid monitoring loop
hybrid_monitor_loop() {
    local start_time=$(date +%s)
    local end_time=$((start_time + DURATION * 60))
    local mode_check_counter=0
    local current_mode
    
    log "🚀 Starting Hybrid Monitor for ${DURATION} minutes"
    send_ntfy "INFO" "Hybrid Monitor" "Starting ${DURATION} minute monitoring session"
    
    # Initialize mode
    current_mode=$(get_current_mode)
    log "📍 Initial mode: $current_mode"
    
    while [[ $(date +%s) -lt $end_time ]]; do
        local now=$(date +%s)
        local elapsed=$((now - start_time))
        local remaining=$((end_time - now))
        
        # Check for mode changes
        mode_check_counter=$((mode_check_counter + 1))
        if [[ $mode_check_counter -ge $((MODE_CHECK_INTERVAL * 60 / MONITOR_INTERVAL)) ]]; then
            mode_check_counter=0
            
            # Check Ollama availability
            if check_ollama "http://localhost:11434"; then
                local new_mode="ollama"
            elif check_ollama "http://100.120.123.110:11434"; then
                local new_mode="ollama_remote"
            else
                local new_mode="fallback"
            fi
            
            # Switch mode if different
            if [[ "$new_mode" != "$current_mode" ]]; then
                log "🔄 Mode change detected: $current_mode → $new_mode"
                set_mode "$new_mode"
                current_mode="$new_mode"
                
                # Send notification
                send_ntfy "INFO" "Mode Changed" "Monitoring switched to $new_mode"
            fi
        fi
        
        # Run monitoring based on current mode
        log "🔍 Running ${current_mode} monitoring check..."
        
        case "$current_mode" in
            "ollama")
                if run_ollama_monitor "$current_mode"; then
                    log "✅ Ollama monitoring successful"
                else
                    log "❌ Ollama monitoring failed, switching to fallback"
                    set_mode "fallback"
                    current_mode="fallback"
                fi
                ;;
            "ollama_remote")
                log "⚠️  Using remote Ollama (unstable)"
                if check_ollama "http://100.120.123.110:11434"; then
                    log "✅ Remote Ollama available"
                else
                    log "❌ Remote Ollama failed, switching to fallback"
                    set_mode "fallback"
                    current_mode="fallback"
                fi
                ;;
            "fallback")
                if run_fallback_monitor; then
                    log "✅ Fallback monitoring successful"
                else
                    log "⚠️  Fallback monitoring completed with warnings"
                fi
                ;;
        esac
        
        # Log progress
        local elapsed_min=$((elapsed / 60))
        local remaining_min=$((remaining / 60))
        log "⏱️  Progress: ${elapsed_min}/${DURATION} min elapsed, ${remaining_min} min remaining"
        
        # Wait for next cycle
        sleep $MONITOR_INTERVAL
    done
    
    # Final summary
    log "🏁 Hybrid monitoring completed"
    local final_mode=$(get_current_mode)
    send_ntfy "INFO" "Monitoring Complete" "Session ended. Final mode: $final_mode"
    
    # Generate summary report
    cat << EOF > "$LOG_DIR/final-summary.txt"
HYBRID MONITORING SUMMARY
========================
Duration: ${DURATION} minutes
Start Time: $(date -d "@$start_time" '+%Y-%m-%d %H:%M:%S')
End Time: $(date -d "@$end_time" '+%Y-%m-%d %H:%M:%S')
Final Mode: $final_mode
Log File: $LOG_DIR/hybrid-monitor.log

Health Status Check:
EOF
    
    # Check current health
    if check_ollama "http://localhost:11434"; then
        echo "✅ Local Ollama: Available" >> "$LOG_DIR/final-summary.txt"
    else
        echo "❌ Local Ollama: Not available" >> "$LOG_DIR/final-summary.txt"
    fi
    
    if check_ollama "http://100.120.123.110:11434"; then
        echo "✅ Remote Ollama: Available" >> "$LOG_DIR/final-summary.txt"
    else
        echo "❌ Remote Ollama: Not available" >> "$LOG_DIR/final-summary.txt"
    fi
    
    cat "$LOG_DIR/final-summary.txt"
}

# Test mode
if [[ "$TEST_MODE" == true ]]; then
    log "🧪 Running in test mode..."
    
    # Test Ollama availability
    if check_ollama "http://localhost:11434"; then
        log "✅ Local Ollama available"
    else
        log "❌ Local Ollama not available"
    fi
    
    if check_ollama "http://100.120.123.110:11434"; then
        log "✅ Remote Ollama available"
    else
        log "❌ Remote Ollama not available"
    fi
    
    # Test fallback monitoring
    log "🔄 Testing fallback monitoring..."
    if [[ -f "$SCRIPT_DIR/monitoring-fallback-rules.py" ]]; then
        python3 "$SCRIPT_DIR/monitoring-fallback-rules.py" --duration 1 --interval 30
        log "✅ Fallback monitoring test completed"
    else
        log "❌ Fallback monitoring script not found"
    fi
    
    exit 0
fi

# Start monitoring
hybrid_monitor_loop