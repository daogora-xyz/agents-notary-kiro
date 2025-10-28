# x402-mcp-server Implementation

**Component:** x402-mcp-server
**Purpose:** Payment operations MCP server implementing x402 protocol and EIP-3009
**Version:** 1.0.0

---

## Implementation Roadmap

### Phase 1: Foundation (Week 2, Day 1-2)

**TASK-005: x402-mcp-server Setup**
- [ ] Initialize Go module
- [ ] Create directory structure
- [ ] Set up basic main.go with MCP server
- [ ] Create config.yaml template
- [ ] Add dependencies to go.mod
- [ ] Test: Server starts and responds to tools/list

**Deliverables:**
- `main.go` with MCP server initialization
- `config.yaml` with network configurations
- `go.mod` with dependencies

**Acceptance Criteria:**
- Server starts without errors
- Responds to MCP protocol messages
- Lists 0 tools (not yet registered)

---

### Phase 2: Tool 1 - create_payment_requirement (Week 2, Day 2-3)

**TASK-006: Implement create_payment_requirement Tool**

**Files to Create:**
- `tools/create_payment.go`
- `internal/x402/requirements.go`
- `internal/x402/constants.go`
- `tools/create_payment_test.go`

**Implementation Steps:**

1. **Define PaymentRequirement struct** (`internal/x402/requirements.go`):
```go
package x402

type PaymentRequirement struct {
    X402Version       int    `json:"x402_version"`
    Scheme            string `json:"scheme"`
    Network           string `json:"network"`
    MaxAmountRequired string `json:"maxAmountRequired"`
    Asset             string `json:"asset"`
    PayTo             string `json:"payTo"`
    MaxTimeoutSeconds int    `json:"maxTimeoutSeconds"`
    Resource          string `json:"resource"`
    Description       string `json:"description,omitempty"`
}
```

2. **Implement tool handler** (`tools/create_payment.go`):
```go
package tools

func HandleCreatePaymentRequirement(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    // Extract parameters
    amountUSDC, ok := req.Params["amount_usdc"].(string)
    if !ok || amountUSDC == "" {
        return errorResult("invalid_amount", "amount_usdc is required")
    }

    network, ok := req.Params["network"].(string)
    if !ok {
        return errorResult("invalid_network", "network is required")
    }

    // Validate network
    networkConfig, exists := config.Networks[network]
    if !exists {
        return errorResult("unsupported_network",
            fmt.Sprintf("Network %s not supported", network))
    }

    // Convert USDC to atomic units
    atomicAmount, err := decimalToAtomic(amountUSDC, 6)
    if err != nil {
        return errorResult("invalid_amount", err.Error())
    }

    // Build requirement
    requirement := x402.PaymentRequirement{
        X402Version:       1,
        Scheme:            "exact",
        Network:           network,
        MaxAmountRequired: atomicAmount,
        Asset:             networkConfig.USDCContract,
        PayTo:             req.Params["pay_to"].(string),
        MaxTimeoutSeconds: 300,
        Resource:          req.Params["resource"].(string),
        Description:       getOptionalString(req.Params, "description"),
    }

    return successResult(requirement)
}
```

3. **Implement helper functions**:
```go
func decimalToAtomic(decimal string, decimals int) (string, error) {
    // Parse decimal string
    parts := strings.Split(decimal, ".")
    if len(parts) > 2 {
        return "", errors.New("invalid decimal format")
    }

    whole := parts[0]
    fraction := ""
    if len(parts) == 2 {
        fraction = parts[1]
    }

    // Pad or trim fraction to correct decimals
    if len(fraction) < decimals {
        fraction = fraction + strings.Repeat("0", decimals-len(fraction))
    } else if len(fraction) > decimals {
        fraction = fraction[:decimals]
    }

    // Combine and convert to big integer
    atomicStr := whole + fraction
    atomic := new(big.Int)
    atomic, ok := atomic.SetString(atomicStr, 10)
    if !ok {
        return "", errors.New("cannot convert to atomic units")
    }

    return atomic.String(), nil
}
```

