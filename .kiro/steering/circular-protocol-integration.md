---
inclusion:
  fileMatch: ["**/circular-protocol-mcp-server/**", "**/circular/**", "**/*circular*"]
---

# Circular Protocol Integration

This steering file provides comprehensive guidance for implementing Circular Protocol blockchain certification, specifically for the `circular-protocol-mcp-server` component.

## What is Circular Protocol?

**Circular Protocol** is a Layer 1 blockchain designed for data certification and provenance. It provides immutable, timestamped records of data hashes.

**Key Characteristics:**
- Flat fee: 4 CIRX per certification transaction
- Consensus: Custom (not EVM-compatible)
- Native cryptocurrency: CIRX
- Interaction: HTTP REST API (no Go SDK available)
- Use case: Timestamping, data integrity proofs, audit trails

## circular-protocol-mcp-server Architecture

The `circular-protocol-mcp-server` is an MCP server that provides 4 tools for blockchain certification operations:

```
circular-protocol-mcp-server/
├── main.go                         # MCP server initialization
├── config.yaml                     # API URLs, wallet configuration
├── tools/
│   ├── get_nonce.go                # get_wallet_nonce tool
│   ├── certify_data.go             # certify_data tool
│   ├── tx_status.go                # get_transaction_status tool
│   └── get_proof.go                # get_certification_proof tool
├── internal/
│   ├── circular/                   # Circular Protocol API client
│   │   ├── client.go               # HTTP client
│   │   ├── types.go                # Request/response types
│   │   └── endpoints.go            # API endpoint constants
│   └── crypto/                     # Signing and hashing
│       ├── secp256k1.go            # Secp256k1 signature
│       └── hash.go                 # Transaction ID hashing
└── tests/
```

## Circular Protocol API Reference

### Base URL
- **Production:** `https://api.circular-protocol.org` (example, verify actual URL)
- **Testnet:** `https://testnet-api.circular-protocol.org` (example, verify actual URL)

### API Endpoints

#### 1. Get Wallet Nonce
**Endpoint:** `GET Circular_GetWalletNonce_`
**Purpose:** Retrieve current transaction nonce for a wallet

**Request:**
```http
GET /Circular_GetWalletNonce_?wallet={WALLET_ADDRESS}
```

**Response:**
```json
{
  "nonce": 42,
  "wallet": "abc123...",
  "status": "success"
}
```

**Notes:**
- Nonce increments with each transaction
- Must fetch fresh nonce before each certification transaction
- Nonce desync is a common failure cause (retry with fresh nonce)

#### 2. Add Transaction (Certify Data)
**Endpoint:** `POST Circular_AddTransaction_`
**Purpose:** Submit a certification transaction

**Request:**
```json
{
  "Type": "C_TYPE_CERTIFICATE",
  "From": "abc123...",
  "To": "abc123...",
  "Payload": "{\"Action\":\"CP_CERTIFICATE\",\"Data\":\"0xsha256hash...\"}",
  "Timestamp": 1698504000,
  "Nonce": 42,
  "PublicKey": "04abc123...",
  "Signature": "304502...",
  "TransactionID": "calculated_sha256_hash"
}
```

**Response:**
```json
{
  "status": "success",
  "transaction_id": "abc123...",
  "message": "Transaction accepted"
}
```

#### 3. Get Transaction Status
**Endpoint:** `GET /transaction/{transaction_id}`
**Purpose:** Poll transaction status

**Response:**
```json
{
  "transaction_id": "abc123...",
  "status": "Executed",
  "block_id": "12345",
  "timestamp": 1698504000,
  "payload": "{\"Action\":\"CP_CERTIFICATE\",\"Data\":\"0x...\"}"
}
```

**Status Values:**
- `"Pending"`: Transaction submitted but not yet confirmed
- `"Executed"`: Transaction confirmed and included in block
- `"Failed"`: Transaction rejected (insufficient balance, invalid signature, etc.)

---

## Tool Specifications

### 1. get_wallet_nonce

**Purpose:** Fetch current nonce for service wallet.

**Input:**
```json
{
  "wallet_address": "abc123def456789..."
}
```

**Output:**
```json
{
  "nonce": 42,
  "wallet": "abc123def456789...",
  "fetched_at": "2025-10-28T12:35:00Z"
}
```

