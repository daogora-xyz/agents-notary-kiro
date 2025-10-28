# circular-protocol-mcp-server Design

**Component:** circular-protocol-mcp-server
**Version:** 1.0.0

---

## Architecture

```
┌─────────────────────────────────────────────────┐
│     circular-protocol-mcp-server               │
│                                                 │
│  ┌──────────────────────────────────────────┐ │
│  │          Tool Handlers                   │ │
│  │  • get_wallet_nonce                      │ │
│  │  • certify_data                          │ │
│  │  • get_transaction_status                │ │
│  │  • get_certification_proof               │ │
│  └────────┬──────────────┬──────────────────┘ │
│           │              │                     │
│  ┌────────▼──────┐  ┌───▼──────────┐         │
│  │ Circular API  │  │ Crypto       │         │
│  │ Client        │  │ (Secp256k1)  │         │
│  └───────────────┘  └──────────────┘         │
└─────────────────────────────────────────────────┘
           │                  │
           ▼                  ▼
    ┌──────────────┐   ┌─────────────┐
    │ Circular     │   │ go-ethereum │
    │ Protocol API │   │ crypto      │
    └──────────────┘   └─────────────┘
```

---

## Data Models

### Circular Transaction

```go
type CircularTransaction struct {
    Type          string `json:"Type"`           // "C_TYPE_CERTIFICATE"
    From          string `json:"From"`           // Service wallet address
    To            string `json:"To"`             // Same as From
    Payload       string `json:"Payload"`        // JSON payload
    Timestamp     int64  `json:"Timestamp"`      // Unix timestamp
    Nonce         int    `json:"Nonce"`          // Wallet nonce
    PublicKey     string `json:"PublicKey"`      // Hex public key
    Signature     string `json:"Signature"`      // Transaction signature
    TransactionID string `json:"TransactionID"`  // SHA-256 hash
}
```

### Certificate Payload

```go
type CertificatePayload struct {
    Action string `json:"Action"` // "CP_CERTIFICATE"
    Data   string `json:"Data"`   // Data hash (0x...)
}
```

---

## Tool Designs

### 1. get_wallet_nonce

**Flow:**
1. GET `{API_URL}/Circular_GetWalletNonce_?wallet={address}`
2. Parse JSON response
3. Extract nonce value
4. Return nonce with timestamp

### 2. certify_data

**Flow:**
1. Build certificate payload
2. Calculate transaction ID
3. Sign transaction ID with Secp256k1
4. Build CircularTransaction
5. POST to `{API_URL}/Circular_AddTransaction_`
6. Return transaction ID

**Transaction ID Calculation:**
```
txID = SHA256(From + To + Payload + Timestamp)
```

**Signature:**
```go
// Hash transaction ID
hash := crypto.Keccak256Hash([]byte(txID))

// Sign with private key
signature, err := crypto.Sign(hash.Bytes(), privateKey)

// Encode signature (DER format if required)
```

### 3. get_transaction_status

**Flow:**
1. GET `{API_URL}/transaction/{tx_id}`
2. Parse response
3. Extract status, block_id, timestamp
4. Return structured result

### 4. get_certification_proof

**Flow:**
1. Fetch transaction details
2. Parse payload JSON
3. Extract data hash
4. Build verification URL
5. Return complete proof

---

## Error Handling

| Error | Cause | Retryable |
|-------|-------|-----------|
| `api_timeout` | API slow/down | Yes |
| `insufficient_balance` | Wallet CIRX < 4 | No |
| `invalid_nonce` | Nonce desync | Yes (fetch fresh) |
| `invalid_signature` | Wrong private key | No |
| `transaction_not_found` | TX ID doesn't exist | No |

---

## Configuration

```yaml
circular_protocol:
  api_url: "https://api.circular-protocol.org"
  service_wallet:
    address: "abc123..."
    private_key_env: "CIRCULAR_PRIVATE_KEY"
  transaction:
    fee_cirx: 4.0
```

---

## References

- Requirements: `#[[file:requirements.md]]`
- Steering: `#[[file:../../steering/circular-protocol-integration.md]]`
