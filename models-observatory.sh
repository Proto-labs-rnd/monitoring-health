#!/usr/bin/env bash
#
# Models Observatory - Benchmark LLM models for the homelab
# Tests local (Ollama) and remote (OpenClaw, NVIDIA, GLM) models
#

set -euo pipefail

# Configuration
OBSERVATORY_DIR="${HOME}/.openclaw/workspace-labs/observatory"
RESULTS_DIR="${OBSERVATORY_DIR}/results"
CATALOG="${OBSERVATORY_DIR}/catalog.json"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# Create directories
mkdir -p "${RESULTS_DIR}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log() { echo -e "${BLUE}[OBS]${NC} $*"; }
success() { echo -e "${GREEN}[OK]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
error() { echo -e "${RED}[ERR]${NC} $*"; }

# Initialize catalog
init_catalog() {
    if [[ ! -f "${CATALOG}" ]]; then
        log "Creating catalog at ${CATALOG}"
        cat > "${CATALOG}" << 'EOF'
{
  "models": {},
  "last_updated": null,
  "benchmarks": []
}
EOF
    fi
}

# Register a model in the catalog
register_model() {
    local model_id="$1"
    local provider="$2"
    local endpoint="${3:-}"
    local description="${4:-}"

    log "Registering model: ${model_id} (provider: ${provider})"

    # Use jq to update catalog
    if command -v jq &>/dev/null; then
        tmp=$(mktemp)
        jq --arg id "$model_id" \
           --arg provider "$provider" \
           --arg endpoint "$endpoint" \
           --arg desc "$description" \
           --arg timestamp "$(date -Iseconds)" \
           '.models[$id] = {
               provider: $provider,
               endpoint: $endpoint,
               description: $desc,
               registered_at: $timestamp,
               benchmarks: []
           } | .last_updated = $timestamp' \
           "${CATALOG}" > "$tmp"
        mv "$tmp" "${CATALOG}"
    else
        warn "jq not found, using fallback (catalog will not be pretty)"
        echo "Model ${model_id} registered but jq needed for proper catalog updates"
    fi
}

# Test a model with a simple prompt
test_model() {
    local model_id="$1"
    local provider="$2"
    local prompt="${3:-What is 2+2? Reply with just the number.}"

    log "Testing model: ${model_id}"
    log "Prompt: ${prompt}"

    local result_file="${RESULTS_DIR}/${model_id}_${TIMESTAMP}.json"
    local start_time end_time duration latency

    start_time=$(date +%s.%N)

    case "$provider" in
        ollama)
            # Test Ollama model
            if ! command -v ollama &>/dev/null; then
                error "ollama not found"
                return 1
            fi

            # Capture response and time
            response=$(ollama run "$model_id" "$prompt" 2>&1)
            end_time=$(date +%s.%N)
            ;;
        openclaw)
            # Test OpenClaw via API (if available)
            warn "OpenClaw direct testing not yet implemented"
            return 1
            ;;
        openai|anthropic|*)
            # Generic OpenAI-compatible API
            warn "API testing not yet implemented"
            return 1
            ;;
    esac

    duration=$(echo "$end_time - $start_time" | bc)
    latency_ms=$(echo "$duration * 1000" | bc)

    log "Response: ${response}"
    log "Latency: ${latency_ms}ms"

    # Save result
    cat > "${result_file}" << EOF
{
  "model_id": "${model_id}",
  "provider": "${provider}",
  "timestamp": "$(date -Iseconds)",
  "prompt": "${prompt}",
  "response": $(echo "$response" | jq -Rs .),
  "duration_seconds": ${duration},
  "latency_ms": ${latency_ms},
  "success": $([ -n "$response" ] && echo "true" || echo "false")
}
EOF

    success "Result saved to ${result_file}"

    # Update catalog
    if command -v jq &>/dev/null; then
        tmp=$(mktemp)
        jq --arg id "$model_id" \
           --arg result_file "$result_file" \
           '.models[$id].benchmarks += [$result_file]' \
           "${CATALOG}" > "$tmp"
        mv "$tmp" "${CATALOG}"
    fi
}

# List all registered models
list_models() {
    log "Registered models in catalog:"
    if command -v jq &>/dev/null; then
        jq -r '.models | to_entries[] | "- \(.key) (\(.value.provider))"' "${CATALOG}"
    else
        grep -o '"[^"]*"' "${CATALOG}" | head -20
    fi
}

# Show benchmark history for a model
show_history() {
    local model_id="$1"

    log "Benchmark history for ${model_id}:"

    if command -v jq &>/dev/null; then
        local benchmarks
        benchmarks=$(jq -r --arg id "$model_id" '.models[$id].benchmarks[]' "${CATALOG}")

        for result_file in $benchmarks; do
            if [[ -f "$result_file" ]]; then
                local timestamp latency
                timestamp=$(jq -r '.timestamp' "$result_file")
                latency=$(jq -r '.latency_ms' "$result_file")
                echo "  ${timestamp} - ${latency}ms"
            fi
        done
    fi
}

# Main command dispatcher
case "${1:-help}" in
    init)
        init_catalog
        success "Observatory initialized at ${OBSERVATORY_DIR}"
        ;;
    register)
        if [[ $# -lt 3 ]]; then
            error "Usage: $0 register <model_id> <provider> [endpoint] [description]"
            exit 1
        fi
        init_catalog
        register_model "$2" "$3" "${4:-}" "${5:-}"
        ;;
    test)
        if [[ $# -lt 2 ]]; then
            error "Usage: $0 test <model_id> [prompt]"
            exit 1
        fi
        init_catalog
        # Get provider from catalog
        provider=$(jq -r --arg id "$2" '.models[$id].provider' "${CATALOG}" 2>/dev/null)
        if [[ "$provider" == "null" ]]; then
            error "Model $2 not found in catalog. Register it first."
            exit 1
        fi
        test_model "$2" "$provider" "${3:-}"
        ;;
    list)
        init_catalog
        list_models
        ;;
    history)
        if [[ $# -lt 2 ]]; then
            error "Usage: $0 history <model_id>"
            exit 1
        fi
        init_catalog
        show_history "$2"
        ;;
    *)
        cat << 'HELP'
Models Observatory - Benchmark LLM models

Usage:
  models-observatory.sh init                     Initialize catalog
  models-observatory.sh register <model> <provider> [endpoint] [desc]
  models-observatory.sh test <model> [prompt]    Test a model
  models-observatory.sh list                     List registered models
  models-observatory.sh history <model>          Show benchmark history

Providers:
  ollama    - Local Ollama models
  openclaw  - OpenClaw gateway (TBD)
  openai    - OpenAI API (TBD)
  anthropic - Anthropic API (TBD)

Examples:
  models-observatory.sh register llama3.2 ollama "" "Llama 3.2 3B"
  models-observatory.sh test llama3.2 "What is 2+2?"
  models-observatory.sh list
HELP
        ;;
esac
