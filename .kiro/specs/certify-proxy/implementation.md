# certify-proxy Implementation

**Component:** certify-proxy
**Version:** 1.0.0

---

## Implementation Roadmap

### Phase 1: Foundation (Week 4-5)

**TASK-026: Proxy Setup**
- [ ] Initialize Gin HTTP server
- [ ] Configuration loading (YAML + env vars)
- [ ] Health check endpoint `/health`
- [ ] Logging setup (Zap)
- [ ] Prometheus metrics initialization

**TASK-027: MCP Client Connections**
- [ ] Implement MCPClients struct
- [ ] Connection manager with reconnection logic
- [ ] Tool discovery on startup
- [ ] Test: Verify all 4 servers connectable

**TASK-028: Database Setup**
- [ ] Write migration: 001_init.up.sql
- [ ] Tables: requests, payments, certifications, api_keys, nonces
- [ ] Integrate golang-migrate
- [ ] Connection pool configuration

**TASK-029: Redis Setup**
- [ ] Redis client initialization
- [ ] Cache helper functions
- [ ] Nonce storage functions

---

### Phase 2: Core Endpoints (Week 5)

**TASK-030: POST /v1/quote Handler**

```go
func handleQuote(c *gin.Context, mcpClients *MCPClients) {
    var req QuoteRequest
    if err := c.BindJSON(&req); err != nil {
        c.JSON(400, gin.H{"error": "invalid_request"})
        return
    }

    // 1. Check data size
    sizeResult, _ := mcpClients.DataQuote.CallTool("check_data_size", map[string]interface{}{
        "data": req.Data,
    })

    // 2. Get CIRX price
    priceResult, _ := mcpClients.DataQuote.CallTool("get_cirx_price", nil)

    // 3. Calculate quote
    quoteResult, _ := mcpClients.DataQuote.CallTool("calculate_quote", map[string]interface{}{
        "cirx_price_usd": extractFloat(priceResult, "cirx_price_usd"),
        "data_size_bytes": extractInt(sizeResult, "size_bytes"),
    })

    // 4. Return quote
    c.JSON(200, parseToolResult(quoteResult))
}
```

**TASK-031: POST /v1/certify Handler (No Payment)**

```go
func handleCertifyInitiate(c *gin.Context, mcpClients *MCPClients, db *sql.DB) {
    var req CertifyRequest
    c.BindJSON(&req)

    // 1. Check idempotency
    existing, _ := getRequest(db, req.RequestID)
    if existing != nil {
        return handleExistingRequest(c, existing)
    }

    // 2. Store request
    storeRequest(db, req, "initiated")

    // 3. Generate quote
    quote := generateQuote(mcpClients, req.Data)

    // 4. Create payment requirement
    paymentReq, _ := mcpClients.X402.CallTool("create_payment_requirement", map[string]interface{}{
        "amount_usdc": quote.USDCAmount,
        "network":     req.Network,
        "pay_to":      config.ServiceWalletAddress,
        "resource":    "https://certify.ar4s.com/v1/certify",
    })

    // 5. Generate payment options based on client_type
    paymentOptions := generatePaymentOptions(mcpClients, paymentReq, req.ClientType)

    // 6. Update status
    updateRequestStatus(db, req.RequestID, "payment_pending")

    // 7. Return 402
    c.JSON(402, gin.H{
        "error":            "payment_required",
        "request_id":       req.RequestID,
        "quote":            quote,
        "payment":          parseToolResult(paymentReq),
        "payment_options":  paymentOptions,
    })
}
```

**TASK-032: POST /v1/certify Handler (With Payment)**

