---
inclusion: always
---

# API Standards

This document defines conventions for all APIs in the certify.ar4s.com platform: HTTP REST APIs (proxy) and MCP Tool APIs (MCP servers).

## HTTP API Conventions (Proxy)

### Base URL
- Production: `https://certify.ar4s.com`
- Staging: `https://staging.certify.ar4s.com`
- Development: `http://localhost:8080`

### Versioning
- URL path versioning: `/v1/...`
- Version in path, not header (simpler for LLM clients)
- Breaking changes require new version: `/v2/...`

### Request Format

#### Headers
```http
Content-Type: application/json
X-API-Key: <api_key>           # Required for authentication
X-Request-ID: <unique_id>      # Optional: for request tracing
X-PAYMENT: <base64_payload>    # Only for payment submission
```

#### Body
- Always JSON for POST/PUT requests
- Use snake_case for field names
- Include `request_id` for idempotency

**Example:**
```json
{
  "request_id": "req_abc123",
  "data": "base64_encoded_data",
  "network": "base"
}
```

### Response Format

#### Success Responses
- Status codes: 200 (OK), 201 (Created), 202 (Accepted)
- Always JSON body
- Include relevant metadata

**Example (200 OK):**
```json
{
  "request_id": "req_abc123",
  "status": "completed",
  "certification": {
    "tx_id": "0x...",
    "block_id": "12345",
    "timestamp": "2025-10-28T12:35:56Z",
    "data_hash": "0x...",
    "verification_url": "https://explorer.circular-protocol.org/tx/0x..."
  },
  "completed_at": "2025-10-28T12:35:56Z"
}
```

**Example (202 Accepted - Async):**
```json
{
  "request_id": "req_abc123",
  "status": "certifying",
  "message": "Payment verified. Certification in progress.",
  "status_url": "/v1/status/req_abc123",
  "estimated_completion": "2025-10-28T12:36:30Z"
}
```

#### Error Responses
- Status codes: 400 (Bad Request), 401 (Unauthorized), 402 (Payment Required), 404 (Not Found), 429 (Rate Limited), 500 (Internal Server Error)
- Consistent error structure

**Standard Error Format:**
```json
{
  "error": "ERROR_CODE",
  "message": "Human-readable error message",
  "details": {
    "field": "Additional context"
  },
  "request_id": "req_abc123"
}
```

**Example (400 Bad Request):**
```json
{
  "error": "INVALID_DATA",
  "message": "Data exceeds maximum size of 10MB",
  "details": {
    "data_size_bytes": 12000000,
    "max_size_bytes": 10485760
  },
  "request_id": "req_abc123"
}
```

**Example (402 Payment Required):**
```json
{
  "error": "payment_required",
  "request_id": "req_unique_123",
  "quote": {
    "usdc_amount": "0.050000",
    "cirx_fee": 4.0,
    "valid_until": "2025-10-28T12:40:00Z"
  },
  "payment": {
    "x402_version": 1,
    "scheme": "exact",
    "network": "base",
    "maxAmountRequired": "50000",
    "asset": "0x036CbD53842c5426634e7929541eC2318f3dCF7e",
    "payTo": "0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb",
    "maxTimeoutSeconds": 300,
    "resource": "https://certify.ar4s.com/v1/certify",
    "description": "Certify data on Circular Protocol"
  },
  "payment_options": {
    "agent": { "instructions": "..." },
    "browser": { "deep_link": "..." },
    "mobile": { "qr_code_url": "..." }
  }
}
```

**Example (429 Rate Limited):**
```json
{
  "error": "RATE_LIMIT_EXCEEDED",
  "message": "Rate limit of 10 requests/minute exceeded",
  "details": {
    "limit": 10,
    "window_seconds": 60,
    "retry_after": "2025-10-28T12:36:00Z"
  }
}
```

### HTTP Status Code Usage

| Code | Usage |
|------|-------|
| 200 OK | Successful sync operation (certification completed) |
| 202 Accepted | Async operation initiated (payment verified, certification in progress) |
| 400 Bad Request | Invalid input (malformed JSON, missing fields, invalid data) |
| 401 Unauthorized | Missing or invalid X-API-Key |
| 402 Payment Required | Payment needed to proceed (x402 protocol) |
| 404 Not Found | Resource not found (e.g., unknown request_id) |
| 429 Too Many Requests | Rate limit exceeded |
| 500 Internal Server Error | Server-side failure (log and alert) |
| 503 Service Unavailable | Service temporarily down (maintenance, blockchain unavailable) |

### Idempotency

