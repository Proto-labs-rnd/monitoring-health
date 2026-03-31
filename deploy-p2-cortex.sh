#!/bin/bash
# deploy-p2-cortex.sh - Deploy RAG Stack on cortex and run tests
# Usage: bash deploy-p2-cortex.sh

set -euo pipefail

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
RED='\033[0;31m'
NC='\033[0m'

echo "=== P2 Deployment on Cortex ==="
echo ""

# Step 1: Verify models
echo -e "${BLUE}Step 1: Verifying Ollama models...${NC}"
docker exec ollama ollama list
echo ""

# Step 2: Stop existing RAG Stack if running
echo -e "${BLUE}Step 2: Stopping existing RAG Stack...${NC}"
cd /home/orion/.openclaw/workspace-labs/experiments/2026-03-23-p2-rag-stack-fix
docker compose -f docker-compose-cortex.yml down 2>/dev/null || true
echo ""

# Step 3: Build and start RAG Stack
echo -e "${BLUE}Step 3: Building and starting RAG Stack...${NC}"
docker compose -f docker-compose-cortex.yml up -d --build
echo ""

# Step 4: Wait for health check
echo -e "${BLUE}Step 4: Waiting for services to be healthy...${NC}"
sleep 15
echo ""

# Step 5: Health check
echo -e "${BLUE}Step 5: Health check...${NC}"
HEALTH_RESPONSE=$(curl -s http://localhost:8081/health)
if echo "$HEALTH_RESPONSE" | grep -q "healthy"; then
    echo -e "${GREEN}✅ Health check passed${NC}"
    echo "$HEALTH_RESPONSE" | jq .
else
    echo -e "${RED}❌ Health check failed${NC}"
    echo "$HEALTH_RESPONSE"
    exit 1
fi
echo ""

# Step 6: Create test document
echo -e "${BLUE}Step 6: Creating test document...${NC}"
cat > /tmp/test-homelab.md <<'EOF'
# Homelab Infrastructure Guide

## Docker Best Practices

- Use docker-compose for multi-container applications
- Always tag your images with version numbers
- Use .dockerignore to exclude unnecessary files from build context
- Set resource limits (CPU, memory) to prevent container runaway

## Monitoring Stack

- Prometheus for metrics collection
- Grafana for visualization and dashboards
- ntfy for mobile alerts and notifications

## Backup Strategy

- Daily automated backups to NAS
- Weekly off-site backups to cloud storage
- Test restoration procedures monthly
EOF
echo -e "${GREEN}✅ Test document created${NC}"
echo ""

# Step 7: Ingest document
echo -e "${BLUE}Step 7: Ingesting test document...${NC}"
INGEST_RESPONSE=$(curl -s -X POST \
  -F "file=@/tmp/test-homelab.md" \
  http://localhost:8081/ingest)

if echo "$INGEST_RESPONSE" | grep -q "success"; then
    echo -e "${GREEN}✅ Ingestion successful${NC}"
    echo "$INGEST_RESPONSE" | jq .
else
    echo -e "${RED}❌ Ingestion failed${NC}"
    echo "$INGEST_RESPONSE"
    docker compose -f docker-compose-cortex.yml logs
    exit 1
fi
echo ""

# Step 8: Query test
echo -e "${BLUE}Step 8: Testing RAG query...${NC}"
sleep 2
QUERY_RESPONSE=$(curl -s -X POST \
  -H "Content-Type: application/json" \
  -d '{"query": "What are the Docker best practices?"}' \
  http://localhost:8081/query)

if echo "$QUERY_RESPONSE" | grep -q "answer"; then
    echo -e "${GREEN}✅ Query successful${NC}"
    echo "$QUERY_RESPONSE" | jq .
else
    echo -e "${RED}❌ Query failed${NC}"
    echo "$QUERY_RESPONSE"
    docker compose -f docker-compose-cortex.yml logs rag-api
    exit 1
fi
echo ""

# Step 9: Stats check
echo -e "${BLUE}Step 9: Checking collection stats...${NC}"
STATS_RESPONSE=$(curl -s http://localhost:8081/stats)
echo "$STATS_RESPONSE" | jq .
echo ""

echo "=== P2 Deployment Complete ==="
echo -e "${GREEN}✅ RAG Stack deployed and tested on cortex${NC}"
echo ""
echo "Next step: Run Qwen3.5:4b benchmarks"
echo "Command: bash /home/orion/.openclaw/workspace-labs/tools/benchmark-qwen35-final.sh"
