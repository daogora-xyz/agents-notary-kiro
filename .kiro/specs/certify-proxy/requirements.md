# certify-proxy Requirements

**Component:** certify-proxy (certify.ar4s.com)
**Purpose:** HTTP API gateway and MCP Host orchestrating certification workflow
**Version:** 1.0.0

---

## Overview

The certify-proxy is the main HTTP API service that accepts requests from any LLM, orchestrates the 4 MCP servers, handles payments via x402, submits certifications to Circular Protocol, and returns proofs. It implements the complete state machine for the certification workflow.

**Key Responsibilities:**
- HTTP REST API (4 endpoints)
- MCP client connections to 4 servers
- Payment → Certification workflow orchestration
- State machine management
- Database persistence (PostgreSQL)
- Caching (Redis)
- Retry queue for failed certifications

---

## User Stories

### US-PROXY-001: Get Certification Quote

**As an** LLM client
**I want to** get a pricing quote for certification
**So that** I know the cost before initiating payment

**Acceptance Criteria:**
- [ ] POST `/v1/quote` endpoint
- [ ] Accepts data (base64/hex)
- [ ] Calls data-quote-mcp-server tools
- [ ] Returns USDC cost, CIRX fee, data size
- [ ] Quote valid for 5 minutes
- [ ] Response includes quote_id for tracking

---

### US-PROXY-002: Initiate Certification (No Payment)

**As an** LLM client
**I want to** initiate certification without payment first
**So that** I receive x402 payment requirements

**Acceptance Criteria:**
- [ ] POST `/v1/certify` without X-PAYMENT header
- [ ] Returns 402 Payment Required
- [ ] Response includes x402 payment requirements
- [ ] Response includes payment options (agent, browser, mobile)
- [ ] Request stored with status="initiated"
- [ ] Idempotent via request_id

---

### US-PROXY-003: Complete Certification (With Payment)

**As an** LLM client
**I want to** retry `/v1/certify` with payment
**So that** my certification is processed and proof returned

**Acceptance Criteria:**
- [ ] POST `/v1/certify` with X-PAYMENT header
- [ ] Calls x402-mcp-server.verify_payment
- [ ] Calls x402-mcp-server.settle_payment
- [ ] Calls circular-protocol-mcp-server.get_wallet_nonce
- [ ] Calls circular-protocol-mcp-server.certify_data
- [ ] Polls circular-protocol-mcp-server.get_transaction_status
- [ ] Returns 200 OK with proof (sync) or 202 Accepted (async)
- [ ] Updates request status throughout flow
- [ ] Handles failures with retry queue

---

### US-PROXY-004: Check Certification Status

**As an** LLM client
**I want to** check status of my certification
**So that** I can retrieve proof when ready

**Acceptance Criteria:**
- [ ] GET `/v1/status/{request_id}`
- [ ] Returns current status
- [ ] If completed: returns full proof
- [ ] If failed: returns error details and retry info
- [ ] Status updates in real-time

---

### US-PROXY-005: Get QR Code

**As a** browser/mobile user
**I want to** get QR code for payment
**So that** I can scan with mobile wallet

**Acceptance Criteria:**
- [ ] GET `/v1/qr/{request_id}?format=png|svg|ascii`
- [ ] Calls qr-code-mcp-server.encode_x402_to_qr
- [ ] Calls qr-code-mcp-server.generate_qr_image or generate_qr_ascii
- [ ] Returns QR code in requested format
- [ ] Returns 404 if request_id not found

---

## Functional Requirements

### FR-PROXY-001: HTTP API
- Gin or Echo framework
- 4 endpoints: /quote, /certify, /status, /qr
- JSON request/response
- CORS support
- Rate limiting (10 req/min default)
- API key authentication

### FR-PROXY-002: MCP Client Management
- Connect to 4 MCP servers via stdio
- Connection pooling and reconnection
- Tool discovery on startup
- Parallel tool calls when possible