4. **Register tool in main.go**:
```go
s.AddTool(
    mcp.NewTool("create_payment_requirement",
        mcp.WithDescription("Generate x402 payment requirements"),
        mcp.WithString("amount_usdc", mcp.Required()),
        mcp.WithString("network", mcp.Required()),
        mcp.WithString("pay_to", mcp.Required()),
        mcp.WithString("resource", mcp.Required()),
        mcp.WithString("description", mcp.Optional()),
    ),
    tools.HandleCreatePaymentRequirement,
)
```

5. **Write tests** (`tools/create_payment_test.go`):
```go
func TestHandleCreatePaymentRequirement_Success(t *testing.T) {
    req := mcp.CallToolRequest{
        Params: map[string]interface{}{
            "amount_usdc": "0.050000",
            "network":     "base",
            "pay_to":      "0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb",
            "resource":    "https://certify.ar4s.com/v1/certify",
        },
    }

    result, err := HandleCreatePaymentRequirement(req)

    assert.NoError(t, err)
    assert.False(t, result.IsError)

    var output x402.PaymentRequirement
    parseResult(result, &output)

    assert.Equal(t, "50000", output.MaxAmountRequired)
    assert.Equal(t, "base", output.Network)
}
```

**Acceptance Criteria:**
- Tool accepts valid inputs and returns payment requirements
- Converts USDC decimals to atomic units correctly
- Returns errors for invalid inputs
- All unit tests pass

---

### Phase 3: Tool 2 - verify_payment (Week 2, Day 3-5)

**TASK-007: Implement verify_payment Tool**

**Files to Create:**
- `tools/verify_payment.go`
- `internal/eip3009/types.go`
- `internal/eip3009/verify.go`
- `internal/eip3009/hash.go`
- `tools/verify_payment_test.go`
- `internal/eip3009/verify_test.go`

**Implementation Steps:**

1. **Define EIP-3009 types** (`internal/eip3009/types.go`):
```go
package eip3009

type Authorization struct {
    From        string `json:"from"`
    To          string `json:"to"`
    Value       string `json:"value"`
    ValidAfter  int64  `json:"validAfter"`
    ValidBefore int64  `json:"validBefore"`
    Nonce       string `json:"nonce"`
    Token       string `json:"token"`
    ChainID     int    `json:"chainId"`
}
```

2. **Implement EIP-712 hashing** (`internal/eip3009/hash.go`):
```go
package eip3009

import (
    "github.com/ethereum/go-ethereum/crypto"
    "github.com/ethereum/go-ethereum/common"
)

func HashAuthorization(auth Authorization) []byte {
    // Domain separator
    domainSeparator := hashDomain(auth.ChainID, auth.Token)

    // Type hash
    typeHash := crypto.Keccak256Hash([]byte(
        "ReceiveWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)",
    ))

    // Struct hash
    structHash := crypto.Keccak256(
        typeHash.Bytes(),
        leftPad32(common.HexToAddress(auth.From).Bytes()),
        leftPad32(common.HexToAddress(auth.To).Bytes()),
        leftPad32(new(big.Int).SetString(auth.Value, 10).Bytes()),
        leftPad32(big.NewInt(auth.ValidAfter).Bytes()),
        leftPad32(big.NewInt(auth.ValidBefore).Bytes()),
        common.HexToHash(auth.Nonce).Bytes(),
    )

    // Final hash
    return crypto.Keccak256(
        []byte("\x19\x01"),
        domainSeparator.Bytes(),
        structHash,
    )
}

func leftPad32(data []byte) []byte {
    padded := make([]byte, 32)
    copy(padded[32-len(data):], data)
    return padded
}
```

