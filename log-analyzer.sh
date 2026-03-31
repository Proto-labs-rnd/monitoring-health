#!/bin/bash
# log-analyzer.sh — Analyse de logs Docker sans LLM (grep/awk/sort)
# Usage : ./log-analyzer.sh <logfile> [options]
# Options :
#   --errors-only    Afficher uniquement les erreurs
#   --with-stats     Inclure les statistiques détaillées
#   --timeline       Afficher une timeline des événements
#   --service NAME   Filtrer par service
#   --since TIME     Filtrer depuis une durée (ex: 1h, 30m)

set -euo pipefail

# Colors
RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Args
LOG_FILE="${1:-}"
ERRORS_ONLY=false
WITH_STATS=false
WITH_TIMELINE=false
FILTER_SERVICE=""
FILTER_SINCE=""

# Help
if [[ -z "$LOG_FILE" ]] || [[ "$LOG_FILE" == "-h" ]] || [[ "$LOG_FILE" == "--help" ]]; then
    cat << EOF
Usage: $0 <logfile> [options]

Analyse un fichier de logs Docker et extrait les informations critiques.

Options:
  --errors-only    Afficher uniquement les erreurs et échecs
  --with-stats     Inclure les statistiques détaillées par service
  --timeline       Afficher une timeline des événements
  --service NAME   Filtrer par service (ex: web-api)
  --since TIME     Filtrer depuis une durée (ex: 1h, 30m, 24h)

Exemples:
  $0 /var/log/docker.log
  $0 docker.log --errors-only
  $0 docker.log --service postgres --with-stats
  $0 docker.log --since 1h --timeline

EOF
    exit 0
fi

# Parse options
shift
while [[ $# -gt 0 ]]; do
    case "$1" in
        --errors-only)
            ERRORS_ONLY=true
            shift
            ;;
        --with-stats)
            WITH_STATS=true
            shift
            ;;
        --timeline)
            WITH_TIMELINE=true
            shift
            ;;
        --service)
            FILTER_SERVICE="$2"
            shift 2
            ;;
        --since)
            FILTER_SINCE="$2"
            shift 2
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
done

# Vérifier que le fichier existe
if [[ ! -f "$LOG_FILE" ]]; then
    echo "Error: File not found: $LOG_FILE" >&2
    exit 1
fi

# Fonction pour extraire le timestamp et convertir en durée relative
time_since() {
    local log_time="$1"
    local log_sec=$(date -d "$log_time" +%s 2>/dev/null || echo "0")
    local now_sec=$(date +%s)
    local diff=$((now_sec - log_sec))

    if [[ $diff -lt 60 ]]; then
        echo "${diff}s"
    elif [[ $diff -lt 3600 ]]; then
        echo "$((diff / 60))m"
    elif [[ $diff -lt 86400 ]]; then
        echo "$((diff / 3600))h"
    else
        echo "$((diff / 86400))d"
    fi
}

# Filtre par service
if [[ -n "$FILTER_SERVICE" ]]; then
    WORK_LOG=$(grep "$FILTER_SERVICE" "$LOG_FILE" || true)
else
    WORK_LOG=$(cat "$LOG_FILE")
fi

# Compteurs
TOTAL_LINES=$(echo "$WORK_LOG" | wc -l)
ERROR_COUNT=0
WARN_COUNT=0
CRITICAL_COUNT=0

# Extraction des erreurs
ERRORS=$(echo "$WORK_LOG" | grep -iE "error|failed|refused|lost|timeout|exception|fatal|crash" || true)
ERROR_COUNT=$(echo "$ERRORS" | grep -v "^$" | wc -l)

# Extraction des warnings
WARNINGS=$(echo "$WORK_LOG" | grep -iE "warn|slow|retry|deprecated|high memory|disk space|rate limit" | grep -v -iE "error|failed" || true)
WARN_COUNT=$(echo "$WARNINGS" | grep -v "^$" | wc -l)

# Extraction des erreurs critiques
CRITICAL=$(echo "$WORK_LOG" | grep -iE "OutOfMemory|OOM|segfault|panic|fatal.*error|connection.*refused.*postgres" || true)
CRITICAL_COUNT=$(echo "$CRITICAL" | grep -v "^$" | wc -l)

# Output
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "📊 Log Analysis Report — $LOG_FILE"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# Résumé global
echo "📈 Global Summary:"
echo "   Total lines:     $TOTAL_LINES"
echo -e "   ${RED}Errors:          $ERROR_COUNT${NC}"
echo -e "   ${YELLOW}Warnings:        $WARN_COUNT${NC}"
echo -e "   ${RED}Critical:        $CRITICAL_COUNT${NC}"
echo ""

