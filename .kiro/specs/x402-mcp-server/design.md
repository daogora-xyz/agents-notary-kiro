# x402-mcp-server Design

**Component:** x402-mcp-server
**Purpose:** Payment operations MCP server implementing x402 protocol and EIP-3009
**Version:** 1.0.0

---

## Architecture Overview

```
┌─────────────────────────────────────────────────────────┐
│              x402-mcp-server (MCP Server)               │
│                                                         │
│  ┌───────────────────────────────────────────────────┐ │
│  │              MCP Server Layer                     │ │
│  │  - Tool registration (5 tools)                    │ │
│  │  - Stdio transport                                │ │
│  │  - Request/response handling                      │ │
│  └───────────┬───────────────────────────────────────┘ │
│              │                                          │
│  ┌───────────▼───────────────────────────────────────┐ │
│  │              Tool Handlers                        │ │
│  │  • create_payment_requirement                     │ │
│  │  • verify_payment                                 │ │
│  │  • settle_payment                                 │ │
│  │  • generate_browser_link                          │ │
│  │  • encode_payment_for_qr                          │ │
│  └───────┬──────────┬──────────┬─────────────────────┘ │
│          │          │          │                        │
│  ┌───────▼──┐  ┌───▼──────┐  ┌▼────────────┐          │
│  │ x402     │  │ eip3009  │  │ facilitator │          │
│  │ logic    │  │ crypto   │  │ client      │          │
│  └──────────┘  └──────────┘  └─────────────┘          │
└─────────────────────────────────────────────────────────┘
           │              │              │
           │              │              │
           ▼              ▼              ▼
    ┌─────────┐   ┌──────────┐   ┌──────────────┐
    │ Config  │   │ go-eth   │   │ x402         │
    │ (YAML)  │   │ crypto   │   │ Facilitator  │
    └─────────┘   └──────────┘   └──────────────┘
```

---

## Component Structure

### Directory Layout

```
x402-mcp-server/
├── main.go                      # Server initialization
├── config.yaml                  # Configuration
│
├── tools/                       # Tool handlers (exported)
│   ├── create_payment.go        # create_payment_requirement
│   ├── verify_payment.go        # verify_payment
│   ├── settle_payment.go        # settle_payment
│   ├── browser_link.go          # generate_browser_link
│   └── encode_qr.go             # encode_payment_for_qr
│
├── internal/                    # Internal packages (unexported)
│   ├── x402/
│   │   ├── requirements.go      # Payment requirement generation
│   │   └── constants.go         # x402 spec constants
│   ├── eip3009/
│   │   ├── verify.go            # Signature verification
│   │   ├── hash.go              # EIP-712 hashing
│   │   └── types.go             # Authorization structures
│   └── facilitator/
│       ├── client.go            # HTTP client
│       └── types.go             # Request/response types
│
└── tests/
    ├── tools_test.go            # Tool handler tests
    ├── eip3009_test.go          # EIP-3009 crypto tests
    └── integration_test.go      # Integration tests
```

---

## Data Models

### Payment Requirement

```go
type PaymentRequirement struct {
    X402Version        int    `json:"x402_version"`
    Scheme             string `json:"scheme"`
    Network            string `json:"network"`
    MaxAmountRequired  string `json:"maxAmountRequired"`  // Atomic units
    Asset              string `json:"asset"`               // USDC contract address
    PayTo              string `json:"payTo"`               // Recipient address
    MaxTimeoutSeconds  int    `json:"maxTimeoutSeconds"`
    Resource           string `json:"resource"`            // Protected resource URL
    Description        string `json:"description,omitempty"`
}
```

### EIP-3009 Authorization

```go
type EIP3009Authorization struct {
    From        string `json:"from"`         // Payer address
    To          string `json:"to"`           // Recipient address
    Value       string `json:"value"`        // Amount in atomic units
    ValidAfter  int64  `json:"validAfter"`   // Unix timestamp
    ValidBefore int64  `json:"validBefore"`  // Unix timestamp
    Nonce       string `json:"nonce"`        // 32-byte hex nonce
    Token       string `json:"token"`        // USDC contract address
    ChainID     int    `json:"chainId"`      // Network chain ID
}
```

### Verification Result

```go
type VerificationResult struct {
    IsValid      bool   `json:"is_valid"`
    PayerAddress string `json:"payer_address,omitempty"`
    Amount       string `json:"amount,omitempty"`
    Nonce        string `json:"nonce,omitempty"`
    ValidUntil   string `json:"valid_until,omitempty"`
    Error        string `json:"error,omitempty"`
    Details      string `json:"details,omitempty"`
}
```

