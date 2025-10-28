---
inclusion:
  fileMatch: ["**/x402-mcp-server/**", "**/x402/**", "**/*x402*"]
---

# x402 Payment Protocol Integration

This steering file provides comprehensive guidance for implementing the x402 payment protocol, specifically for the `x402-mcp-server` component.

## What is x402?

**x402** is an open standard developed by Coinbase for HTTP-based cryptocurrency payments. It extends HTTP with a 402 "Payment Required" status code to initiate blockchain payment flows.

**Key Benefits:**
- Gasless USDC payments via EIP-3009
- Works with any HTTP client (no web3 library required)
- Universal wallet support (MetaMask, Coinbase Wallet, Rainbow)
- Facilitator handles blockchain complexity

**Protocol Flow:**
1. Client makes request without payment
2. Server returns 402 with payment requirements
3. Client signs EIP-3009 authorization
4. Client retries request with X-PAYMENT header
5. Server verifies signature and settles on-chain

## x402-mcp-server Architecture

The `x402-mcp-server` is an MCP server that provides 5 tools for payment operations:

```
x402-mcp-server/
├── main.go                         # MCP server initialization
├── config.yaml                     # Network configs, contract addresses
├── tools/
│   ├── create_payment.go           # create_payment_requirement tool
│   ├── verify_payment.go           # verify_payment tool
│   ├── settle_payment.go           # settle_payment tool
│   ├── browser_link.go             # generate_browser_link tool
│   └── encode_qr.go                # encode_payment_for_qr tool
├── internal/
│   ├── x402/                       # x402 protocol logic
│   │   ├── requirements.go         # Payment requirement generation
│   │   └── constants.go            # x402 spec constants
│   ├── eip3009/                    # EIP-3009 signature handling
│   │   ├── verify.go               # Signature verification
│   │   ├── hash.go                 # EIP-712 hashing
│   │   └── types.go                # Authorization data structures
│   └── facilitator/                # x402 facilitator client
│       ├── client.go               # HTTP client for facilitator
│       └── types.go                # Facilitator request/response types
└── tests/
```

## Tool Specifications

### 1. create_payment_requirement

**Purpose:** Generate x402-compliant payment requirements JSON.

**Input:**
```json
{
  "amount_usdc": "0.050000",
  "network": "base",
  "pay_to": "0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb",
  "resource": "https://certify.ar4s.com/v1/certify",
  "description": "Certify data on Circular Protocol"
}
```

**Output:**
```json
{
  "x402_version": 1,
  "scheme": "exact",
  "network": "base",
  "maxAmountRequired": "50000",
  "asset": "0x036CbD53842c5426634e7929541eC2318f3dCF7e",
  "payTo": "0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb",
  "maxTimeoutSeconds": 300,
  "resource": "https://certify.ar4s.com/v1/certify",
  "description": "Certify data on Circular Protocol"
}
```

**Implementation Notes:**
- Convert USDC decimal to atomic units (multiply by 1e6)
- Lookup USDC contract address for network from config
- Default timeout: 300 seconds (5 minutes)
- Validate all addresses are checksummed

**Configuration (config.yaml):**
```yaml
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
```

---

### 2. verify_payment

**Purpose:** Verify EIP-3009 payment authorization signature and parameters.

**Input:**
```json
{
  "payment_header": "base64_encoded_x_payment_header",
  "payment_requirements": {
    "maxAmountRequired": "50000",
    "asset": "0x036CbD53842c5426634e7929541eC2318f3dCF7e",
    "payTo": "0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb"
  }
}
```

**Output (Success):**
```json
{
  "is_valid": true,
  "payer_address": "0x123abc...",
  "amount": "50000",
  "nonce": "0x456def...",
  "valid_until": "2025-10-28T12:40:00Z"
}
```

**Output (Failure):**
```json
{
  "is_valid": false,
  "error": "invalid_signature",
  "details": "Recovered signer does not match 'from' address"
}
```

**Validation Steps (ALL must pass):**

1. **Decode Base64 Header**
```go
decoded, err := base64.StdEncoding.DecodeString(paymentHeader)
if err != nil {
    return verifyError("invalid_base64", "Cannot decode payment header")
}
```

2. **Parse EIP-3009 Authorization**
```go
type EIP3009Authorization struct {
    From        string `json:"from"`        // Payer address
    To          string `json:"to"`          // Recipient (payTo)
    Value       string `json:"value"`       // Amount in atomic units
    ValidAfter  int64  `json:"validAfter"`  // Unix timestamp
    ValidBefore int64  `json:"validBefore"` // Unix timestamp
    Nonce       string `json:"nonce"`       // Unique nonce (32 bytes hex)
}

auth := parseAuthorization(decoded)
```