```go
func handleCertifyWithPayment(c *gin.Context, mcpClients *MCPClients, db *sql.DB) {
    paymentHeader := c.GetHeader("X-PAYMENT")
    var req CertifyRequest
    c.BindJSON(&req)

    // 1. Load request
    request, _ := getRequest(db, req.RequestID)

    // 2. Verify payment
    verifyResult, _ := mcpClients.X402.CallTool("verify_payment", map[string]interface{}{
        "payment_header":      paymentHeader,
        "payment_requirements": request.PaymentRequirements,
    })

    if !extractBool(verifyResult, "is_valid") {
        c.JSON(402, gin.H{"error": extractString(verifyResult, "error")})
        return
    }

    // 3. Settle payment
    settleResult, _ := mcpClients.X402.CallTool("settle_payment", map[string]interface{}{
        "payment_header":      paymentHeader,
        "payment_requirements": request.PaymentRequirements,
        "network":             req.Network,
    })

    // 4. Store payment
    storePayment(db, req.RequestID, parseToolResult(settleResult))
    updateRequestStatus(db, req.RequestID, "payment_verified")

    // 5. Get nonce
    nonceResult, _ := mcpClients.Circular.CallTool("get_wallet_nonce", map[string]interface{}{
        "wallet_address": config.CircularWalletAddress,
    })

    // 6. Certify data
    certifyResult, _ := mcpClients.Circular.CallTool("certify_data", map[string]interface{}{
        "data_hash":   req.DataHash,
        "from_wallet": config.CircularWalletAddress,
        "to_wallet":   config.CircularWalletAddress,
        "nonce":       extractInt(nonceResult, "nonce"),
    })

    updateRequestStatus(db, req.RequestID, "certifying")

    // 7. Poll status (with timeout)
    txID := extractString(certifyResult, "transaction_id")
    proof, err := pollTransactionStatus(mcpClients.Circular, txID, 30*time.Second)

    if err == nil && proof.Status == "Executed" {
        storeCertification(db, req.RequestID, proof)
        updateRequestStatus(db, req.RequestID, "completed")
        c.JSON(200, gin.H{
            "request_id":    req.RequestID,
            "status":        "completed",
            "certification": proof,
        })
    } else {
        // Async - will be processed by background worker
        c.JSON(202, gin.H{
            "request_id":  req.RequestID,
            "status":      "certifying",
            "status_url":  fmt.Sprintf("/v1/status/%s", req.RequestID),
        })
    }
}
```

---

### Phase 3: Status and QR Endpoints (Week 5)

**TASK-033: GET /v1/status/:id Handler**

```go
func handleStatus(c *gin.Context, db *sql.DB) {
    requestID := c.Param("id")

    request, err := getRequest(db, requestID)
    if err != nil {
        c.JSON(404, gin.H{"error": "request_not_found"})
        return
    }

    response := map[string]interface{}{
        "request_id": requestID,
        "status":     request.Status,
        "created_at": request.CreatedAt,
        "updated_at": request.UpdatedAt,
    }

    if request.Status == "completed" {
        cert, _ := getCertification(db, requestID)
        response["certification"] = cert
    } else if request.Status == "failed" {
        response["error"] = request.Error
    }

    c.JSON(200, response)
}
```

**TASK-034: GET /v1/qr/:id Handler**

```go
func handleQR(c *gin.Context, mcpClients *MCPClients, db *sql.DB) {
    requestID := c.Param("id")
    format := c.DefaultQuery("format", "png")

    request, _ := getRequest(db, requestID)
    if request == nil {
        c.JSON(404, gin.H{"error": "request_not_found"})
        return
    }

    // 1. Encode payment for QR
    encodeResult, _ := mcpClients.QRCode.CallTool("encode_x402_to_qr", map[string]interface{}{
        "payment_requirements": request.PaymentRequirements,
        "callback_url":         "https://certify.ar4s.com/v1/pay",
    })

    eip681URI := extractString(encodeResult, "eip681_uri")

    // 2. Generate QR code
    if format == "ascii" {
        asciiResult, _ := mcpClients.QRCode.CallTool("generate_qr_ascii", map[string]interface{}{
            "data": eip681URI,
        })
        c.String(200, extractString(asciiResult, "ascii_qr"))
    } else {
        imageResult, _ := mcpClients.QRCode.CallTool("generate_qr_image", map[string]interface{}{
            "data":   eip681URI,
            "format": format,
        })
        imgData, _ := base64.StdEncoding.DecodeString(extractString(imageResult, "image_data"))
        c.Data(200, "image/"+format, imgData)
    }
}
```