3. **Implement verification** (`internal/eip3009/verify.go`):
```go
package eip3009

func Verify(auth Authorization, signature []byte, requirements PaymentRequirement) error {
    // 1. Validate amount
    if auth.Value != requirements.MaxAmountRequired {
        return fmt.Errorf("amount_mismatch: expected %s, got %s",
            requirements.MaxAmountRequired, auth.Value)
    }

    // 2. Validate addresses
    if !strings.EqualFold(auth.To, requirements.PayTo) {
        return errors.New("recipient_mismatch")
    }

    if !strings.EqualFold(auth.Token, requirements.Asset) {
        return errors.New("token_mismatch")
    }

    // 3. Validate time window
    now := time.Now().Unix()
    if now < auth.ValidAfter {
        return errors.New("not_yet_valid")
    }
    if now >= auth.ValidBefore {
        return errors.New("expired")
    }

    // 4. Recover signer
    hash := HashAuthorization(auth)
    pubKey, err := crypto.SigToPub(hash, signature)
    if err != nil {
        return fmt.Errorf("invalid_signature: %w", err)
    }

    signer := crypto.PubkeyToAddress(*pubKey).Hex()

    // 5. Verify signer matches from
    if !strings.EqualFold(signer, auth.From) {
        return fmt.Errorf("signer_mismatch: expected %s, got %s",
            auth.From, signer)
    }

    return nil
}
```

4. **Implement tool handler** (`tools/verify_payment.go`):
```go
package tools

func HandleVerifyPayment(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    // 1. Decode payment header
    paymentHeader := req.Params["payment_header"].(string)
    decoded, err := base64.StdEncoding.DecodeString(paymentHeader)
    if err != nil {
        return errorResult("invalid_base64", "Cannot decode payment header")
    }

    // 2. Parse authorization
    var auth eip3009.Authorization
    if err := json.Unmarshal(decoded, &auth); err != nil {
        return errorResult("invalid_format", "Cannot parse authorization")
    }

    // 3. Parse requirements
    requirementsData, _ := json.Marshal(req.Params["payment_requirements"])
    var requirements x402.PaymentRequirement
    json.Unmarshal(requirementsData, &requirements)

    // 4. Extract signature (last 65 bytes)
    if len(decoded) < 65 {
        return errorResult("invalid_signature", "Signature too short")
    }
    signature := decoded[len(decoded)-65:]

    // 5. Verify
    if err := eip3009.Verify(auth, signature, requirements); err != nil {
        return errorResult(extractErrorCode(err), err.Error())
    }

    // 6. Check nonce (TODO: implement via Redis or proxy call)
    // For now, assume nonce is unique

    // 7. Return success
    result := VerificationResult{
        IsValid:      true,
        PayerAddress: auth.From,
        Amount:       auth.Value,
        Nonce:        auth.Nonce,
        ValidUntil:   time.Unix(auth.ValidBefore, 0).Format(time.RFC3339),
    }

    return successResult(result)
}
```

5. **Write comprehensive tests**:
```go
func TestVerifyPayment_Success(t *testing.T) {
    // Use known test vector from EIP-3009 spec
    // ...
}

func TestVerifyPayment_ExpiredAuthorization(t *testing.T) {
    // ...
}

func TestHashAuthorization_MatchesTestVector(t *testing.T) {
    // Use official EIP-3009 test vectors
    // ...
}
```

**Acceptance Criteria:**
- EIP-712 hashing matches official test vectors
- Signature verification works with known test cases
- All validation errors are caught and returned
- 90%+ code coverage

---

### Phase 4: Tool 3 - settle_payment (Week 2, Day 5)

**TASK-008: Implement settle_payment Tool**

**Files to Create:**
- `tools/settle_payment.go`
- `internal/facilitator/client.go`
- `internal/facilitator/types.go`
- `tools/settle_payment_test.go`

**Implementation Steps:**