All POST endpoints support idempotency via `request_id`:
- First request: Process normally
- Duplicate `request_id`:
  - If status = `completed`: Return cached result (200 OK)
  - If status = `certifying` or `payment_pending`: Return 202 Accepted with status URL
  - If status = `failed`: Allow retry (reprocess request)

**Implementation:**
```go
existing, err := db.GetRequest(req.RequestID)
if err == nil {
    switch existing.Status {
    case "completed":
        return cached200Response(existing)
    case "certifying", "payment_pending":
        return accepted202Response(existing)
    case "failed":
        // Allow retry
    }
}
```

### CORS

Support browser clients:
- Allow Origins: Configurable whitelist (default: `*` for development)
- Allow Methods: `GET, POST, OPTIONS`
- Allow Headers: `Content-Type, X-API-Key, X-PAYMENT, X-Request-ID`
- Max Age: `3600` (1 hour)

**Middleware:**
```go
r.Use(cors.New(cors.Config{
    AllowOrigins:     []string{"https://app.example.com"},
    AllowMethods:     []string{"GET", "POST", "OPTIONS"},
    AllowHeaders:     []string{"Content-Type", "X-API-Key", "X-PAYMENT"},
    ExposeHeaders:    []string{"X-Request-ID"},
    AllowCredentials: false,
    MaxAge:           3600,
}))
```

### Rate Limiting

Default limits:
- Free tier: 10 requests/minute per API key
- Paid tier: 100 requests/minute per API key
- Burst: Allow 2x burst, then enforce strict limit

**Implementation:** Redis-based sliding window using INCR + EXPIRE

### Timeouts

- Client read timeout: 30 seconds
- Server write timeout: 30 seconds
- MCP tool call timeout: 10 seconds per tool
- Payment facilitator timeout: 5 seconds

---

## MCP Tool API Conventions

All MCP servers expose tools following Model Context Protocol standards.

### Tool Definition Structure

```json
{
  "name": "tool_name",
  "description": "Clear description of what this tool does",
  "inputSchema": {
    "type": "object",
    "properties": {
      "param_name": {
        "type": "string|integer|number|boolean|object",
        "description": "Parameter description",
        "default": "optional_default_value"
      }
    },
    "required": ["param1", "param2"]
  }
}
```

### Naming Conventions

- **Tool names**: `snake_case` (e.g., `create_payment_requirement`, `verify_payment`)
- **Parameters**: `snake_case` (e.g., `data_hash`, `payment_payload`)
- **Descriptive**: Name should clearly indicate action (verb + noun)

**Good Examples:**
- `create_payment_requirement`
- `verify_payment`
- `certify_data`
- `get_transaction_status`

**Bad Examples:**
- `payment` (not a verb)
- `cp` (abbreviation)
- `doStuff` (not descriptive)

### Input Validation

Always validate inputs in tool handlers:
- Check required fields are present
- Validate types match schema
- Validate constraints (min/max, regex patterns)
- Return clear error messages

**Example:**
```go
func handleCreatePayment(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    // Extract and validate input
    amount, ok := req.Params["amount"].(float64)
    if !ok || amount <= 0 {
        return nil, fmt.Errorf("invalid amount: must be positive number")
    }

    network, ok := req.Params["network"].(string)
    if !ok || !isValidNetwork(network) {
        return nil, fmt.Errorf("invalid network: must be one of [base, base-sepolia, arbitrum]")
    }

    // Process...
}
```

### Output Format

Tool responses must be JSON-serializable:
```json
{
  "content": [
    {
      "type": "text",
      "text": "{\"result\": \"data\"}"
    }
  ],
  "isError": false
}
```

**For success:**
```go
return &mcp.CallToolResult{
    Content: []interface{}{
        map[string]interface{}{
            "type": "text",
            "text": jsonString, // Serialize result to JSON string
        },
    },
    IsError: false,
}, nil
```

**For errors:**
```go
return &mcp.CallToolResult{
    Content: []interface{}{
        map[string]interface{}{
            "type": "text",
            "text": fmt.Sprintf("{\"error\": \"%s\"}", errMsg),
        },
    },
    IsError: true,
}, nil
```

### Error Handling

MCP tools should return structured errors:

**Structure:**
```json
{
  "error": "ERROR_CODE",
  "message": "Human-readable message",
  "details": {}
}
```