**Implementation:**
```go
func handleGetWalletNonce(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    walletAddr := req.Params["wallet_address"].(string)

    url := fmt.Sprintf("%s/Circular_GetWalletNonce_?wallet=%s",
        config.CircularAPIURL, walletAddr)

    resp, err := http.Get(url)
    if err != nil {
        return errorResult("api_request_failed", err.Error())
    }
    defer resp.Body.Close()

    if resp.StatusCode != 200 {
        body, _ := ioutil.ReadAll(resp.Body)
        return errorResult("api_error", string(body))
    }

    var result struct {
        Nonce  int    `json:"nonce"`
        Wallet string `json:"wallet"`
        Status string `json:"status"`
    }
    json.NewDecoder(resp.Body).Decode(&result)

    if result.Status != "success" {
        return errorResult("nonce_fetch_failed", "API returned non-success status")
    }

    output := map[string]interface{}{
        "nonce":      result.Nonce,
        "wallet":     result.Wallet,
        "fetched_at": time.Now().UTC().Format(time.RFC3339),
    }

    return successResult(output)
}
```

---

### 2. certify_data

**Purpose:** Submit certification transaction to Circular Protocol blockchain.

**Input:**
```json
{
  "data_hash": "0xabc123...",
  "from_wallet": "service_wallet_address",
  "to_wallet": "service_wallet_address",
  "nonce": 42,
  "signature": "...",
  "public_key": "04..."
}
```

**Output (Success):**
```json
{
  "transaction_id": "abc123...",
  "status": "submitted",
  "submitted_at": "2025-10-28T12:35:00Z"
}
```

**Output (Failure):**
```json
{
  "error": "insufficient_balance",
  "message": "Wallet balance too low (need 4 CIRX)"
}
```

**Transaction Construction:**

1. **Build Payload:**
```go
payload := map[string]string{
    "Action": "CP_CERTIFICATE",
    "Data":   dataHash, // e.g., "0xabc123..."
}
payloadJSON, _ := json.Marshal(payload)
```

2. **Calculate Transaction ID:**
```go
// Transaction ID = SHA256(From + To + Payload + Timestamp)
func calculateTransactionID(from, to string, payload string, timestamp int64) string {
    concat := from + to + payload + strconv.FormatInt(timestamp, 10)
    hash := sha256.Sum256([]byte(concat))
    return hex.EncodeToString(hash[:])
}
```

3. **Sign Transaction ID with Secp256k1:**
```go
import (
    "github.com/ethereum/go-ethereum/crypto"
)

func signTransactionID(txID string, privateKey *ecdsa.PrivateKey) (string, error) {
    hash := crypto.Keccak256Hash([]byte(txID))
    signature, err := crypto.Sign(hash.Bytes(), privateKey)
    if err != nil {
        return "", err
    }

    // Convert to DER format (Circular Protocol expects this)
    return encodeDER(signature), nil
}
```

4. **Submit Transaction:**
```go
tx := CircularTransaction{
    Type:          "C_TYPE_CERTIFICATE",
    From:          fromWallet,
    To:            toWallet,
    Payload:       string(payloadJSON),
    Timestamp:     time.Now().Unix(),
    Nonce:         nonce,
    PublicKey:     hex.EncodeToString(crypto.FromECDSAPub(&privateKey.PublicKey)),
    Signature:     signature,
    TransactionID: txID,
}

resp, err := http.Post(config.CircularAPIURL+"/Circular_AddTransaction_",
    "application/json", json.Marshal(tx))
```

**Error Handling:**
- `insufficient_balance`: Wallet out of CIRX (alert operator immediately)
- `invalid_nonce`: Nonce desync (fetch fresh nonce and retry)
- `invalid_signature`: Check private key configuration
- `payload_too_large`: Data hash should be fixed size (32 bytes)

---

### 3. get_transaction_status

**Purpose:** Poll transaction status until "Executed" or timeout.

**Input:**
```json
{
  "tx_id": "abc123..."
}
```

**Output:**
```json
{
  "transaction_id": "abc123...",
  "status": "Executed",
  "block_id": "12345",
  "timestamp": 1698504000
}
```

**Implementation:**
```go
func handleGetTransactionStatus(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    txID := req.Params["tx_id"].(string)

    url := fmt.Sprintf("%s/transaction/%s", config.CircularAPIURL, txID)

    resp, err := http.Get(url)
    if err != nil {
        return errorResult("api_request_failed", err.Error())
    }
    defer resp.Body.Close()

    if resp.StatusCode == 404 {
        return errorResult("transaction_not_found", "TX ID not found on blockchain")
    }

    var result CircularTransaction
    json.NewDecoder(resp.Body).Decode(&result)

    output := map[string]interface{}{
        "transaction_id": result.TransactionID,
        "status":         result.Status,
        "block_id":       result.BlockID,
        "timestamp":      result.Timestamp,
    }

    return successResult(output)
}
```