1. **Implement facilitator client** (`internal/facilitator/client.go`):
```go
package facilitator

type Client struct {
    baseURL    string
    httpClient *http.Client
}

func NewClient(baseURL string) *Client {
    return &Client{
        baseURL: baseURL,
        httpClient: &http.Client{
            Timeout: 5 * time.Second,
        },
    }
}

func (c *Client) Settle(payment string, requirements interface{}) (*SettlementResponse, error) {
    payload := map[string]interface{}{
        "payment":      payment,
        "requirements": requirements,
    }

    body, _ := json.Marshal(payload)
    resp, err := c.httpClient.Post(c.baseURL+"/settle", "application/json", bytes.NewReader(body))
    if err != nil {
        return nil, fmt.Errorf("facilitator_unreachable: %w", err)
    }
    defer resp.Body.Close()

    if resp.StatusCode != 200 {
        body, _ := ioutil.ReadAll(resp.Body)
        return nil, fmt.Errorf("facilitator_error: %s", string(body))
    }

    var result SettlementResponse
    json.NewDecoder(resp.Body).Decode(&result)
    return &result, nil
}
```

2. **Implement tool handler** (`tools/settle_payment.go`):
```go
func HandleSettlePayment(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    network := req.Params["network"].(string)
    networkConfig := config.Networks[network]

    client := facilitator.NewClient(networkConfig.FacilitatorURL)

    result, err := client.Settle(
        req.Params["payment_header"].(string),
        req.Params["payment_requirements"],
    )

    if err != nil {
        retryable := strings.Contains(err.Error(), "timeout") ||
                     strings.Contains(err.Error(), "unreachable")
        return settlementError(err.Error(), retryable)
    }

    return successResult(SettlementResult{
        Settled:     true,
        TxHash:      result.TxHash,
        BlockNumber: result.BlockNumber,
        SettledAt:   time.Now().UTC().Format(time.RFC3339),
    })
}
```

3. **Write tests with mock facilitator**:
```go
func TestSettlePayment_Success(t *testing.T) {
    // Start mock HTTP server
    server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
        w.WriteHeader(200)
        json.NewEncoder(w).Encode(map[string]interface{}{
            "tx_hash":      "0xabc123",
            "block_number": 12345,
        })
    }))
    defer server.Close()

    // Test tool with mock facilitator
    // ...
}
```

**Acceptance Criteria:**
- Successfully calls facilitator API
- Handles timeouts and errors
- Returns tx_hash on success
- Tests use mock HTTP server

---

### Phase 5: Tools 4 & 5 - Browser Link and QR Encoding (Week 3, Day 1)

**TASK-009: Implement generate_browser_link**

**Files:** `tools/browser_link.go`, `tools/browser_link_test.go`

**Implementation:**
```go
func HandleGenerateBrowserLink(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    requirementsData, _ := json.Marshal(req.Params["payment_requirements"])
    var requirements x402.PaymentRequirement
    json.Unmarshal(requirementsData, &requirements)

    walletType := getOptionalString(req.Params, "wallet_type", "metamask")

    var deepLink string
    switch walletType {
    case "metamask":
        deepLink = fmt.Sprintf(
            "https://metamask.app.link/send?token=%s&to=%s&value=%s",
            requirements.Asset,
            requirements.PayTo,
            requirements.MaxAmountRequired,
        )
    case "coinbase":
        deepLink = fmt.Sprintf("https://go.cb-w.com/dapp?url=%s",
            url.QueryEscape(requirements.Resource))
    case "rainbow":
        deepLink = fmt.Sprintf(
            "https://rnbwapp.com/wc?token=%s&recipient=%s&amount=%s",
            requirements.Asset,
            requirements.PayTo,
            requirements.MaxAmountRequired,
        )
    default:
        return errorResult("unsupported_wallet", "Wallet type not supported")
    }

    return successResult(map[string]string{"deep_link": deepLink})
}
```

**TASK-010: Implement encode_payment_for_qr**

**Files:** `tools/encode_qr.go`, `tools/encode_qr_test.go`

