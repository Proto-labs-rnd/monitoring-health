#!/bin/bash
# pull-ollama-models-cortex.sh - Pull Ollama models on cortex
# Usage: bash pull-ollama-models-cortex.sh

set -euo pipefail

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

echo "=== Pulling Ollama Models on Cortex ==="
echo ""

MODELS=(
    "phi3:mini"
    "qwen3.5:4b"
    "nomic-embed-text"
    "llama3.2:3b"
)

TOTAL_SIZE=0

for model in "${MODELS[@]}"; do
    echo -e "${BLUE}Pulling ${model}...${NC}"
    docker exec ollama ollama pull "$model"

    if [ $? -eq 0 ]; then
        echo -e "${GREEN}✅ ${model} pulled successfully${NC}"
    else
        echo -e "${YELLOW}⚠️  Failed to pull ${model}${NC}"
    fi
    echo ""
done

echo "=== Verification ==="
docker exec ollama ollama list

echo ""
echo "=== Done ==="
