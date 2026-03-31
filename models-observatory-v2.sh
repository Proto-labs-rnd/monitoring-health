#!/usr/bin/env bash
#
# Models Observatory v2 - Catalogue des modèles agentic avec métadonnées enrichies
# Supporte Cloud, Local, Hybrid avec coûts, latences, et cas d'usage
#

set -euo pipefail

# Configuration
OBSERVATORY_DIR="${HOME}/.openclaw/workspace-labs/observatory"
RESULTS_DIR="${OBSERVATORY_DIR}/results"
CATALOG="${OBSERVATORY_DIR}/catalog-v2.json"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# Create directories
mkdir -p "${RESULTS_DIR}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

log() { echo -e "${BLUE}[OBS]${NC} $*"; }
success() { echo -e "${GREEN}[OK]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
error() { echo -e "${RED}[ERR]${NC} $*"; }
info() { echo -e "${CYAN}[INFO]${NC} $*"; }

# Initialize catalog v2 avec structure enrichie
init_catalog() {
    if [[ ! -f "${CATALOG}" ]]; then
        log "Création du catalogue v2 à ${CATALOG}"
        cat > "${CATALOG}" << 'EOF'
{
  "version": "2.0",
  "last_updated": null,
  "categories": {
    "cloud": "Modèles accessibles via API (OpenAI, Anthropic, Z.ai, OpenRouter)",
    "local": "Modèles exécutés localement (Ollama, llamafile)",
    "hybrid": "Modèles disponibles dans les deux modes"
  },
  "models": {}
}
EOF
        success "Catalogue initialisé"
    else
        info "Catalogue existe déjà à ${CATALOG}"
    fi
}

# Register a model with enriched metadata
register_model() {
    local model_id="$1"
    local provider="$2"
    local category="${3:-cloud}"
    local description="${4:-}"
    local cost_per_m_tokens="${5:-N/A}"
    local typical_latency="${6:-N/A}"
    local optimized_openclaw="${7:-false}"
    local self_improvement="${8:-false}"
    local size_gb="${9:-N/A}"

    log "Enregistrement du modèle: ${model_id}"
    log "  Provider: ${provider}"
    log "  Catégorie: ${category}"

    if ! command -v jq &>/dev/null; then
        error "jq requis pour mettre à jour le catalogue"
        return 1
    fi

    tmp=$(mktemp)
    jq --arg id "$model_id" \
       --arg provider "$provider" \
       --arg category "$category" \
       --arg desc "$description" \
       --arg cost "$cost_per_m_tokens" \
       --arg latency "$typical_latency" \
       --arg opt_openclaw "$optimized_openclaw" \
       --arg self_imp "$self_improvement" \
       --arg size "$size_gb" \
       --arg timestamp "$(date -Iseconds)" \
       '.models[$id] = {
           provider: $provider,
           category: $category,
           description: $desc,
           cost_per_m_tokens: $cost,
           typical_latency: $latency,
           optimized_for_openclaw: ($opt_openclaw == "true"),
           self_improvement: ($self_imp == "true"),
           size_gb: $size,
           registered_at: $timestamp,
           benchmarks: [],
           notes: []
       } | .last_updated = $timestamp' \
       "${CATALOG}" > "$tmp"

    if mv "$tmp" "${CATALOG}"; then
        success "Modèle ${model_id} enregistré avec succès"
    else
        error "Erreur lors de l'enregistrement"
        return 1
    fi
}

# Add a note to a model
add_note() {
    local model_id="$1"
    local note="$2"

    if ! command -v jq &>/dev/null; then
        error "jq requis"
        return 1
    fi

    tmp=$(mktemp)
    jq --arg id "$model_id" \
       --arg note "$note" \
       --arg timestamp "$(date -Iseconds)" \
       '.models[$id].notes += [{text: $note, added_at: $timestamp}] | .last_updated = $timestamp' \
       "${CATALOG}" > "$tmp"

    mv "$tmp" "${CATALOG}"
    success "Note ajoutée à ${model_id}"
}

# List models with filters
list_models() {
    local filter="${1:-all}"  # all, cloud, local, hybrid, openclaw, self-improving

    log "Catalogue des modèles (filtre: ${filter}):"

    if ! command -v jq &>/dev/null; then
        error "jq requis"
        return 1
    fi

    case "$filter" in
        cloud|local|hybrid)
            jq -r --arg cat "$filter" \
               '.models | to_entries[] | select(.value.category == $cat) |
                "- \(.key) [\(.value.provider)] \(.value.description // "")"' \
               "${CATALOG}"
            ;;
        openclaw)
            jq -r '.models | to_entries[] | select(.value.optimized_for_openclaw == true) |
                "- \(.key) [\(.value.provider)] \(.value.description // "")"' \
               "${CATALOG}"
            ;;
        self-improving|self_improving)
            jq -r '.models | to_entries[] | select(.value.self_improvement == true) |
                "- \(.key) [\(.value.provider)] \(.value.description // "")"' \
               "${CATALOG}"
            ;;
        all)
            jq -r '.models | to_entries[] |
                "- \(.key) [\(.value.provider)/\(.value.category)] \(.value.description // "")"' \
               "${CATALOG}"
            ;;
        *)
            error "Filtre inconnu: ${filter}"
            return 1
            ;;
    esac
}