**Example:**
```go
errorResponse := map[string]interface{}{
    "error":   "INVALID_SIGNATURE",
    "message": "EIP-3009 signature verification failed",
    "details": map[string]interface{}{
        "expected_signer": "0x123...",
        "recovered_signer": "0x456...",
    },
}
jsonBytes, _ := json.Marshal(errorResponse)
return &mcp.CallToolResult{
    Content: []interface{}{
        map[string]interface{}{
            "type": "text",
            "text": string(jsonBytes),
        },
    },
    IsError: true,
}, nil
```

### Documentation

Each tool must have:
1. **Clear description** in tool definition
2. **Parameter descriptions** in inputSchema
3. **Example usage** in comments

**Example:**
```go
// Tool: verify_payment
// Description: Verifies EIP-3009 payment authorization signature and parameters
// Parameters:
//   - payment_payload (string, required): Base64-encoded payment authorization
//   - expected_amount (number, required): Expected payment amount in USDC (6 decimals)
//   - expected_payer (string, required): Expected payer address (0x...)
// Returns:
//   - is_valid (boolean): Whether payment is valid
//   - error (string, optional): Error message if invalid
//   - tx_hash (string, optional): Transaction hash if settled
// Example:
//   {"payment_payload": "eyJ...", "expected_amount": 50000, "expected_payer": "0x..."}
func handleVerifyPayment(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    // Implementation...
}
```

### Tool Registration

Register tools in `main.go`:
```go
s := server.NewMCPServer("x402-mcp-server", "1.0.0",
    server.WithToolCapabilities(true),
)

s.AddTool(
    mcp.NewTool("create_payment_requirement",
        mcp.WithDescription("Generate x402 payment requirements for a certification request"),
        mcp.WithNumber("amount_usdc", mcp.Required(),
            mcp.Description("Payment amount in USDC (e.g., 0.05)")),
        mcp.WithString("network", mcp.Required(),
            mcp.Description("EVM network: base, base-sepolia, arbitrum")),
    ),
    handleCreatePaymentRequirement,
)
```

---

## Data Format Standards

### Timestamps
- Format: ISO 8601 with UTC timezone
- Example: `2025-10-28T12:35:56Z`
- Always use `time.RFC3339` in Go

### Ethereum Addresses
- Format: Lowercase hex with `0x` prefix
- Length: 42 characters (0x + 40 hex chars)
- Example: `0x742d35cc6634c0532925a3b844bc9e7595f0beb`

### Transaction Hashes
- Format: Lowercase hex with `0x` prefix
- Length: 66 characters (0x + 64 hex chars)
- Example: `0xabc123...`

### Data Hashes
- Algorithm: SHA-256
- Format: Lowercase hex with `0x` prefix
- Length: 66 characters

### Amounts

**USDC (6 decimals):**
- Atomic units: Integer (e.g., `50000` = 0.05 USDC)
- Display format: String with 6 decimals (e.g., `"0.050000"`)

**CIRX:**
- Display format: Float (e.g., `4.0`)
- Blockchain format: Depends on Circular Protocol spec

### Base64 Encoding
- Use standard base64 (not URL-safe variant)
- Go: `base64.StdEncoding.EncodeToString()`
- Decode: `base64.StdEncoding.DecodeString()`

---

## Logging Standards

### Structured Logging
Use Zap for structured JSON logs:

```go
logger.Info("payment verified",
    zap.String("request_id", reqID),
    zap.String("tx_hash", txHash),
    zap.Float64("amount_usdc", amount),
    zap.String("network", network),
)
```

### Log Levels
- **DEBUG**: Detailed diagnostic info (not in production)
- **INFO**: Normal operations (request received, payment verified, certification completed)
- **WARN**: Recoverable issues (retry queued, rate limit approaching)
- **ERROR**: Failures requiring attention (payment failed, certification error)

### Sensitive Data
**NEVER log:**
- Private keys
- Full API keys (log first 8 chars only)
- Payment signatures (log hash only)

---

## Testing Standards

### HTTP API Tests
- Unit tests: Mock MCP client, test handlers
- Integration tests: Real PostgreSQL + Redis, mock MCP servers
- E2E tests: Full stack with testnets

### MCP Tool Tests
- Unit tests: Test tool logic with mock dependencies
- Integration tests: Test with real MCP server running

### Test Naming
```go
func TestHandleCertify_Success(t *testing.T) { }
func TestHandleCertify_PaymentRequired(t *testing.T) { }
func TestHandleCertify_InvalidData(t *testing.T) { }
```

---

## References
- HTTP: https://httpwg.org/specs/rfc7231.html
- MCP Protocol: https://spec.modelcontextprotocol.io
- x402 Spec: https://github.com/coinbase/x402
- EIP-3009: https://eips.ethereum.org/EIPS/eip-3009