if [[ "$ERRORS_ONLY" == "true" ]]; then
    # Mode erreurs uniquement
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo -e "${RED}🔴 ERRORS & FAILURES${NC}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""

    if [[ $ERROR_COUNT -eq 0 ]]; then
        echo -e "${GREEN}✓ No errors found${NC}"
    else
        # Erreurs critiques en premier
        if [[ $CRITICAL_COUNT -gt 0 ]]; then
            echo -e "${RED}🚨 CRITICAL ERRORS ($CRITICAL_COUNT)${NC}:"
            echo "$CRITICAL" | head -10 | while IFS= read -r line; do
                echo "   $line"
            done
            if [[ $CRITICAL_COUNT -gt 10 ]]; then
                echo "   ... and $((CRITICAL_COUNT - 10)) more"
            fi
            echo ""
        fi

        # Toutes les erreurs
        echo -e "${RED}❌ ALL ERRORS ($ERROR_COUNT)${NC}:"
        echo "$ERRORS" | head -20 | while IFS= read -r line; do
            echo "   $line"
        done
        if [[ $ERROR_COUNT -gt 20 ]]; then
            echo "   ... and $((ERROR_COUNT - 20)) more"
        fi
    fi

    echo ""
    exit 0
fi

# Erreurs critiques
if [[ $CRITICAL_COUNT -gt 0 ]]; then
    echo -e "${RED}🚨 CRITICAL ERRORS ($CRITICAL_COUNT) — Action Required!${NC}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "$CRITICAL" | head -5 | while IFS= read -r line; do
        echo "   $line"
    done
    if [[ $CRITICAL_COUNT -gt 5 ]]; then
        echo "   ... and $((CRITICAL_COUNT - 5)) more critical errors"
    fi
    echo ""
fi

# Top erreurs par pattern
echo -e "${RED}❌ TOP ERROR PATTERNS${NC}:"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "$ERRORS" | grep -oE "(Connection refused|Timeout|OutOfMemory|Failed to|Cannot |Error:)" | \
    sort | uniq -c | sort -rn | head -5 | while read count pattern; do
    echo "   $count — $pattern"
done
echo ""

# Top warnings
if [[ $WARN_COUNT -gt 0 ]]; then
    echo -e "${YELLOW}⚠️  TOP WARNING PATTERNS${NC}:"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "$WARNINGS" | grep -oE "(high memory|slow query|disk space|retry|deprecated)" | \
        sort | uniq -c | sort -rn | head -5 | while read count pattern; do
        echo "   $count — $pattern"
    done
    echo ""
fi

# Stats par service
if [[ "$WITH_STATS" == "true" ]]; then
    echo -e "${BLUE}📊 STATISTICS BY SERVICE${NC}:"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

    # Extraire les noms de service (format: service[PID]:)
    echo "$WORK_LOG" | grep -oE '\[[0-9]+\]:|[a-z-]+\[[0-9]+\]:' | \
        sed 's/\[.*//g' | sort | uniq -c | sort -rn | while read count service; do
        local pct=$((count * 100 / TOTAL_LINES))
        echo "   $service — $count entries ($pct%)"
    done
    echo ""
fi

# Timeline
if [[ "$WITH_TIMELINE" == "true" ]]; then
    echo -e "${BLUE}⏰ EVENT TIMELINE (last 20 events)${NC}:"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

    # Extraire timestamps et messages, trier par date, prendre les 20 derniers
    echo "$WORK_LOG" | grep -v "^$" | sort -r | head -20 | while IFS= read -r line; do
        local timestamp=$(echo "$line" | awk '{print $1 " " $2}' | cut -d'.' -f1)
        local ago=$(time_since "$timestamp")
        local service=$(echo "$line" | grep -oE '\[[0-9]+\]:|[a-z-]+\[[0-9]+\]:' | sed 's/\[.*//g' | head -1)
        local message=$(echo "$line" | cut -d']' -f2- | sed 's/^: //')

        echo "   [$ago] $service — $message"
    done | tac
    echo ""
fi

# Recommandations
echo -e "${GREEN}💡 RECOMMENDATIONS${NC}:"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
if [[ $CRITICAL_COUNT -gt 0 ]]; then
    echo -e "   ${RED}• ${RED}URGENT: Investigate $CRITICAL_COUNT critical errors${NC}"
fi
if [[ $ERROR_COUNT -gt 10 ]]; then
    echo -e "   ${YELLOW}• Check error patterns above for common issues${NC}"
fi
if echo "$WARNINGS" | grep -qi "disk space"; then
    echo -e "   ${YELLOW}• Disk space warnings detected — consider cleanup${NC}"
fi
if echo "$WARNINGS" | grep -qi "high memory"; then
    echo -e "   ${YELLOW}• High memory usage detected — monitor closely${NC}"
fi
if [[ $CRITICAL_COUNT -eq 0 && $ERROR_COUNT -eq 0 ]]; then
    echo -e "   ${GREEN}• All systems nominal — no critical issues${NC}"
fi
echo ""

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
