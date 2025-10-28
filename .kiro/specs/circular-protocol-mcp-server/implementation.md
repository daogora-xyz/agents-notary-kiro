# circular-protocol-mcp-server Implementation

**Component:** circular-protocol-mcp-server
**Version:** 1.0.0

---

## Implementation Tasks

### TASK-012: Server Setup (Week 3, Day 1)

- [ ] Initialize Go module
- [ ] Create directory structure (tools/, internal/, tests/)
- [ ] Set up main.go with MCP server
- [ ] Create config.yaml
- [ ] Add dependencies: mcp-go, go-ethereum

### TASK-013: Tool - get_wallet_nonce (Week 3, Day 1)

**Files:** `tools/get_nonce.go`, `internal/circular/client.go`

**Implementation:**
```go
// internal/circular/client.go
type Client struct {
    baseURL    string
    httpClient *http.Client
}

func (c *Client) GetWalletNonce(address string) (int, error) {
    url := fmt.Sprintf("%s/Circular_GetWalletNonce_?wallet=%s", c.baseURL, address)

    resp, err := c.httpClient.Get(url)
    if err != nil {
        return 0, err
    }
    defer resp.Body.Close()

    var result struct {
        Nonce  int    `json:"nonce"`
        Status string `json:"status"`
    }
    json.NewDecoder(resp.Body).Decode(&result)

    if result.Status != "success" {
        return 0, errors.New("API returned error")
    }

    return result.Nonce, nil
}

// tools/get_nonce.go
func HandleGetWalletNonce(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    address := req.Params["wallet_address"].(string)

    client := circular.NewClient(config.APIURL)
    nonce, err := client.GetWalletNonce(address)
    if err != nil {
        return errorResult("api_error", err.Error())
    }

    return successResult(map[string]interface{}{
        "nonce":      nonce,
        "wallet":     address,
        "fetched_at": time.Now().UTC().Format(time.RFC3339),
    })
}
```

**Tests:**
- Test successful nonce fetch
- Test API error handling
- Test invalid address

---

### TASK-014: Tool - certify_data (Week 3, Day 2-3)

**Files:** `tools/certify_data.go`, `internal/crypto/signing.go`

**Implementation:**
```go
// internal/crypto/signing.go
func SignTransactionID(txID string, privateKey *ecdsa.PrivateKey) (string, error) {
    hash := crypto.Keccak256Hash([]byte(txID))
    signature, err := crypto.Sign(hash.Bytes(), privateKey)
    if err != nil {
        return "", err
    }
    return hex.EncodeToString(signature), nil
}

// tools/certify_data.go
func HandleCertifyData(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    // 1. Extract parameters
    dataHash := req.Params["data_hash"].(string)
    fromWallet := req.Params["from_wallet"].(string)
    nonce := int(req.Params["nonce"].(float64))

    // 2. Load private key from env
    privKey, err := loadPrivateKey()
    if err != nil {
        return errorResult("key_load_failed", err.Error())
    }

    // 3. Build payload
    payload := CertificatePayload{
        Action: "CP_CERTIFICATE",
        Data:   dataHash,
    }
    payloadJSON, _ := json.Marshal(payload)

    // 4. Build transaction
    timestamp := time.Now().Unix()
    tx := CircularTransaction{
        Type:      "C_TYPE_CERTIFICATE",
        From:      fromWallet,
        To:        fromWallet,
        Payload:   string(payloadJSON),
        Timestamp: timestamp,
        Nonce:     nonce,
        PublicKey: hex.EncodeToString(crypto.FromECDSAPub(&privKey.PublicKey)),
    }

    // 5. Calculate transaction ID
    txID := calculateTransactionID(tx)
    tx.TransactionID = txID

    // 6. Sign transaction ID
    signature, err := SignTransactionID(txID, privKey)
    if err != nil {
        return errorResult("signing_failed", err.Error())
    }
    tx.Signature = signature

    // 7. Submit to API
    client := circular.NewClient(config.APIURL)
    result, err := client.SubmitTransaction(tx)
    if err != nil {
        return errorResult("submission_failed", err.Error())
    }

    return successResult(map[string]interface{}{
        "transaction_id": result.TransactionID,
        "status":         "submitted",
        "submitted_at":   time.Now().UTC().Format(time.RFC3339),
    })
}

func calculateTransactionID(tx CircularTransaction) string {
    concat := tx.From + tx.To + tx.Payload + strconv.FormatInt(tx.Timestamp, 10)
    hash := sha256.Sum256([]byte(concat))
    return hex.EncodeToString(hash[:])
}
```

**Tests:**
- Test transaction construction
- Test transaction ID calculation
- Test signature generation
- Test successful submission
- Test invalid nonce error
- Test insufficient balance error

---

### TASK-015: Tool - get_transaction_status (Week 3, Day 3)

**Files:** `tools/tx_status.go`

**Implementation:**
```go
func HandleGetTransactionStatus(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    txID := req.Params["tx_id"].(string)

    client := circular.NewClient(config.APIURL)
    tx, err := client.GetTransaction(txID)
    if err != nil {
        if strings.Contains(err.Error(), "not found") {
            return errorResult("transaction_not_found", "TX ID not found")
        }
        return errorResult("api_error", err.Error())
    }

    return successResult(map[string]interface{}{
        "transaction_id": tx.TransactionID,
        "status":         tx.Status,
        "block_id":       tx.BlockID,
        "timestamp":      tx.Timestamp,
    })
}
```

**Tests:**
- Test pending transaction
- Test executed transaction
- Test transaction not found
- Test API error handling

---

### TASK-016: Tool - get_certification_proof (Week 3, Day 4)

**Files:** `tools/get_proof.go`

**Implementation:**
```go
func HandleGetCertificationProof(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    txID := req.Params["tx_id"].(string)

    client := circular.NewClient(config.APIURL)
    tx, err := client.GetTransaction(txID)
    if err != nil {
        return errorResult("fetch_failed", err.Error())
    }

    if tx.Status != "Executed" {
        return errorResult("not_executed", "Transaction not yet confirmed")
    }

    // Parse payload to extract data hash
    var payload CertificatePayload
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

**Tests:**
- Test proof for executed transaction
- Test error for pending transaction
- Test transaction not found

---

### TASK-017: Integration Testing (Week 3, Day 4)

**Test Scenarios:**
1. Get wallet nonce
2. Certify test data hash
3. Poll status until "Executed"
4. Get certification proof
5. Verify on block explorer

**Test Data:**
```go
testDataHash := "0x" + hex.EncodeToString(sha256.Sum256([]byte("test data"))[:])
```

---

## Milestone Checklist

- [ ] All 4 tools implemented
- [ ] Unit test coverage > 90%
- [ ] Integration tests pass on testnet
- [ ] Secp256k1 signing works correctly
- [ ] Transaction ID calculation matches spec
- [ ] Error handling comprehensive
- [ ] Configuration loads from YAML
- [ ] Logging with Zap

---

## Testing Commands

```bash
# Unit tests
go test ./tools/... -v

# Integration tests (testnet)
E2E_TEST_ENABLED=true go test ./tests/... -v

# Coverage
go test ./... -cover
```

---

## References

- Requirements: `#[[file:requirements.md]]`
- Design: `#[[file:design.md]]`
- Steering: `#[[file:../../steering/circular-protocol-integration.md]]`