**Polling Strategy:**
- Initial delay: 500ms
- Poll interval: 1 second
- Max polls: 30 (30 seconds timeout)
- Stop polling when status = "Executed" or "Failed"

---

### 4. get_certification_proof

**Purpose:** Retrieve full certification proof for verified transaction.

**Input:**
```json
{
  "tx_id": "abc123..."
}
```

**Output:**
```json
{
  "tx_id": "abc123...",
  "block_id": "12345",
  "timestamp": "2025-10-28T12:35:56Z",
  "data_hash": "0xabc123...",
  "verification_url": "https://explorer.circular-protocol.org/tx/abc123"
}
```

**Implementation:**
```go
func handleGetCertificationProof(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    txID := req.Params["tx_id"].(string)

    // Fetch full transaction details
    tx, err := getTransaction(txID)
    if err != nil {
        return errorResult("fetch_failed", err.Error())
    }

    // Parse payload to extract data hash
    var payload struct {
        Action string `json:"Action"`
        Data   string `json:"Data"`
    }
    json.Unmarshal([]byte(tx.Payload), &payload)

    proof := map[string]interface{}{
        "tx_id":            tx.TransactionID,
        "block_id":         tx.BlockID,
        "timestamp":        time.Unix(tx.Timestamp, 0).UTC().Format(time.RFC3339),
        "data_hash":        payload.Data,
        "verification_url": fmt.Sprintf("https://explorer.circular-protocol.org/tx/%s", tx.TransactionID),
    }

    return successResult(proof)
}
```

---

## Wallet Management

### Service Wallet Configuration

**config.yaml:**
```yaml
circular_protocol:
  api_url: "https://api.circular-protocol.org"
  testnet_api_url: "https://testnet-api.circular-protocol.org"

  service_wallet:
    address: "abc123def456789..."
    private_key_env: "CIRCULAR_PRIVATE_KEY"  # Load from environment

  transaction:
    default_timeout_seconds: 30
    fee_cirx: 4.0
```

**Environment Variables:**
```bash
CIRCULAR_PRIVATE_KEY=<encrypted_or_plain_private_key>
CIRCULAR_API_URL=https://api.circular-protocol.org
```

### Wallet Balance Monitoring

The proxy service (not MCP server) monitors CIRX balance:

**Alert Thresholds:**
- **Warning:** Balance < 100 CIRX (25 certifications remaining)
- **Critical:** Balance < 40 CIRX (10 certifications remaining)
- **Blocking:** Balance < 4 CIRX (cannot process new certifications)

**Monitoring:**
```go
// Check balance every 5 minutes
func monitorWalletBalance(walletAddr string) {
    balance := getWalletBalance(walletAddr) // API call

    if balance < 4.0 {
        alertCritical("CIRX wallet depleted")
        pauseCertifications()
    } else if balance < 40.0 {
        alertWarning(fmt.Sprintf("CIRX balance low: %.2f", balance))
    }

    // Update Prometheus metric
    cirxWalletBalanceGauge.Set(balance)
}
```

---

## Cryptography

### Secp256k1 Signing

Circular Protocol uses **Secp256k1** (same curve as Bitcoin/Ethereum).

**Key Generation:**
```go
import (
    "crypto/ecdsa"
    "github.com/ethereum/go-ethereum/crypto"
)

// Generate new key pair
privateKey, err := crypto.GenerateKey()
if err != nil {
    panic(err)
}

// Export private key (hex)
privateKeyHex := hex.EncodeToString(crypto.FromECDSA(privateKey))

// Export public key (uncompressed, 65 bytes)
publicKeyBytes := crypto.FromECDSAPub(&privateKey.PublicKey)
publicKeyHex := hex.EncodeToString(publicKeyBytes)

// Derive address (Circular Protocol format)
// NOTE: Circular Protocol address format may differ from Ethereum
// Verify with Circular Protocol documentation
address := crypto.PubkeyToAddress(privateKey.PublicKey).Hex()
```