**Implementation:**
```go
func HandleEncodePaymentForQR(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    requirementsData, _ := json.Marshal(req.Params["payment_requirements"])
    var requirements x402.PaymentRequirement
    json.Unmarshal(requirementsData, &requirements)

    chainID := config.Networks[requirements.Network].ChainID

    eip681URI := fmt.Sprintf(
        "ethereum:%s@%d/transfer?address=%s&uint256=%s",
        requirements.Asset,
        chainID,
        requirements.PayTo,
        requirements.MaxAmountRequired,
    )

    return successResult(map[string]string{"eip681_uri": eip681URI})
}
```

**Acceptance Criteria:**
- Generates correct deep links for all wallet types
- Generates valid EIP-681 URIs
- All tests pass

---

### Phase 6: Integration Testing (Week 3, Day 2)

**TASK-011: x402-mcp-server Integration Tests**

**Files:** `tests/integration_test.go`

**Test Scenarios:**
1. Start MCP server as subprocess
2. Connect via stdio MCP client
3. List tools (verify all 5 tools present)
4. Call create_payment_requirement
5. Call verify_payment with valid signature
6. Call settle_payment with mock facilitator
7. Call generate_browser_link
8. Call encode_payment_for_qr

**Example:**
```go
func TestMCPServer_Integration(t *testing.T) {
    // Start server
    cmd := exec.Command("go", "run", "./main.go")
    stdin, _ := cmd.StdinPipe()
    stdout, _ := cmd.StdoutPipe()
    cmd.Start()
    defer cmd.Process.Kill()

    // Create MCP client wrapper
    client := &MCPClient{stdin: stdin, stdout: stdout}

    // List tools
    tools, err := client.ListTools()
    assert.NoError(t, err)
    assert.Len(t, tools, 5)

    // Call create_payment_requirement
    result, err := client.CallTool("create_payment_requirement", map[string]interface{}{
        "amount_usdc": "0.050000",
        "network":     "base",
        "pay_to":      "0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb",
        "resource":    "https://certify.ar4s.com/v1/certify",
    })
    assert.NoError(t, err)
    assert.Contains(t, result, "maxAmountRequired")
}
```

**Acceptance Criteria:**
- Server starts and responds to MCP requests
- All 5 tools callable via MCP protocol
- Integration tests pass

---

## Milestone Checklist

**x402-mcp-server Complete When:**
- [ ] All 5 tools implemented and tested
- [ ] Unit test coverage > 90%
- [ ] Integration tests pass
- [ ] EIP-712 hashing matches test vectors
- [ ] EIP-3009 signature verification works
- [ ] Facilitator client handles errors gracefully
- [ ] Configuration loads from YAML
- [ ] Logging implemented with Zap
- [ ] All error codes documented
- [ ] Code reviewed and documented

---

## Testing Commands

```bash
# Run unit tests
go test ./tools/... -v

# Run with coverage
go test ./... -cover -coverprofile=coverage.out
go tool cover -html=coverage.out

# Run integration tests
go test ./tests/... -v

# Start server manually (for debugging)
go run ./main.go

# Test with MCP client
echo '{"jsonrpc":"2.0","method":"tools/list","id":1}' | go run ./main.go
```

---

## Deployment

### Build Binary
```bash
go build -o bin/x402-mcp-server ./main.go
```

### Docker Image
```dockerfile
FROM golang:1.23-alpine AS builder
WORKDIR /app
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN go build -o /x402-mcp-server ./main.go

FROM alpine:latest
COPY --from=builder /x402-mcp-server /x402-mcp-server
COPY config.yaml /config.yaml
ENTRYPOINT ["/x402-mcp-server"]
```

---

## References

- Requirements: `#[[file:requirements.md]]`
- Design: `#[[file:design.md]]`
- Steering: `#[[file:../../steering/x402-integration.md]]`
- MCP Patterns: `#[[file:../../steering/mcp-server-patterns.md]]`
- Testing Patterns: `#[[file:../../steering/testing-patterns.md]]`
