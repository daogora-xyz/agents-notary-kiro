# certify-proxy Design

**Component:** certify-proxy
**Version:** 1.0.0

---

## Architecture

```
┌────────────────────────────────────────────────────────┐
│              certify-proxy (certify.ar4s.com)          │
│                                                        │
│  ┌──────────────────────────────────────────────────┐ │
│  │           HTTP API Layer (Gin)                   │ │
│  │  Middleware: Auth, CORS, Rate Limit, Logging    │ │
│  │  Routes: /quote, /certify, /status, /qr         │ │
│  └─────────────────┬────────────────────────────────┘ │
│                    │                                   │
│  ┌─────────────────▼────────────────────────────────┐ │
│  │        Orchestration Layer                       │ │
│  │  • State Machine                                 │ │
│  │  • Workflow Coordinator                          │ │
│  │  • Retry Queue Manager                           │ │
│  └──┬──────┬───────┬───────┬────────────────────────┘ │
│     │      │       │       │                          │
│  ┌──▼──┐┌──▼──┐┌───▼──┐┌───▼───┐                    │
│  │MCP  ││MCP  ││MCP   ││MCP    │                    │
│  │x402 ││circ.││quote ││QR     │                    │
│  └─────┘└─────┘└──────┘└───────┘                    │
│                                                        │
│  ┌──────────────┐  ┌────────────┐                    │
│  │ PostgreSQL   │  │ Redis      │                    │
│  └──────────────┘  └────────────┘                    │
└────────────────────────────────────────────────────────┘
```

---

## Database Schema

### certification_requests
```sql
CREATE TABLE certification_requests (
    id SERIAL PRIMARY KEY,
    request_id VARCHAR(64) UNIQUE NOT NULL,
    status VARCHAR(32) NOT NULL,
    data_hash VARCHAR(66) NOT NULL,
    data_size_bytes INT,
    network VARCHAR(32),
    client_type VARCHAR(16),
    callback_url TEXT,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    INDEX idx_request_id (request_id),
    INDEX idx_status (status),
    INDEX idx_created_at (created_at)
);
```

### payments
```sql
CREATE TABLE payments (
    id SERIAL PRIMARY KEY,
    request_id VARCHAR(64) NOT NULL,
    amount_usdc DECIMAL(18,6),
    payer_address VARCHAR(42),
    tx_hash VARCHAR(66),
    network VARCHAR(32),
    status VARCHAR(32),
    verified_at TIMESTAMP,
    settled_at TIMESTAMP,
    FOREIGN KEY (request_id) REFERENCES certification_requests(request_id)
);
```

### certifications
```sql
CREATE TABLE certifications (
    id SERIAL PRIMARY KEY,
    request_id VARCHAR(64) NOT NULL,
    tx_id VARCHAR(66) NOT NULL,
    block_id VARCHAR(32),
    timestamp BIGINT,
    data_hash VARCHAR(66),
    verification_url TEXT,
    FOREIGN KEY (request_id) REFERENCES certification_requests(request_id)
);
```

### payment_nonces
```sql
CREATE TABLE payment_nonces (
    nonce VARCHAR(66) PRIMARY KEY,
    used_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    expires_at TIMESTAMP NOT NULL,
    INDEX idx_expires (expires_at)
);
```

---

## State Machine

```
INITIATED
    ↓ (quote generated)
QUOTED
    ↓ (402 response sent)
PAYMENT_PENDING
    ↓ (payment verified & settled)
PAYMENT_VERIFIED
    ↓ (nonce fetched, TX submitted)
CERTIFYING
    ↓ (TX confirmed)
COMPLETED

(any state) → FAILED (unrecoverable error)
```

---

## Workflow Sequences

### POST /v1/quote
1. Extract and validate data
2. Call data-quote-mcp.check_data_size
3. Call data-quote-mcp.get_cirx_price
4. Call data-quote-mcp.calculate_quote
5. Store quote in Redis (5min TTL)
6. Return quote JSON

### POST /v1/certify (No Payment)
1. Extract and validate request
2. Check idempotency (query DB by request_id)
3. Store request (status=initiated)
4. Generate quote
5. Call x402-mcp.create_payment_requirement
6. If client_type=mobile: Call qr-mcp.encode_x402_to_qr
7. If client_type=browser: Call x402-mcp.generate_browser_link
8. Update status=payment_pending
9. Return 402 with payment requirements

### POST /v1/certify (With Payment)
1. Extract X-PAYMENT header
2. Load request from DB
3. Call x402-mcp.verify_payment
4. If invalid: Return 402 with error
5. Call x402-mcp.settle_payment
6. Store payment record
7. Update status=payment_verified
8. Call circular-mcp.get_wallet_nonce
9. Call circular-mcp.certify_data
10. Update status=certifying
11. Poll circular-mcp.get_transaction_status (max 30s)
12. If Executed: Update status=completed, return 200
13. If Pending: Return 202 Accepted
14. If Failed: Add to retry queue, return 202

---

## MCP Client Management

```go
type MCPClients struct {
    X402       *client.StdioClient
    Circular   *client.StdioClient
    DataQuote  *client.StdioClient
    QRCode     *client.StdioClient
}

func InitializeMCPClients(config Config) (*MCPClients, error) {
    clients := &MCPClients{}

    // Start x402-mcp-server
    clients.X402, err = client.NewStdioClient(
        config.MCPServers.X402.Command,
        nil,
        config.MCPServers.X402.Args...,
    )

    // Start other servers...

    return clients, nil
}
```

---

## Retry Queue

```go
type RetryQueue struct {
    db    *sql.DB
    redis *redis.Client
}

func (q *RetryQueue) Add(requestID string) error {
    // Increment retry count
    // Calculate next retry time (exponential backoff)
    // Store in Redis sorted set (score = next_retry_time)
}

func (q *RetryQueue) ProcessRetries() {
    // Run in background goroutine
    // Poll Redis for items ready to retry
    // Call certification workflow
    // Update retry count or move to DLQ
}
```

---

## Middleware

### Authentication
```go
func authMiddleware(db *sql.DB) gin.HandlerFunc {
    return func(c *gin.Context) {
        apiKey := c.GetHeader("X-API-Key")
        if !validateAPIKey(db, apiKey) {
            c.JSON(401, gin.H{"error": "invalid_api_key"})
            c.Abort()
            return
        }
        c.Next()
    }
}
```

### Rate Limiting
```go
func rateLimitMiddleware(redis *redis.Client) gin.HandlerFunc {
    return func(c *gin.Context) {
        apiKey := c.GetHeader("X-API-Key")
        allowed, _ := checkRateLimit(redis, apiKey, 10, time.Minute)
        if !allowed {
            c.JSON(429, gin.H{"error": "rate_limit_exceeded"})
            c.Abort()
            return
        }
        c.Next()
    }
}
```

---

## References

- Requirements: `#[[file:requirements.md]]`
- API Standards: `#[[file:../../steering/api-standards.md]]`
- Security: `#[[file:../../steering/security-policies.md]]`