3. **Validate Amount**
```go
if auth.Value != paymentRequirements.MaxAmountRequired {
    return verifyError("amount_mismatch",
        fmt.Sprintf("Expected %s, got %s", expected, auth.Value))
}
```

4. **Validate Recipient**
```go
if strings.ToLower(auth.To) != strings.ToLower(paymentRequirements.PayTo) {
    return verifyError("recipient_mismatch", "Payment recipient does not match")
}
```

5. **Validate Token Contract**
```go
if strings.ToLower(auth.Token) != strings.ToLower(paymentRequirements.Asset) {
    return verifyError("token_mismatch", "Payment token does not match")
}
```

6. **Validate Time Window**
```go
now := time.Now().Unix()
if now < auth.ValidAfter {
    return verifyError("not_yet_valid", "Payment authorization not yet active")
}
if now >= auth.ValidBefore {
    return verifyError("expired", "Payment authorization has expired")
}
```

7. **Check Nonce Uniqueness (Critical for replay prevention)**
```go
// This check should query the proxy's database via MCP tool call
// OR use shared Redis cache accessible to MCP server
exists := checkNonceExists(auth.Nonce)
if exists {
    return verifyError("duplicate_nonce", "Nonce already used")
}
```

8. **Recover Signer from Signature (EIP-712)**
```go
// Hash authorization per EIP-712 typed data
hash := hashEIP3009Authorization(auth)

// Recover public key from signature
pubKey, err := crypto.SigToPub(hash, signature)
if err != nil {
    return verifyError("signature_recovery_failed", err.Error())
}

// Convert to address
signer := crypto.PubkeyToAddress(*pubKey).Hex()
```

9. **Verify Signer Matches From Address**
```go
if strings.ToLower(signer) != strings.ToLower(auth.From) {
    return verifyError("signer_mismatch",
        fmt.Sprintf("Signer %s does not match from %s", signer, auth.From))
}
```

**EIP-712 Hashing Implementation:**
```go
func hashEIP3009Authorization(auth EIP3009Authorization) []byte {
    domainSeparator := hashEIP712Domain(auth.ChainID, auth.Token)

    // receiveWithAuthorization type hash
    typeHash := crypto.Keccak256Hash([]byte(
        "ReceiveWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)",
    ))

    // Encode struct hash
    structHash := crypto.Keccak256Hash(
        typeHash.Bytes(),
        common.HexToAddress(auth.From).Bytes(),
        common.HexToAddress(auth.To).Bytes(),
        big.NewInt(auth.Value).Bytes(),
        big.NewInt(auth.ValidAfter).Bytes(),
        big.NewInt(auth.ValidBefore).Bytes(),
        common.Hex ToHash(auth.Nonce).Bytes(),
    )

    // Final hash: keccak256("\x19\x01" || domainSeparator || structHash)
    return crypto.Keccak256([]byte("\x19\x01"), domainSeparator.Bytes(), structHash.Bytes())
}
```

---

### 3. settle_payment

**Purpose:** Submit payment to x402 facilitator for on-chain settlement.

**Input:**
```json
{
  "payment_header": "base64_encoded_payment",
  "payment_requirements": { /* ... */ },
  "network": "base"
}
```

**Output (Success):**
```json
{
  "settled": true,
  "tx_hash": "0xabc123...",
  "block_number": 12345678,
  "settled_at": "2025-10-28T12:35:54Z"
}
```

**Output (Failure):**
```json
{
  "settled": false,
  "error": "facilitator_timeout",
  "retryable": true
}
```

**Implementation:**

1. **HTTP POST to Facilitator**
```go
facilitatorURL := config.Networks[network].FacilitatorURL + "/settle"

payload := map[string]interface{}{
    "payment": paymentHeader,
    "requirements": paymentRequirements,
}

resp, err := http.Post(facilitatorURL, "application/json", jsonPayload)
if err != nil {
    return settlementError("facilitator_unreachable", err.Error(), true)
}
defer resp.Body.Close()
```

2. **Parse Response**
```go
if resp.StatusCode != 200 {
    body, _ := ioutil.ReadAll(resp.Body)
    return settlementError("facilitator_error", string(body), resp.StatusCode < 500)
}

var result struct {
    TxHash      string `json:"tx_hash"`
    BlockNumber int    `json:"block_number"`
}
json.NewDecoder(resp.Body).Decode(&result)
```

3. **Timeouts**
- HTTP timeout: 5 seconds
- Retry on timeout: Yes (retryable error)

---

### 4. generate_browser_link

**Purpose:** Generate deep link for browser wallet extensions.

**Input:**
```json
{
  "payment_requirements": { /* ... */ },
  "wallet_type": "metamask"
}
```

**Output:**
```json
{
  "deep_link": "https://metamask.app.link/send?token=0x036CbD...&to=0x742d35...&value=50000"
}
```

