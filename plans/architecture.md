# TOADSTAR - Custom n8n Nodes with mTLS Support

## Project Overview

This project creates two custom n8n community nodes (TOADSTAR) that provide OpenAI-compatible chat model and embeddings interfaces with optional mTLS (mutual TLS) authentication via x509 certificates. The deployment includes n8n, an Ollama model server, and an nginx reverse proxy for mTLS termination, all orchestrated via Docker Compose.

---

## Architecture

```mermaid
graph LR
    subgraph Docker Compose Network
        N8N[n8n with TOADSTAR nodes<br/>port 5678]
        NGINX[nginx reverse proxy<br/>mTLS termination<br/>port 8443]
        OLLAMA[Ollama<br/>qwen2.5:3b + nomic-embed-text<br/>port 11434]
    end

    USER[User Browser] -->|HTTP :5678| N8N
    N8N -->|HTTPS with client cert :8443| NGINX
    NGINX -->|HTTP :11434| OLLAMA
```

### Data Flow

1. User accesses n8n web UI on port 5678
2. n8n workflows use TOADSTAR nodes to call AI models
3. TOADSTAR nodes connect to nginx proxy over HTTPS with mTLS client certificates
4. nginx verifies client certificate against CA, terminates TLS, forwards to Ollama over plain HTTP
5. Ollama processes the request via its OpenAI-compatible API and returns results

### mTLS Certificate Chain

```mermaid
graph TD
    CA[TOADSTAR CA<br/>Root Certificate Authority]
    CA -->|signs| SERVER[Server Certificate<br/>CN=ollama-proxy<br/>SANs: localhost, ollama-proxy]
    CA -->|signs| CLIENT[Client Certificate<br/>CN=n8n-client]
    
    SERVER -->|installed on| NGINX_BOX[nginx reverse proxy]
    CLIENT -->|used by| N8N_BOX[n8n TOADSTAR nodes]
    CA -->|trusted by| NGINX_BOX
    CA -->|trusted by| N8N_BOX
```

---

## Project Structure

```
vibe-n8n/
├── plans/
│   └── architecture.md              # This document
├── n8n-nodes-toadstar/              # Custom n8n node package
│   ├── package.json
│   ├── tsconfig.json
│   ├── .npmignore
│   ├── credentials/
│   │   └── ToadstarApi.credentials.ts
│   ├── nodes/
│   │   ├── ToadstarChatModel/
│   │   │   ├── ToadstarChatModel.node.ts
│   │   │   └── toadstar.svg
│   │   └── ToadstarEmbeddings/
│   │       ├── ToadstarEmbeddings.node.ts
│   │       └── toadstar.svg
│   └── index.ts
├── docker/
│   ├── docker-compose.yml
│   ├── Dockerfile.n8n               # Custom n8n image with TOADSTAR nodes
│   ├── nginx/
│   │   └── nginx.conf               # mTLS reverse proxy config
│   └── ollama/
│       └── entrypoint.sh            # Model pull on first start
├── certs/
│   ├── generate-certs.sh            # CA + server + client cert generation
│   └── deploy-certs.sh              # Copy certs to Docker mount locations
├── scripts/
│   └── setup.sh                     # Full project setup script
└── README.md
```

---

## Component Details

### 1. Custom n8n Nodes Package: `n8n-nodes-toadstar`

#### Credential Type: `ToadstarApi`

The shared credential used by both nodes. API connection settings and optional custom headers.

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `baseUrl` | string | Yes | Base URL of the OpenAI-compatible API endpoint |
| `apiKey` | string | No | API key - can be blank for local Ollama |
| `customHeaders` | fixedCollection | No | Key-value pairs of custom HTTP headers to include with every request |

#### SSL Authentication: n8n Built-in `httpSslAuth`

Instead of custom certificate fields, the TOADSTAR nodes leverage **n8n's built-in SSL credential type** (`httpSslAuth`). This stores certificates in n8n's encrypted credential store and follows n8n conventions.

The nodes expose a toggle **"Provide SSL Certificates"** which, when enabled, shows the `httpSslAuth` credential selector. The built-in credential stores:

| Field | Type | Description |
|-------|------|-------------|
| `ca` | string | PEM-encoded CA certificate to verify the server |
| `cert` | string | PEM-encoded client certificate |
| `key` | string | PEM-encoded client private key |
| `passphrase` | string | Optional passphrase for the private key |

When SSL credentials are provided, the nodes create a custom `https.Agent` with the certificates and pass it to the LangChain OpenAI client. Custom headers from `ToadstarApi` are also merged into every outgoing request.

#### Node: `ToadstarChatModel`

- **Type**: `@n8n/n8n-nodes-langchain.lmChatOpenAi`-compatible AI sub-node
- **Output Type**: `ai_languageModel`
- **Implementation**: Wraps `ChatOpenAI` from `@langchain/openai`
- **Parameters**:
  - Model name (default: `qwen2.5:3b`)
  - Temperature
  - Max tokens
  - Top P
  - Frequency penalty
  - Presence penalty

#### Node: `ToadstarEmbeddings`

- **Type**: AI sub-node for embeddings
- **Output Type**: `ai_embedding`
- **Implementation**: Wraps `OpenAIEmbeddings` from `@langchain/openai`
- **Parameters**:
  - Model name (default: `nomic-embed-text`)
  - Batch size
  - Strip new lines toggle

#### mTLS HTTPS Agent Creation (shared utility)

