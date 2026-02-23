#!/usr/bin/env bash
#
# TOADSTAR Setup Script
# Generates certificates, builds Docker images, and starts the stack
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

log_info() { echo -e "${GREEN}[INFO]${NC} $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*"; }
log_step() { echo -e "\n${CYAN}${BOLD}=== $* ===${NC}\n"; }

# ============================================================
# Pre-flight checks
# ============================================================
log_step "Pre-flight Checks"

# Check Docker
if ! command -v docker &> /dev/null; then
    log_error "Docker is not installed. Please install Docker first."
    exit 1
fi
log_info "Docker found: $(docker --version)"

# Check Docker Compose (v2)
if docker compose version &> /dev/null; then
    COMPOSE_CMD="docker compose"
    log_info "Docker Compose found: $(docker compose version --short 2>/dev/null || echo 'v2')"
elif command -v docker-compose &> /dev/null; then
    COMPOSE_CMD="docker-compose"
    log_info "Docker Compose found: $(docker-compose --version)"
else
    log_error "Docker Compose is not installed."
    exit 1
fi

# Check OpenSSL
if ! command -v openssl &> /dev/null; then
    log_error "OpenSSL is not installed. Required for certificate generation."
    exit 1
fi
log_info "OpenSSL found: $(openssl version)"

# ============================================================
# Step 1: Generate Certificates
# ============================================================
log_step "Step 1: Generate mTLS Certificates"

if [ -f "${PROJECT_DIR}/certs/output/ca.crt" ] && [ "${1:-}" != "--force" ]; then
    log_info "Certificates already exist. Skipping generation."
    log_info "Use --force to regenerate."
else
    bash "${PROJECT_DIR}/certs/generate-certs.sh" ${1:-}
fi

# Verify certs exist
for cert_file in ca.crt server.crt server.key client.crt client.key; do
    if [ ! -f "${PROJECT_DIR}/certs/output/${cert_file}" ]; then
        log_error "Missing certificate file: certs/output/${cert_file}"
        exit 1
    fi
done
log_info "All certificate files present ✓"

# ============================================================
# Step 2: Build Docker Images
# ============================================================
log_step "Step 2: Build Docker Images"

cd "${PROJECT_DIR}/docker"
$COMPOSE_CMD build --no-cache n8n
log_info "Docker images built successfully ✓"

# ============================================================
# Step 3: Start Services
# ============================================================
log_step "Step 3: Start Services"

$COMPOSE_CMD up -d
log_info "Services started ✓"

# ============================================================
# Step 4: Wait for Services
# ============================================================
log_step "Step 4: Waiting for Services to be Ready"

# Wait for n8n
log_info "Waiting for n8n..."
MAX_RETRIES=30
RETRY_COUNT=0
until curl -sf http://localhost:5678/healthz > /dev/null 2>&1; do
    RETRY_COUNT=$((RETRY_COUNT + 1))
    if [ $RETRY_COUNT -ge $MAX_RETRIES ]; then
        log_warn "n8n did not become ready in time. It may still be starting."
        break
    fi
    sleep 3
done
if [ $RETRY_COUNT -lt $MAX_RETRIES ]; then
    log_info "n8n is ready ✓"
fi

# Wait for Ollama proxy
log_info "Waiting for Ollama proxy..."
RETRY_COUNT=0
until curl -sf http://localhost:8443/health > /dev/null 2>&1 || curl -sf --insecure https://localhost:8443/health > /dev/null 2>&1; do
    RETRY_COUNT=$((RETRY_COUNT + 1))
    if [ $RETRY_COUNT -ge $MAX_RETRIES ]; then
        log_warn "Ollama proxy did not become ready in time. It may still be starting."
        break
    fi
    sleep 3
done
if [ $RETRY_COUNT -lt $MAX_RETRIES ]; then
    log_info "Ollama proxy is ready ✓"
fi

# ============================================================
# Step 5: Test mTLS Connection
# ============================================================
log_step "Step 5: Test mTLS Connection"

CERT_DIR="${PROJECT_DIR}/certs/output"
if curl -sf \
    --cacert "${CERT_DIR}/ca.crt" \
    --cert "${CERT_DIR}/client.crt" \
    --key "${CERT_DIR}/client.key" \
    https://localhost:8443/health 2>/dev/null; then
    echo ""
    log_info "mTLS connection test PASSED ✓"
else
    log_warn "mTLS connection test failed. The proxy may still be starting, or check certificate configuration."
fi

# ============================================================
# Summary
# ============================================================
log_step "Setup Complete!"

echo -e "${BOLD}Services:${NC}"
echo "  n8n:          http://localhost:5678"
echo "  Ollama Proxy: https://localhost:8443 (mTLS)"
echo ""
echo -e "${BOLD}Docker containers:${NC}"
$COMPOSE_CMD ps
echo ""
echo -e "${BOLD}To configure n8n TOADSTAR nodes:${NC}"
echo ""
echo "  1. Open n8n at http://localhost:5678"
echo "  2. Create a new 'TOADSTAR API' credential with:"
echo "     Base URL: https://ollama-proxy:8443/v1"
echo "     API Key:  ollama"
echo ""
echo "  3. Create an 'SSL Certificate' credential with the contents of:"
echo "     CA Certificate:     ${CERT_DIR}/ca.crt"
echo "     Client Certificate: ${CERT_DIR}/client.crt"
echo "     Client Key:         ${CERT_DIR}/client.key"
echo ""
echo "  4. In your workflow, add TOADSTAR Chat Model or TOADSTAR Embeddings"
echo "     Enable 'Provide SSL Certificates' and select the SSL credential"
echo ""
echo -e "${BOLD}Useful commands:${NC}"
echo "  View logs:    cd docker && $COMPOSE_CMD logs -f"
echo "  Stop:         cd docker && $COMPOSE_CMD down"
echo "  Restart:      cd docker && $COMPOSE_CMD restart"
echo "  Rebuild n8n:  cd docker && $COMPOSE_CMD build n8n && $COMPOSE_CMD up -d n8n"
echo ""
echo -e "${BOLD}Test mTLS manually:${NC}"
echo "  curl --cacert ${CERT_DIR}/ca.crt \\"
echo "       --cert ${CERT_DIR}/client.crt \\"
echo "       --key ${CERT_DIR}/client.key \\"
echo "       https://localhost:8443/v1/models"
echo ""