# Show detailed info for a model
show_model() {
    local model_id="$1"

    log "Détails du modèle: ${model_id}"

    if ! command -v jq &>/dev/null; then
        error "jq requis"
        return 1
    fi

    jq --arg id "$model_id" '.models[$id]' "${CATALOG}"
}

# Generate recommendations by use case
recommend() {
    local use_case="${1:-general}"

    log "Recommandations pour cas d'usage: ${use_case}"

    case "$use_case" in
        general)
            info "Modèles recommandés pour usage général:"
            info "  - GLM-4.7 (Z.ai): Bon rapport coût/perf, default OpenClaw"
            info "  - Claude Sonnet 4.6: Meilleure qualité, plus coûteux"
            info "  - llama3.2:3b (Ollama): Local, gratuit, 3B params"
            ;;
        local)
            info "Modèles recommandés pour usage local (offline, privacy):"
            info "  - llama3.2:3b: Bon compromis taille/perf"
            info "  - phi3:mini: 3.8B, bonne performance"
            info "  - gemma2:2b: Ultra léger (~2GB)"
            ;;
        openclaw)
            info "Modèles optimisés pour OpenClaw:"
            info "  - GLM-5-Turbo: Spécifiquement optimisé (à tester)"
            info "  - GLM-4.7: Proven, déjà en production"
            ;;
        self-improvement)
            info "Modèles avec capacités d'auto-amélioration:"
            info "  - MiniMax-M2.7: Via Ollama Cloud (à évaluer)"
            info "  - Claude Sonnet 4: Bonnes capacités réflexives"
            ;;
        *)
            error "Cas d'usage inconnu: ${use_case}"
            return 1
            ;;
    esac
}

# Seed catalog with known models (2026-03)
seed_catalog() {
    log "Peuplement du catalogue avec les modèles connus (2026-03)"

    # Cloud Models
    register_model "claude-sonnet-4.6" "anthropic" "cloud" \
        "Meilleur modèle agentic, 86.9% PinchBench" \
        "\$3.00" "500-800ms" "false" "true" "N/A"

    register_model "gpt-4.6" "openai" "cloud" \
        "Modèle OpenAI équilibré" \
        "\$2.50" "400-600ms" "false" "true" "N/A"

    register_model "glm-4.7" "z.ai" "cloud" \
        "Modèle Z.ai, bon rapport coût/perf, default OpenClaw" \
        "\$0.40" "300-500ms" "false" "false" "N/A"

    register_model "glm-5-turbo" "z.ai" "cloud" \
        "Modèle Z.ai optimisé pour OpenClaw (à tester)" \
        "N/A" "N/A" "true" "true" "N/A"

    register_model "kimik2.5" "openrouter" "cloud" \
        "Modèle Moonshot AI amélioré" \
        "\$0.50" "400-700ms" "false" "true" "N/A"

    # Local Models (Ollama)
    register_model "llama3.2:3b" "ollama" "local" \
        "Llama 3.2 3B paramètres, bon compromis" \
        "0.00" "2-5s" "false" "false" "~2GB"

    register_model "phi3:mini" "ollama" "local" \
        "Phi-3 Mini 3.8B paramètres, bonne performance" \
        "0.00" "1.5-3s" "false" "false" "~2.3GB"

    register_model "gemma2:2b" "ollama" "local" \
        "Gemma 2 2B paramètres, ultra léger" \
        "0.00" "1-2s" "false" "false" "~1.6GB"

    register_model "qwen2:0.5b" "ollama" "local" \
        "Qwen 2 0.5B paramètres, très léger mais qualité limitée" \
        "0.00" "0.5-1s" "false" "false" "~300MB"

    # Hybrid / Cloud-Ollama
    register_model "minimax-m2.7" "ollama-cloud" "hybrid" \
        "MiniMax M2.7 via Ollama Cloud, capacités self-improvement (à évaluer)" \
        "N/A" "N/A" "false" "true" "N/A"

    # Plugins / Tools
    register_model "nemoclaw" "nvidia" "cloud" \
        "Plugin NVIDIA pour installation sécurisée OpenClaw (outil, pas modèle)" \
        "N/A" "N/A" "true" "false" "N/A"

    success "Catalogue peuplé avec 12 modèles"
}