### Settlement Result

```go
type SettlementResult struct {
    Settled     bool   `json:"settled"`
    TxHash      string `json:"tx_hash,omitempty"`
    BlockNumber int64  `json:"block_number,omitempty"`
    SettledAt   string `json:"settled_at,omitempty"`
    Error       string `json:"error,omitempty"`
    Retryable   bool   `json:"retryable,omitempty"`
}
```

---

## Tool Specifications

### Tool 1: create_payment_requirement

**MCP Definition:**
```go
mcp.NewTool("create_payment_requirement",
    mcp.WithDescription("Generate x402 payment requirements for USDC payment"),
    mcp.WithString("amount_usdc", mcp.Required(),
        mcp.Description("Amount in USDC (e.g., '0.050000')")),
    mcp.WithString("network", mcp.Required(),
        mcp.Description("Network: base, base-sepolia, arbitrum")),
    mcp.WithString("pay_to", mcp.Required(),
        mcp.Description("Recipient Ethereum address (0x...)")),
    mcp.WithString("resource", mcp.Required(),
        mcp.Description("Protected resource URL")),
    mcp.WithString("description", mcp.Optional(),
        mcp.Description("Human-readable payment description")),
)
```

**Handler Pseudocode:**
```go
func HandleCreatePaymentRequirement(req CallToolRequest) (*CallToolResult, error) {
    // 1. Extract and validate parameters
    amountUSDC := validateUSDCAmount(req.Params["amount_usdc"])
    network := validateNetwork(req.Params["network"])
    payTo := validateAddress(req.Params["pay_to"])
    resource := validateURL(req.Params["resource"])

    // 2. Load network configuration
    networkConfig := config.Networks[network]

    // 3. Convert USDC to atomic units (multiply by 1e6)
    atomicAmount := decimalToAtomic(amountUSDC, 6)

    // 4. Build payment requirement
    requirement := PaymentRequirement{
        X402Version:       1,
        Scheme:            "exact",
        Network:           network,
        MaxAmountRequired: atomicAmount,
        Asset:             networkConfig.USDCContract,
        PayTo:             payTo,
        MaxTimeoutSeconds: 300,
        Resource:          resource,
        Description:       req.Params["description"],
    }

    // 5. Return JSON result
    return successResult(requirement)
}
```

---

### Tool 2: verify_payment

**MCP Definition:**
```go
mcp.NewTool("verify_payment",
    mcp.WithDescription("Verify EIP-3009 payment authorization signature"),
    mcp.WithString("payment_header", mcp.Required(),
        mcp.Description("Base64-encoded X-PAYMENT header")),
    mcp.WithObject("payment_requirements", mcp.Required(),
        mcp.Description("Original payment requirements object")),
)
```

**Handler Pseudocode:**
```go
func HandleVerifyPayment(req CallToolRequest) (*CallToolResult, error) {
    // 1. Decode base64 payment header
    decoded := base64.StdEncoding.DecodeString(req.Params["payment_header"])

    // 2. Parse EIP-3009 authorization
    auth := parseEIP3009Authorization(decoded)
    requirements := parsePaymentRequirements(req.Params["payment_requirements"])

    // 3. Validate amount
    if auth.Value != requirements.MaxAmountRequired {
        return verificationError("amount_mismatch", ...)
    }

    // 4. Validate recipient
    if auth.To != requirements.PayTo {
        return verificationError("recipient_mismatch", ...)
    }

    // 5. Validate token contract
    if auth.Token != requirements.Asset {
        return verificationError("token_mismatch", ...)
    }

    // 6. Validate time window
    now := time.Now().Unix()
    if now < auth.ValidAfter || now >= auth.ValidBefore {
        return verificationError("expired", ...)
    }

    // 7. Check nonce uniqueness (via Redis or proxy call)
    if nonceExists(auth.Nonce) {
        return verificationError("duplicate_nonce", ...)
    }

    // 8. Recover signer from EIP-712 signature
    hash := hashEIP3009Authorization(auth)
    signer := recoverSigner(hash, signature)

    // 9. Verify signer matches from address
    if signer != auth.From {
        return verificationError("signer_mismatch", ...)
    }

    // 10. Return success
    return successResult(VerificationResult{
        IsValid:      true,
        PayerAddress: auth.From,
        Amount:       auth.Value,
        Nonce:        auth.Nonce,
        ValidUntil:   time.Unix(auth.ValidBefore, 0).Format(time.RFC3339),
    })
}
```