**Signing:**
```go
func signData(data []byte, privateKey *ecdsa.PrivateKey) ([]byte, error) {
    // Hash data
    hash := crypto.Keccak256Hash(data)

    // Sign hash
    signature, err := crypto.Sign(hash.Bytes(), privateKey)
    if err != nil {
        return nil, err
    }

    // signature is 65 bytes: [R || S || V]
    return signature, nil
}
```

**DER Encoding (if required by Circular Protocol):**
```go
// Some blockchains require DER-encoded signatures
// Verify with Circular Protocol docs whether DER encoding is needed
func encodeDERSignature(r, s *big.Int) []byte {
    // Implementation depends on Circular Protocol requirements
    // Use standard ASN.1 DER encoding if needed
}
```

---

## Error Handling

### Common Errors and Resolutions

| Error | Cause | Resolution |
|-------|-------|------------|
| `insufficient_balance` | Wallet CIRX balance < 4 | Alert operator, pause certifications until refilled |
| `invalid_nonce` | Nonce desync or already used | Fetch fresh nonce via `get_wallet_nonce` and retry |
| `invalid_signature` | Wrong private key or signing error | Verify private key configuration |
| `transaction_not_found` | TX ID not on blockchain | Check if submission succeeded; may need resubmission |
| `api_timeout` | Circular Protocol API slow/down | Retry with exponential backoff |
| `payload_invalid` | Malformed payload JSON | Validate payload structure before submission |

### Retry Strategy

**For transient failures:**
```go
func certifyDataWithRetry(dataHash string, maxRetries int) error {
    for attempt := 1; attempt <= maxRetries; attempt++ {
        // Fetch fresh nonce each attempt (critical!)
        nonce, err := getWalletNonce(serviceWalletAddr)
        if err != nil {
            return err
        }

        // Attempt certification
        err = certifyData(dataHash, nonce)
        if err == nil {
            return nil // Success
        }

        // Check if retryable
        if !isRetryableError(err) {
            return err // Permanent failure
        }

        // Exponential backoff
        backoff := time.Duration(math.Pow(2, float64(attempt))) * time.Second
        time.Sleep(backoff)
    }

    return errors.New("max_retries_exceeded")
}
```

---

## Testing

### Unit Tests

```go
func TestCertifyData_Success(t *testing.T) {
    // Given: valid data hash and wallet
    // When: certify_data tool called
    // Then: returns transaction_id and status="submitted"
}

func TestCertifyData_InvalidNonce(t *testing.T) {
    // Given: incorrect nonce
    // When: certify_data tool called
    // Then: returns error="invalid_nonce"
}

func TestGetTransactionStatus_Pending(t *testing.T) {
    // Given: recently submitted transaction
    // When: get_transaction_status called
    // Then: returns status="Pending"
}

func TestGetTransactionStatus_Executed(t *testing.T) {
    // Given: confirmed transaction
    // When: get_transaction_status called
    // Then: returns status="Executed" with block_id
}
```

### Integration Tests (Testnet)

**Prerequisites:**
- Testnet wallet with CIRX balance
- Access to Circular Protocol testnet API

**Test Flow:**
1. Get wallet nonce
2. Certify test data hash
3. Poll transaction status until "Executed"
4. Verify certification proof
5. Confirm on block explorer

**Test Data:**
```go
testDataHash := "0x" + hex.EncodeToString(sha256.Sum256([]byte("test data"))[:])
```

---

## Configuration

### config.yaml

```yaml
circular_protocol:
  # API Configuration
  api_url: "https://api.circular-protocol.org"
  testnet_api_url: "https://testnet-api.circular-protocol.org"
  api_timeout: "10s"

  # Wallet Configuration
  service_wallet:
    address: "abc123def456789abcdef..."
    private_key_env: "CIRCULAR_PRIVATE_KEY"

  # Transaction Configuration
  transaction:
    default_timeout_seconds: 30
    fee_cirx: 4.0
    max_retries: 3
    retry_backoff_base_seconds: 2

  # Monitoring
  balance_check_interval: "5m"
  low_balance_threshold_cirx: 100
  critical_balance_threshold_cirx: 40
```

---

## Block Explorer

**URL Format:**
```
https://explorer.circular-protocol.org/tx/{transaction_id}
```

**Use for:**
- Manual verification of certifications
- Debugging failed transactions
- User-facing proof links

---

## References

- Circular Protocol Documentation: https://circular-protocol.gitbook.io/standard-apis
- Secp256k1 (go-ethereum): https://pkg.go.dev/github.com/ethereum/go-ethereum/crypto
- SHA-256: https://pkg.go.dev/crypto/sha256