```typescript
// Pseudocode for the shared mTLS agent factory
import * as https from 'https';

function createHttpsAgent(sslCredentials?): https.Agent | undefined {
  if (!sslCredentials) return undefined;
  
  const agentOptions: https.AgentOptions = { rejectUnauthorized: true };
  if (sslCredentials.ca) agentOptions.ca = sslCredentials.ca;
  if (sslCredentials.cert) agentOptions.cert = sslCredentials.cert;
  if (sslCredentials.key) agentOptions.key = sslCredentials.key;
  if (sslCredentials.passphrase) agentOptions.passphrase = sslCredentials.passphrase;
  
  return new https.Agent(agentOptions);
}

// Custom headers from ToadstarApi credential merged into request config
function getCustomHeaders(apiCredentials): Record<string, string> {
  const headers: Record<string, string> = {};
  if (apiCredentials.customHeaders?.values) {
    for (const header of apiCredentials.customHeaders.values) {
      headers[header.name] = header.value;
    }
  }
  return headers;
}
```

#### Package Dependencies

- `@langchain/openai` - OpenAI LangChain integration
- `n8n-workflow` - n8n type definitions (devDependency/peerDependency)

### 2. Docker Configuration

#### `Dockerfile.n8n`

- Base image: `docker.n8n.io/n8nio/n8n:latest`
- Copies `n8n-nodes-toadstar` package into the container
- Runs `npm install` to build and link the custom nodes
- Installs into n8n's custom extensions directory

#### `docker-compose.yml` Services

| Service | Image | Ports | Volumes | Networks |
|---------|-------|-------|---------|----------|
| `n8n` | Custom Dockerfile | `5678:5678` | `n8n_data:/home/node/.n8n` | `toadstar` |
| `ollama` | `ollama/ollama:latest` | none (internal only) | `ollama_data:/root/.ollama` | `toadstar` |
| `ollama-proxy` | `nginx:alpine` | `8443:8443` (optional external) | cert mounts | `toadstar` |

#### nginx mTLS Configuration

```nginx
# Key configuration elements
server {
    listen 8443 ssl;

    ssl_certificate         /etc/nginx/certs/server.crt;
    ssl_certificate_key     /etc/nginx/certs/server.key;
    ssl_client_certificate  /etc/nginx/certs/ca.crt;
    ssl_verify_client       on;

    location / {
        proxy_pass http://ollama:11434;
        # proxy headers...
    }
}
```

### 3. Certificate Utilities

#### `generate-certs.sh`

Generates all certificates using OpenSSL:

1. **CA Certificate**: Self-signed root CA with 10-year validity
   - Output: `ca.crt`, `ca.key`

2. **Server Certificate**: For the nginx proxy
   - CN: `ollama-proxy`
   - SANs: `DNS:ollama-proxy, DNS:localhost, IP:127.0.0.1`
   - Signed by CA
   - Output: `server.crt`, `server.key`

3. **Client Certificate**: For n8n TOADSTAR nodes
   - CN: `n8n-client`
   - Signed by CA
   - Output: `client.crt`, `client.key`

#### `deploy-certs.sh`

Copies generated certificates to the correct Docker mount directories:
- Server certs + CA cert → nginx mount path
- Client certs + CA cert → available for n8n credential configuration

### 4. Setup and Deployment

#### `scripts/setup.sh`

Full automated setup:
1. Generate certificates (if not present)
2. Build the custom n8n-nodes-toadstar package
3. Build Docker images
4. Start Docker Compose
5. Wait for Ollama to be ready
6. Pull required models (qwen2.5:3b, nomic-embed-text)
7. Display connection info and certificate paths

---

## n8n Credential Configuration

After deployment, users configure TWO credentials in n8n:

### TOADSTAR API Credential

| Setting | Value |
|---------|-------|
| Base URL | `https://ollama-proxy:8443/v1` |
| API Key | `ollama` (or any non-empty string) |
| Custom Headers | (optional key-value pairs) |

### SSL Certificate Credential (n8n built-in httpSslAuth)

| Setting | Value |
|---------|-------|
| CA Certificate | Contents of `certs/output/ca.crt` |
| Client Certificate | Contents of `certs/output/client.crt` |
| Client Private Key | Contents of `certs/output/client.key` |
| Passphrase | (leave empty - keys generated without passphrase) |

Then in the TOADSTAR node configuration, enable **Provide SSL Certificates** and select the SSL credential.

---

## Key Design Decisions

1. **nginx for mTLS**: Chosen over caddy/envoy for widespread familiarity and straightforward SSL config
2. **LangChain OpenAI wrapper**: Both nodes use `@langchain/openai` which provides native OpenAI-compatible interface, making them work with any OpenAI API-compatible server
3. **n8n built-in SSL credentials**: Uses n8n's native `httpSslAuth` credential type rather than custom PEM fields, ensuring certificates are stored encrypted and follow n8n conventions
4. **Custom HTTPS Agent**: The mTLS implementation creates a node.js `https.Agent` with client certs from the SSL credential, passed through to the OpenAI SDK's HTTP client
5. **Custom headers support**: The ToadstarApi credential includes a flexible key-value header collection, useful for passing auth tokens, routing hints, or other metadata to upstream servers
6. **Internal Docker network**: Ollama is not exposed externally; only accessible through the nginx mTLS proxy
7. **Model pre-pull via entrypoint**: Ollama models are pulled on first container start via a custom entrypoint script, with model data persisted in a Docker volume

---

## Testing Strategy

1. **Certificate Validation**: Verify cert chain with `openssl verify`
2. **mTLS Connection Test**: Use `curl` with client certs to hit nginx proxy
3. **Node Unit Tests**: Test HTTPS agent creation with and without mTLS
4. **Integration Test**: Create an n8n workflow that uses both TOADSTAR nodes:
   - ToadstarChatModel in an AI Agent block
   - ToadstarEmbeddings in a RAG pipeline (insert + retrieve)
5. **Docker Compose Health**: All services healthy and communicating