**EIP-712 Hashing:**
```go
func hashEIP3009Authorization(auth EIP3009Authorization) []byte {
    // 1. Domain separator
    domainSeparator := hashEIP712Domain(auth.ChainID, auth.Token)

    // 2. Type hash for receiveWithAuthorization
    typeHash := crypto.Keccak256Hash([]byte(
        "ReceiveWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)",
    ))

    // 3. Struct hash
    structHash := crypto.Keccak256(
        typeHash.Bytes(),
        leftPad32(common.HexToAddress(auth.From).Bytes()),
        leftPad32(common.HexToAddress(auth.To).Bytes()),
        leftPad32(new(big.Int).SetString(auth.Value, 10).Bytes()),
        leftPad32(big.NewInt(auth.ValidAfter).Bytes()),
        leftPad32(big.NewInt(auth.ValidBefore).Bytes()),
        common.HexToHash(auth.Nonce).Bytes(),
    )

    // 4. Final hash: keccak256("\x19\x01" || domainSeparator || structHash)
    return crypto.Keccak256(
        []byte("\x19\x01"),
        domainSeparator.Bytes(),
        structHash,
    )
}
```

---

### Tool 3: settle_payment

**MCP Definition:**
```go
mcp.NewTool("settle_payment",
    mcp.WithDescription("Settle payment on-chain via x402 facilitator"),
    mcp.WithString("payment_header", mcp.Required()),
    mcp.WithObject("payment_requirements", mcp.Required()),
    mcp.WithString("network", mcp.Required()),
)
```

**Handler Pseudocode:**
```go
func HandleSettlePayment(req CallToolRequest) (*CallToolResult, error) {
    network := req.Params["network"]
    facilitatorURL := config.Networks[network].FacilitatorURL + "/settle"

    // 1. Build facilitator request
    payload := map[string]interface{}{
        "payment":      req.Params["payment_header"],
        "requirements": req.Params["payment_requirements"],
    }

    // 2. POST to facilitator with timeout
    ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
    defer cancel()

    resp, err := httpClient.Post(ctx, facilitatorURL, payload)
    if err != nil {
        return settlementError("facilitator_unreachable", err, true)
    }

    // 3. Parse response
    if resp.StatusCode != 200 {
        return settlementError("facilitator_error", resp.Body, resp.StatusCode < 500)
    }

    var result struct {
        TxHash      string `json:"tx_hash"`
        BlockNumber int64  `json:"block_number"`
    }
    json.NewDecoder(resp.Body).Decode(&result)

    // 4. Return success
    return successResult(SettlementResult{
        Settled:     true,
        TxHash:      result.TxHash,
        BlockNumber: result.BlockNumber,
        SettledAt:   time.Now().UTC().Format(time.RFC3339),
    })
}
```

---

### Tool 4: generate_browser_link

**MCP Definition:**
```go
mcp.NewTool("generate_browser_link",
    mcp.WithDescription("Generate deep link for browser wallet"),
    mcp.WithObject("payment_requirements", mcp.Required()),
    mcp.WithString("wallet_type", mcp.Optional(),
        mcp.Description("Wallet: metamask, coinbase, rainbow (default: metamask)")),
)
```

**Handler Pseudocode:**
```go
func HandleGenerateBrowserLink(req CallToolRequest) (*CallToolResult, error) {
    requirements := parsePaymentRequirements(req.Params["payment_requirements"])
    walletType := req.Params["wallet_type"] // default: "metamask"

    var deepLink string
    switch walletType {
    case "metamask":
        deepLink = fmt.Sprintf(
            "https://metamask.app.link/send?token=%s&to=%s&value=%s",
            requirements.Asset, requirements.PayTo, requirements.MaxAmountRequired,
        )
    case "coinbase":
        deepLink = fmt.Sprintf(
            "https://go.cb-w.com/dapp?url=%s",
            url.QueryEscape(requirements.Resource),
        )
    case "rainbow":
        deepLink = fmt.Sprintf(
            "https://rnbwapp.com/wc?token=%s&recipient=%s&amount=%s",
            requirements.Asset, requirements.PayTo, requirements.MaxAmountRequired,
        )
    }

    return successResult(map[string]string{
        "deep_link": deepLink,
    })
}
```

---

### Tool 5: encode_payment_for_qr

