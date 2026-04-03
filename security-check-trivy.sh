#!/bin/bash
# Check Trivy installation for compromised versions
# Vérifie que Trivy n'est pas installé ou n'utilise pas une version compromise
# Usage: ./tools/security-check-trivy.sh [--verbose]

# Configuration
COMPROMISED_VERSIONS=("v0.69.4" "0.69.4")
SAFE_PREFIX="[✅ SAFE]"
WARN_PREFIX="[⚠️  WARN]"
CRIT_PREFIX="[🚨 CRITICAL]"
VERBOSE=${VERBOSE:-0}
declare -a INSTALLATIONS=()

# Logging functions
log_info() { echo "$SAFE_PREFIX $*"; }
log_warn() { echo "$WARN_PREFIX $*"; }
log_crit() { echo "$CRIT_PREFIX $*"; }
log_debug() { [[ $VERBOSE -eq 1 ]] && echo "[DEBUG] $*"; }

# Check if trivy is installed on a host
check_trivy_installed() {
    local host=$1
    local output=""

    log_debug "Checking Trivy on $host..."

    if [[ $host == "localhost" ]]; then
        if which trivy >/dev/null 2>&1; then
            output=$(trivy --version 2>/dev/null | head -1)
            echo "localhost|$output"
            return 0
        fi
    else
        output=$(ssh "$host" "which trivy >/dev/null 2>&1 && trivy --version 2>/dev/null | head -1" 2>/dev/null || echo "")
        if [[ -n "$output" ]]; then
            echo "$host|$output"
            return 0
        fi
    fi

    return 1
}

# Check if version is compromised
check_version_compromised() {
    local version=$1
    for bad_ver in "${COMPROMISED_VERSIONS[@]}"; do
        if [[ "$version" == *"$bad_ver"* ]]; then
            return 0
        fi
    done
    return 1
}

# Check Trivy in Docker containers
check_docker_containers() {
    log_debug "Checking Docker containers for Trivy..."

    if ! docker ps >/dev/null 2>&1; then
        log_debug "Docker not available"
        return 1
    fi

    local containers=$(docker ps --format "{{.Names}}" 2>/dev/null)

    for container in $containers; do
        local trivy_path=$(docker exec "$container" which trivy 2>/dev/null || echo "")
        if [[ -n "$trivy_path" ]]; then
            local version=$(docker exec "$container" trivy --version 2>/dev/null | head -1 || echo "unknown")
            echo "container:$container|$version"
        fi
    done

    return 1  # Return 1 if none found
}

# Main check
main() {
    local issues=0

    # Parse arguments
    [[ "${1:-}" == "--verbose" || "${1:-}" == "-v" ]] && VERBOSE=1

    echo "=== Trivy Security Check ==="
    echo "Checking for compromised versions: ${COMPROMISED_VERSIONS[*]}"
    echo ""

    # Collect all installations
    mapfile -t INSTALLATIONS < <(
        {
            check_trivy_installed "localhost" || true
            check_trivy_installed "synapse" || true
            check_docker_containers || true
        } | grep -v '^$'
    )

    # If no Trivy found
    if [[ ${#INSTALLATIONS[@]} -eq 0 ]]; then
        log_info "Trivy not installed anywhere on the homelab"
        echo ""
        echo "Status: SAFE (no installation found)"
        return 0
    fi

    # Check versions
    echo "Found ${#INSTALLATIONS[@]} Trivy installation(s):"
    for installation in "${INSTALLATIONS[@]}"; do
        IFS='|' read -r location version <<< "$installation"

        echo "  - $location: $version"

        if check_version_compromised "$version"; then
            log_crit "COMPROMISED VERSION DETECTED at $location: $version"
            ((issues++))
        else
            log_info "Version appears safe: $version"
        fi
    done

    echo ""
    if [[ $issues -gt 0 ]]; then
        log_crit "Found $issues compromised installation(s)! Immediate action required."
        echo ""
        echo "Recommended actions:"
        echo "  1. Uninstall compromised version immediately"
        echo "  2. Install latest safe version from https://github.com/aquasecurity/trivy"
        echo "  3. Run full system scan for any suspicious activity"
        return 1
    else
        log_info "All installed versions appear safe"
        echo "Status: SAFE (versions verified)"
        return 0
    fi
}

main "$@"