### FR-PROXY-003: State Machine
States: INITIATED → QUOTED → PAYMENT_PENDING → PAYMENT_VERIFIED → CERTIFYING → COMPLETED/FAILED

Transitions:
- INITIATED → QUOTED: After quote generated
- QUOTED → PAYMENT_PENDING: After 402 response sent
- PAYMENT_PENDING → PAYMENT_VERIFIED: After payment verified and settled
- PAYMENT_VERIFIED → CERTIFYING: After nonce fetched and TX submitted
- CERTIFYING → COMPLETED: After TX confirmed
- Any → FAILED: On unrecoverable error

### FR-PROXY-004: Database (PostgreSQL)
Tables:
- `certification_requests`: All requests with state
- `payments`: Payment records with tx_hash
- `certifications`: Certification proofs
- `api_keys`: API key hashes
- `payment_nonces`: Used nonces

### FR-PROXY-005: Caching (Redis)
- CIRX price (5min TTL)
- Payment status during verification
- Quote data (5min TTL)

### FR-PROXY-006: Retry Queue
- Failed certifications added to queue
- Exponential backoff: 5s, 10s, 20s, ..., 60s
- Max 10 retries over 4 hours
- Dead letter queue for permanent failures

### FR-PROXY-007: Idempotency
- request_id as idempotency key
- Return cached result for completed requests
- Return status for in-progress requests
- Allow retry for failed requests

---

## Non-Functional Requirements

### NFR-PROXY-001: Performance
- P95 latency < 10 seconds (full flow)
- Support 100 concurrent requests
- Database connection pooling (max 50)

### NFR-PROXY-002: Security
- API key authentication (bcrypt hash)
- Rate limiting per API key
- Input validation (max 10MB data)
- CORS whitelist in production
- Wallet private key encrypted at rest

### NFR-PROXY-003: Reliability
- 99.5% uptime SLA
- Automatic retry for transient failures
- Graceful degradation if MCP server down
- All operations logged

### NFR-PROXY-004: Observability
- Prometheus metrics
- Structured logging (Zap)
- OpenTelemetry tracing
- Grafana dashboards

---

## API Specifications

See `#[[file:../../steering/api-standards.md]]` for detailed API specs.

**Endpoints:**
- POST /v1/quote
- POST /v1/certify
- GET /v1/status/:id
- GET /v1/qr/:id

---

## Configuration

```yaml
server:
  host: "0.0.0.0"
  port: 8080
  read_timeout: "30s"
  write_timeout: "30s"

database:
  url_env: "DATABASE_URL"
  max_connections: 50
  max_idle: 10

redis:
  url_env: "REDIS_URL"
  db: 0

mcp_servers:
  x402:
    command: "go"
    args: ["run", "./mcp-servers/x402-mcp-server/main.go"]
  circular:
    command: "go"
    args: ["run", "./mcp-servers/circular-protocol-mcp-server/main.go"]
  data_quote:
    command: "go"
    args: ["run", "./mcp-servers/data-quote-mcp-server/main.go"]
  qr_code:
    command: "go"
    args: ["run", "./mcp-servers/qr-code-mcp-server/main.go"]

rate_limiting:
  default_limit: 10
  window: "1m"

retry:
  max_attempts: 10
  backoff_base_seconds: 5
  backoff_max_seconds: 60
```

---

## Success Metrics

- [ ] All 4 endpoints operational
- [ ] All 3 user workflows work (agent, browser, mobile)
- [ ] P95 latency < 10 seconds
- [ ] 99.5% uptime
- [ ] <2% certification failure rate
- [ ] 80%+ code coverage

---

## References

- Product Overview: `#[[file:../../steering/product-overview.md]]`
- Tech Stack: `#[[file:../../steering/tech-stack.md]]`
- API Standards: `#[[file:../../steering/api-standards.md]]`
- Security: `#[[file:../../steering/security-policies.md]]`