---

### Phase 4: Retry Queue (Week 6)

**TASK-035: Retry Queue Implementation**

```go
type RetryQueue struct {
    db        *sql.DB
    redis     *redis.Client
    mcpClients *MCPClients
}

func (q *RetryQueue) Start(ctx context.Context) {
    ticker := time.NewTicker(10 * time.Second)
    defer ticker.Stop()

    for {
        select {
        case <-ticker.C:
            q.processRetries()
        case <-ctx.Done():
            return
        }
    }
}

func (q *RetryQueue) processRetries() {
    // Get items from Redis sorted set where score <= now
    now := time.Now().Unix()
    items, _ := q.redis.ZRangeByScore(ctx, "retry_queue", &redis.ZRangeBy{
        Min:   "-inf",
        Max:   strconv.FormatInt(now, 10),
        Count: 10,
    }).Result()

    for _, requestID := range items {
        go q.retryRequest(requestID)
    }
}

func (q *RetryQueue) retryRequest(requestID string) {
    request, _ := getRequest(q.db, requestID)

    // Attempt certification
    err := certifyDataWorkflow(q.mcpClients, request)

    if err == nil {
        // Success - remove from queue
        q.redis.ZRem(ctx, "retry_queue", requestID)
        updateRequestStatus(q.db, requestID, "completed")
    } else {
        // Failure - increment retry count
        retryCount := incrementRetryCount(q.db, requestID)

        if retryCount >= 10 {
            // Max retries - move to DLQ
            q.redis.ZRem(ctx, "retry_queue", requestID)
            q.redis.SAdd(ctx, "dlq", requestID)
            updateRequestStatus(q.db, requestID, "failed")
        } else {
            // Schedule next retry (exponential backoff)
            nextRetry := calculateNextRetry(retryCount)
            q.redis.ZAdd(ctx, "retry_queue", &redis.Z{
                Score:  float64(nextRetry),
                Member: requestID,
            })
        }
    }
}
```

---

### Phase 5: Observability (Week 6)

**TASK-036: Prometheus Metrics**

```go
var (
    certificationTotal = promauto.NewCounterVec(
        prometheus.CounterOpts{
            Name: "certify_certifications_total",
        },
        []string{"status"},
    )

    certificationDuration = promauto.NewHistogramVec(
        prometheus.HistogramOpts{
            Name:    "certify_certification_duration_seconds",
            Buckets: []float64{1, 2, 5, 10, 20, 30, 60},
        },
        []string{"client_type"},
    )

    // More metrics...
)
```

**TASK-037: Structured Logging**

```go
logger.Info("certification completed",
    zap.String("request_id", requestID),
    zap.String("tx_id", txID),
    zap.Duration("duration", duration),
)
```

---

## Milestone Checklist

- [ ] All 4 endpoints operational
- [ ] All 4 MCP clients connected
- [ ] State machine works correctly
- [ ] Database migrations tested
- [ ] Retry queue functional
- [ ] 80%+ code coverage
- [ ] Integration tests pass
- [ ] Performance meets SLA (P95 < 10s)

---

## Testing Commands

```bash
# Unit tests
go test ./api/handlers/... -v

# Integration tests
go test ./tests/integration/... -v

# E2E tests (testnets)
E2E_TEST_ENABLED=true go test ./tests/e2e/... -v

# Start server
go run ./proxy/main.go
```

---

## References

- Requirements: `#[[file:requirements.md]]`
- Design: `#[[file:design.md]]`
- API Standards: `#[[file:../../steering/api-standards.md]]`