**MCP Definition:**
```go
mcp.NewTool("encode_payment_for_qr",
    mcp.WithDescription("Encode payment data in EIP-681 format for QR code"),
    mcp.WithObject("payment_requirements", mcp.Required()),
    mcp.WithString("callback_url", mcp.Required(),
        mcp.Description("URL for wallet to POST signed payment")),
)
```

**Handler Pseudocode:**
```go
func HandleEncodePaymentForQR(req CallToolRequest) (*CallToolResult, error) {
    requirements := parsePaymentRequirements(req.Params["payment_requirements"])

    // Get chain ID for network
    chainID := config.Networks[requirements.Network].ChainID

    // Build EIP-681 URI
    eip681URI := fmt.Sprintf(
        "ethereum:%s@%d/transfer?address=%s&uint256=%s",
        requirements.Asset,
        chainID,
        requirements.PayTo,
        requirements.MaxAmountRequired,
    )

    return successResult(map[string]string{
        "eip681_uri": eip681URI,
    })
}
```

---

## Error Handling

### Error Response Structure

```go
type ErrorResult struct {
    Error   string                 `json:"error"`
    Message string                 `json:"message"`
    Details map[string]interface{} `json:"details,omitempty"`
}
```

### Error Codes

| Code | Description | Retryable |
|------|-------------|-----------|
| `invalid_amount` | Amount format invalid | No |
| `unsupported_network` | Network not supported | No |
| `invalid_address` | Address format invalid | No |
| `invalid_base64` | Cannot decode payment header | No |
| `amount_mismatch` | Payment amount incorrect | No |
| `recipient_mismatch` | Wrong recipient | No |
| `token_mismatch` | Wrong token contract | No |
| `expired` | Authorization expired | No |
| `not_yet_valid` | Authorization not active | Yes (wait) |
| `duplicate_nonce` | Nonce already used | No |
| `invalid_signature` | Signature verification failed | No |
| `signer_mismatch` | Signer doesn't match from | No |
| `facilitator_timeout` | Facilitator timeout | Yes |
| `facilitator_error` | Facilitator returned error | Maybe |

---

## Configuration Design

### config.yaml

```yaml
server:
  name: "x402-mcp-server"
  version: "1.0.0"
  log_level: "info"

networks:
  base:
    chain_id: 8453
    usdc_contract: "0x036CbD53842c5426634e7929541eC2318f3dCF7e"
    facilitator_url: "https://x402.org/facilitator"
  base-sepolia:
    chain_id: 84532
    usdc_contract: "0x036CbD53842c5426634e7929541eC2318f3dCF7e"
    facilitator_url: "https://x402.org/facilitator"
  arbitrum:
    chain_id: 42161
    usdc_contract: "0xaf88d065e77c8cC2239327C5EDb3A432268e5831"
    facilitator_url: "https://x402.org/facilitator"

tools:
  create_payment:
    default_timeout_seconds: 300

  verify_payment:
    nonce_check_method: "redis"  # or "skip" for testing

  settle_payment:
    timeout_seconds: 5
    max_retries: 3
```

---

## Testing Strategy

### Unit Tests

**Test Files:**
- `tools/create_payment_test.go`
- `tools/verify_payment_test.go`
- `tools/settle_payment_test.go`
- `internal/eip3009/verify_test.go`
- `internal/eip3009/hash_test.go`

**Test Cases:**
- Valid inputs return success
- Invalid inputs return appropriate errors
- Edge cases (expired auth, duplicate nonce, etc.)
- EIP-712 hashing matches test vectors

### Integration Tests

**Test Scenarios:**
1. Start MCP server
2. Call tools via MCP client
3. Verify responses
4. Test with mock facilitator

---

## Security Considerations

### Input Validation
- Validate all addresses (checksummed, 0x prefix)
- Validate amounts (positive, valid decimal)
- Validate networks (whitelist)
- Validate URLs (HTTPS only in production)

### Cryptography
- Use go-ethereum crypto library (battle-tested)
- Never log signatures or private keys
- Validate signature recovery

### Nonce Management
- Check nonce uniqueness before verification
- Store used nonces with expiration
- Prevent race conditions with atomic operations

---

## Dependencies

### External Libraries
```go
require (
    github.com/mark3labs/mcp-go v1.0.0
    github.com/ethereum/go-ethereum v1.13.0
    go.uber.org/zap v1.26.0
    gopkg.in/yaml.v3 v3.0.1
)
```

---

## References

- Requirements: `#[[file:requirements.md]]`
- Steering: `#[[file:../../steering/x402-integration.md]]`
- MCP Patterns: `#[[file:../../steering/mcp-server-patterns.md]]`