**Wallet-Specific Formats:**

**MetaMask:**
```
https://metamask.app.link/send?token={USDC_ADDRESS}&to={PAY_TO}&value={AMOUNT}
```

**Coinbase Wallet:**
```
https://go.cb-w.com/dapp?url=https://certify.ar4s.com/v1/certify
```

**Rainbow:**
```
https://rnbwapp.com/wc?token={USDC_ADDRESS}&recipient={PAY_TO}&amount={AMOUNT}
```

---

### 5. encode_payment_for_qr

**Purpose:** Encode payment data in EIP-681 format for QR code scanning.

**Input:**
```json
{
  "payment_requirements": { /* ... */ },
  "callback_url": "https://certify.ar4s.com/v1/pay"
}
```

**Output:**
```json
{
  "eip681_uri": "ethereum:0x036CbD53842c5426634e7929541eC2318f3dCF7e@8453/transfer?address=0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb&uint256=50000"
}
```

**EIP-681 Format:**
```
ethereum:{token_address}@{chain_id}/transfer?address={recipient}&uint256={amount}
```

**Example:**
```
ethereum:0x036CbD53842c5426634e7929541eC2318f3dCF7e@8453/transfer?address=0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb&uint256=50000
```

---

## Security Considerations

### Nonce Management
- **Storage:** Shared database or Redis accessible to both MCP server and proxy
- **Expiration:** Set TTL based on `validBefore` timestamp
- **Race Conditions:** Use atomic operations (Redis SETNX or database UNIQUE constraint)

**Redis Implementation:**
```go
func checkAndStoreNonce(nonce string, validBefore int64) (bool, error) {
    key := fmt.Sprintf("payment:nonce:%s", nonce)
    ttl := time.Unix(validBefore, 0).Sub(time.Now())

    // SETNX returns 1 if key didn't exist, 0 if it did
    result, err := redisClient.SetNX(ctx, key, "1", ttl).Result()
    return result, err
}
```

### Signature Verification
- Always use `crypto.SigToPub()` from go-ethereum (battle-tested)
- Never trust client-provided `from` address without signature verification
- Validate all fields before signature check (fail fast)

### Amount Handling
- Always use atomic units (wei, smallest denomination)
- Never use floating point for amounts
- Use `big.Int` for arithmetic

---

## Testing Guidelines

### Unit Tests
```go
func TestVerifyPayment_ValidSignature(t *testing.T) {
    // Given: valid EIP-3009 authorization
    // When: verify_payment called
    // Then: returns is_valid: true
}

func TestVerifyPayment_ExpiredAuthorization(t *testing.T) {
    // Given: authorization with validBefore in past
    // When: verify_payment called
    // Then: returns is_valid: false, error: "expired"
}

func TestVerifyPayment_DuplicateNonce(t *testing.T) {
    // Given: nonce already used
    // When: verify_payment called
    // Then: returns is_valid: false, error: "duplicate_nonce"
}
```

### Integration Tests
- Test with real testnet USDC contracts
- Test facilitator integration on Base Sepolia
- Test EIP-712 signature recovery with known test vectors

### Test Vectors
Use EIP-3009 official test vectors from Ethereum EIPs repository.

---

## Configuration

### Environment Variables
```bash
# Network selection
X402_DEFAULT_NETWORK=base

# Service wallet (receives payments)
X402_PAY_TO_ADDRESS=0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb

# Facilitator
X402_FACILITATOR_URL=https://x402.org/facilitator
X402_FACILITATOR_TIMEOUT=5s

# Redis (for nonce storage)
REDIS_URL=redis://localhost:6379/0
```

---

## Error Codes

| Code | Meaning | Retryable |
|------|---------|-----------|
| `invalid_base64` | Payment header not valid base64 | No |
| `amount_mismatch` | Payment amount doesn't match requirements | No |
| `recipient_mismatch` | Payment recipient wrong | No |
| `token_mismatch` | Wrong token contract | No |
| `expired` | Authorization expired | No |
| `not_yet_valid` | Authorization not yet active | Yes (wait) |
| `duplicate_nonce` | Nonce already used (replay attack) | No |
| `invalid_signature` | Signature verification failed | No |
| `signer_mismatch` | Recovered signer doesn't match from | No |
| `facilitator_timeout` | Facilitator request timed out | Yes |
| `facilitator_error` | Facilitator returned error | Maybe |

---

## References

- x402 Spec: https://github.com/coinbase/x402
- EIP-3009: https://eips.ethereum.org/EIPS/eip-3009
- EIP-712: https://eips.ethereum.org/EIPS/eip-712
- EIP-681 (Payment URIs): https://eips.ethereum.org/EIPS/eip-681
- go-ethereum crypto: https://pkg.go.dev/github.com/ethereum/go-ethereum/crypto