# Export catalog as markdown doc
export_markdown() {
    local output_file="${1:-${OBSERVATORY_DIR}/CATALOG.md}"

    log "Export du catalogue vers Markdown: ${output_file}"

    if ! command -v jq &>/dev/null; then
        error "jq requis"
        return 1
    fi

    cat > "${output_file}" << 'HEADER'
# Models Observatory — Catalogue 2026

Dernière mise à jour: 
HEADER

    # Append timestamp
    echo "Dernière mise à jour: $(jq -r '.last_updated // "N/A"' "${CATALOG}")" >> "${output_file}"
    echo "" >> "${output_file}"

    # Cloud models
    echo "## ☁️ Cloud Models" >> "${output_file}"
    echo "" >> "${output_file}"
    jq -r '.models | to_entries[] | select(.value.category == "cloud") |
        "### \(.key)\n- **Provider**: \(.value.provider)\n- **Description**: \(.value.description // "N/A")\n- **Coût**: \(.value.cost_per_m_tokens // "N/A") / 1M tokens\n- **Latence**: \(.value.typical_latency // "N/A")\n- **Optimisé OpenClaw**: \(.value.optimized_for_openclaw // false)\n- **Self-improvement**: \(.value.self_improvement // false)\n"' \
        "${CATALOG}" >> "${output_file}"

    # Local models
    echo "## 🏠 Local Models (Ollama)" >> "${output_file}"
    echo "" >> "${output_file}"
    jq -r '.models | to_entries[] | select(.value.category == "local") |
        "### \(.key)\n- **Provider**: \(.value.provider)\n- **Description**: \(.value.description // "N/A")\n- **Taille**: \(.value.size_gb // "N/A")\n- **Latence**: \(.value.typical_latency // "N/A")\n"' \
        "${CATALOG}" >> "${output_file}"

    # Hybrid models
    echo "## 🔄 Hybrid / Cloud-Ollama" >> "${output_file}"
    echo "" >> "${output_file}"
    jq -r '.models | to_entries[] | select(.value.category == "hybrid") |
        "### \(.key)\n- **Provider**: \(.value.provider)\n- **Description**: \(.value.description // "N/A")\n- **Self-improvement**: \(.value.self_improvement // false)\n"' \
        "${CATALOG}" >> "${output_file}"

    success "Catalogue exporté vers ${output_file}"
}

# Main command dispatcher
case "${1:-help}" in
    init)
        init_catalog
        ;;
    seed)
        init_catalog
        seed_catalog
        ;;
    register)
        if [[ $# -lt 3 ]]; then
            error "Usage: $0 register <model_id> <provider> [category] [description] [cost] [latency] [openclaw_opt] [self_imp] [size_gb]"
            exit 1
        fi
        init_catalog
        register_model "$2" "$3" "${4:-cloud}" "${5:-}" "${6:-N/A}" "${7:-N/A}" "${8:-false}" "${9:-false}" "${10:-N/A}"
        ;;
    note)
        if [[ $# -lt 3 ]]; then
            error "Usage: $0 note <model_id> <note_text>"
            exit 1
        fi
        add_note "$2" "$3"
        ;;
    list)
        init_catalog
        list_models "${2:-all}"
        ;;
    show)
        if [[ $# -lt 2 ]]; then
            error "Usage: $0 show <model_id>"
            exit 1
        fi
        init_catalog
        show_model "$2"
        ;;
    recommend)
        recommend "${2:-general}"
        ;;
    export)
        init_catalog
        export_markdown "${2:-}"
        ;;
    *)
        cat << 'HELP'
Models Observatory v2 - Catalogue des modèles agentic

Usage:
  models-observatory-v2.sh init                      Initialiser le catalogue
  models-observatory-v2.sh seed                      Peupler avec modèles connus
  models-observatory-v2.sh register <model> <provider> [catégorie] [desc] [coût] [latence] [openclaw_opt] [self_imp] [taille]
  models-observatory-v2.sh note <model> <note>       Ajouter une note
  models-observatory-v2.sh list [filtre]             Lister (all|cloud|local|hybrid|openclaw|self-improving)
  models-observatory-v2.sh show <model>              Détails d'un modèle
  models-observatory-v2.sh recommend [cas]           Recommandations (general|local|openclaw|self-improvement)
  models-observatory-v2.sh export [fichier]          Exporter en Markdown

Catégories:
  cloud    - Modèles accessibles via API
  local    - Modèles exécutés localement
  hybrid   - Disponible dans les deux modes

Exemples:
  models-observatory-v2.sh init
  models-observatory-v2.sh seed
  models-observatory-v2.sh list cloud
  models-observatory-v2.sh show glm-4.7
  models-observatory-v2.sh recommend local
  models-observatory-v2.sh export catalogue.md
HELP
        ;;
esac
