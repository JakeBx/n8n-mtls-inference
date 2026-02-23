#!/usr/bin/env bash
#
# TOADSTAR Certificate Generation Script
# Generates CA, server, and client certificates for mTLS
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUTPUT_DIR="${SCRIPT_DIR}/output"
DAYS_CA=3650        # 10 years for CA
DAYS_CERT=365       # 1 year for server/client certs
KEY_SIZE=4096

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() { echo -e "${GREEN}[INFO]${NC} $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*"; }

# Check if openssl is available
if ! command -v openssl &> /dev/null; then
    log_error "OpenSSL is not installed or not in PATH"
    exit 1
fi

# Create output directory
mkdir -p "${OUTPUT_DIR}"

# Check if certificates already exist
if [ -f "${OUTPUT_DIR}/ca.crt" ] && [ "${1:-}" != "--force" ]; then
    log_warn "Certificates already exist in ${OUTPUT_DIR}"
    log_warn "Use --force to regenerate, or delete the output directory first"
    exit 0
fi

log_info "Generating TOADSTAR mTLS certificates..."
log_info "Output directory: ${OUTPUT_DIR}"

# ============================================================
# 1. Generate CA Certificate
# ============================================================
log_info "1/3 Generating Certificate Authority (CA)..."

# CA private key
openssl genrsa -out "${OUTPUT_DIR}/ca.key" ${KEY_SIZE} 2>/dev/null

# CA certificate (self-signed)
openssl req -new -x509 \
    -key "${OUTPUT_DIR}/ca.key" \
    -out "${OUTPUT_DIR}/ca.crt" \
    -days ${DAYS_CA} \
    -subj "/C=AU/ST=NSW/L=Sydney/O=TOADSTAR/OU=Certificate Authority/CN=TOADSTAR CA"

log_info "  CA certificate: ${OUTPUT_DIR}/ca.crt"
log_info "  CA private key: ${OUTPUT_DIR}/ca.key"

# ============================================================
# 2. Generate Server Certificate (for nginx/ollama-proxy)
# ============================================================
log_info "2/3 Generating Server certificate (ollama-proxy)..."

# Create server certificate extensions config
cat > "${OUTPUT_DIR}/server-ext.cnf" << 'EOF'
[req]
distinguished_name = req_dn
req_extensions = v3_req
prompt = no

[req_dn]
C = AU
ST = NSW
L = Sydney
O = TOADSTAR
OU = Model Server
CN = ollama-proxy

[v3_req]
basicConstraints = CA:FALSE
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = @alt_names

[alt_names]
DNS.1 = ollama-proxy
DNS.2 = localhost
DNS.3 = *.localhost
IP.1 = 127.0.0.1
IP.2 = ::1
EOF

# Server private key
openssl genrsa -out "${OUTPUT_DIR}/server.key" ${KEY_SIZE} 2>/dev/null

# Server CSR
openssl req -new \
    -key "${OUTPUT_DIR}/server.key" \
    -out "${OUTPUT_DIR}/server.csr" \
    -config "${OUTPUT_DIR}/server-ext.cnf"

# Sign server certificate with CA
openssl x509 -req \
    -in "${OUTPUT_DIR}/server.csr" \
    -CA "${OUTPUT_DIR}/ca.crt" \
    -CAkey "${OUTPUT_DIR}/ca.key" \
    -CAcreateserial \
    -out "${OUTPUT_DIR}/server.crt" \
    -days ${DAYS_CERT} \
    -extensions v3_req \
    -extfile "${OUTPUT_DIR}/server-ext.cnf" \
    2>/dev/null

log_info "  Server certificate: ${OUTPUT_DIR}/server.crt"
log_info "  Server private key: ${OUTPUT_DIR}/server.key"

# ============================================================
# 3. Generate Client Certificate (for n8n TOADSTAR nodes)
# ============================================================
log_info "3/3 Generating Client certificate (n8n-client)..."

