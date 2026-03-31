#!/bin/bash
# ollama-install.sh - Installation script for Ollama on synapse
# Author: Proto 🧪
# Date: 2026-03-19

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Functions
log_info() {
    echo -e "${GREEN}[INFO]${NC} $*"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $*"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $*"
    exit 1
}

# Check if running as root
if [ "$EUID" -eq 0 ]; then
    log_error "Please don't run as root. Ollama will be installed for the current user."
fi

# System check
log_info "Checking system requirements..."

# Architecture
ARCH=$(uname -m)
log_info "Architecture: $ARCH"

if [[ "$ARCH" != "x86_64" && "$ARCH" != "aarch64" ]]; then
    log_error "Unsupported architecture: $ARCH"
fi

# RAM check
TOTAL_RAM_KB=$(grep MemTotal /proc/meminfo | awk '{print $2}')
TOTAL_RAM_GB=$((TOTAL_RAM_KB / 1024 / 1024))

log_info "Total RAM: ${TOTAL_RAM_GB}GB"

if [ $TOTAL_RAM_GB -lt 6 ]; then
    log_warn "RAM is below recommended minimum (6GB). You may experience issues with 3B models."
fi

# Disk space check
AVAILABLE_DISK=$(df -h ~ | awk 'NR==2{print $4}')
AVAILABLE_DISK_GB=$(df -BG ~ | awk 'NR==2{print $4}' | sed 's/G//')

log_info "Available disk space: ${AVAILABLE_DISK}"

if [ $AVAILABLE_DISK_GB -lt 10 ]; then
    log_warn "Disk space is below recommended minimum (10GB)"
fi

# Check if Ollama is already installed
if command -v ollama &> /dev/null; then
    log_info "Ollama is already installed: $(ollama --version)"
    read -p "Do you want to reinstall? [y/N] " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_info "Exiting..."
        exit 0
    fi
    log_warn "Removing existing Ollama installation..."
    sudo systemctl stop ollama 2>/dev/null || true
    sudo systemctl disable ollama 2>/dev/null || true
    sudo rm -f /usr/local/bin/ollama
    sudo rm -f /etc/systemd/system/ollama.service
fi

# Install Ollama
log_info "Installing Ollama..."
curl -fsSL https://ollama.com/install.sh | sh

# Verify installation
if ! command -v ollama &> /dev/null; then
    log_error "Ollama installation failed!"
fi

log_info "Ollama installed successfully: $(ollama --version)"

# Start service
log_info "Starting Ollama service..."
sudo systemctl start ollama
sudo systemctl enable ollama

# Wait for service to be ready
sleep 5

# Check service status
if systemctl is-active --quiet ollama; then
    log_info "Ollama service is running"
else
    log_error "Ollama service failed to start. Check: sudo journalctl -u ollama"
fi

# Test API
log_info "Testing API..."
if curl -sf http://localhost:11434/api/tags > /dev/null; then
    log_info "API is responding on http://localhost:11434"
else
    log_warn "API test failed. The service may still be starting..."
fi

# Model recommendations
log_info ""
log_info "=========================================="
log_info "Installation complete!"
log_info "=========================================="
log_info ""
log_info "Next steps:"
log_info "  1. Install models:"
log_info "     ollama pull llama3.2:3b"
log_info "     ollama pull phi3:mini"
log_info ""
log_info "  2. Test generation:"
log_info "     ollama run llama3.2:3b 'Hello, world!'"
log_info ""
log_info "  3. Check service status:"
log_info "     sudo systemctl status ollama"
log_info ""
log_info "  4. View logs:"
log_info "     sudo journalctl -u ollama -f"
log_info ""
log_info "  5. Configure authentication (see DEPLOY.md)"
log_info ""
log_info "For more information, see: experiments/2026-03-19-ollama-as-a-service/DEPLOY.md"