# Create client certificate extensions config
cat > "${OUTPUT_DIR}/client-ext.cnf" << 'EOF'
[req]
distinguished_name = req_dn
req_extensions = v3_req
prompt = no

[req_dn]
C = AU
ST = NSW
L = Sydney
O = TOADSTAR
OU = n8n Client
CN = n8n-client

[v3_req]
basicConstraints = CA:FALSE
keyUsage = digitalSignature
extendedKeyUsage = clientAuth
EOF

# Client private key
openssl genrsa -out "${OUTPUT_DIR}/client.key" ${KEY_SIZE} 2>/dev/null

# Client CSR
openssl req -new \
    -key "${OUTPUT_DIR}/client.key" \
    -out "${OUTPUT_DIR}/client.csr" \
    -config "${OUTPUT_DIR}/client-ext.cnf"

# Sign client certificate with CA
openssl x509 -req \
    -in "${OUTPUT_DIR}/client.csr" \
    -CA "${OUTPUT_DIR}/ca.crt" \
    -CAkey "${OUTPUT_DIR}/ca.key" \
    -CAcreateserial \
    -out "${OUTPUT_DIR}/client.crt" \
    -days ${DAYS_CERT} \
    -extensions v3_req \
    -extfile "${OUTPUT_DIR}/client-ext.cnf" \
    2>/dev/null

log_info "  Client certificate: ${OUTPUT_DIR}/client.crt"
log_info "  Client private key: ${OUTPUT_DIR}/client.key"

# ============================================================
# Cleanup temporary files
# ============================================================
rm -f "${OUTPUT_DIR}/server.csr" "${OUTPUT_DIR}/client.csr"
rm -f "${OUTPUT_DIR}/server-ext.cnf" "${OUTPUT_DIR}/client-ext.cnf"
rm -f "${OUTPUT_DIR}/ca.srl"

# ============================================================
# Verify the certificate chain
# ============================================================
log_info "Verifying certificate chain..."

echo ""
if openssl verify -CAfile "${OUTPUT_DIR}/ca.crt" "${OUTPUT_DIR}/server.crt" 2>/dev/null; then
    log_info "  ✓ Server certificate verified against CA"
else
    log_error "  ✗ Server certificate verification failed!"
    exit 1
fi

if openssl verify -CAfile "${OUTPUT_DIR}/ca.crt" "${OUTPUT_DIR}/client.crt" 2>/dev/null; then
    log_info "  ✓ Client certificate verified against CA"
else
    log_error "  ✗ Client certificate verification failed!"
    exit 1
fi

# ============================================================
# Set appropriate permissions
# ============================================================
chmod 644 "${OUTPUT_DIR}/ca.crt" "${OUTPUT_DIR}/server.crt" "${OUTPUT_DIR}/client.crt"
chmod 600 "${OUTPUT_DIR}/ca.key" "${OUTPUT_DIR}/server.key" "${OUTPUT_DIR}/client.key"

# ============================================================
# Summary
# ============================================================
echo ""
log_info "========================================="
log_info "Certificate generation complete!"
log_info "========================================="
echo ""
echo "Files generated in ${OUTPUT_DIR}:"
echo ""
echo "  CA:"
echo "    ca.crt  - CA certificate (distribute to both sides)"
echo "    ca.key  - CA private key (keep secure!)"
echo ""
echo "  Server (install on nginx/ollama-proxy):"
echo "    server.crt - Server certificate"
echo "    server.key - Server private key"
echo ""
echo "  Client (configure in n8n TOADSTAR credential):"
echo "    client.crt - Client certificate"
echo "    client.key - Client private key"
echo ""
echo "  For n8n SSL Certificate credential, paste contents of:"
echo "    CA Certificate:     cat ${OUTPUT_DIR}/ca.crt"
echo "    Client Certificate: cat ${OUTPUT_DIR}/client.crt"
echo "    Client Key:         cat ${OUTPUT_DIR}/client.key"
echo ""
