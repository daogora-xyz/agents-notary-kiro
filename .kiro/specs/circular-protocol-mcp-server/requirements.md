# circular-protocol-mcp-server Requirements

**Component:** circular-protocol-mcp-server
**Purpose:** Blockchain certification operations on Circular Protocol
**Version:** 1.0.0

---

## Overview

The circular-protocol-mcp-server is an MCP server that provides 4 tools for interacting with the Circular Protocol blockchain. It handles wallet nonce fetching, data certification submission, transaction status polling, and certification proof retrieval.

**Key Responsibilities:**
- Fetch wallet nonce from Circular Protocol API
- Submit certification transactions
- Poll transaction status until confirmed
- Retrieve certification proofs

---

## User Stories

### US-C001: Get Wallet Nonce

**As a** proxy service
**I want to** fetch the current nonce for the service wallet
**So that** I can submit transactions with the correct nonce

**Acceptance Criteria:**
- [ ] Tool accepts wallet address
- [ ] Calls `Circular_GetWalletNonce_` API endpoint
- [ ] Returns current nonce value
- [ ] Returns error if API call fails
- [ ] Response includes timestamp

---

### US-C002: Certify Data on Blockchain

**As a** proxy service
**I want to** submit certification transactions to Circular Protocol
**So that** data hashes are immutably recorded on-chain

**Acceptance Criteria:**
- [ ] Tool accepts data hash, wallet address, nonce, signature, public key
- [ ] Constructs transaction with Type="C_TYPE_CERTIFICATE"
- [ ] Builds payload: `{"Action":"CP_CERTIFICATE","Data":"0xhash..."}`
- [ ] Calculates transaction ID: SHA256(From + To + Payload + Timestamp)
- [ ] Signs transaction ID with Secp256k1
- [ ] POSTs to `Circular_AddTransaction_`
- [ ] Returns transaction ID on success
- [ ] Returns descriptive errors on failure

---

### US-C003: Poll Transaction Status

**As a** proxy service
**I want to** check certification transaction status
**So that** I know when certifications are confirmed

**Acceptance Criteria:**
- [ ] Tool accepts transaction ID
- [ ] GETs transaction status from API
- [ ] Returns status: "Pending", "Executed", or "Failed"
- [ ] Returns block ID and timestamp if executed
- [ ] Returns error if transaction not found

---

### US-C004: Get Certification Proof

**As a** proxy service
**I want to** retrieve full certification proof
**So that** users can verify their certifications

**Acceptance Criteria:**
- [ ] Tool accepts transaction ID
- [ ] Fetches complete transaction details
- [ ] Parses payload to extract data hash
- [ ] Returns tx_id, block_id, timestamp, data_hash
- [ ] Generates verification URL for block explorer
- [ ] Returns error if transaction not executed

---

## Functional Requirements

### FR-C001: Circular Protocol API Integration
- HTTP REST client for Circular Protocol API
- Support GET and POST methods
- Handle API errors gracefully
- Timeout: 10 seconds per request

### FR-C002: Transaction Construction
- Build Type="C_TYPE_CERTIFICATE" transactions
- JSON payload format
- Calculate transaction ID via SHA-256
- Sign with Secp256k1 private key

### FR-C003: Cryptography
- Secp256k1 signature generation
- SHA-256 hashing for transaction IDs
- Public key derivation from private key

### FR-C004: Error Handling
- `insufficient_balance`: Wallet out of CIRX
- `invalid_nonce`: Nonce desync
- `invalid_signature`: Signature verification failed
- `transaction_not_found`: TX ID doesn't exist
- `api_timeout`: API request timed out

---

## Non-Functional Requirements

### NFR-C001: Performance
- Nonce fetch: < 1 second
- Transaction submission: < 2 seconds
- Status check: < 1 second
- Proof retrieval: < 2 seconds

### NFR-C002: Security
- Never log private keys
- Store wallet private key encrypted
- Validate all inputs before API calls
- Use battle-tested crypto libraries (go-ethereum)

### NFR-C003: Reliability
- Retry on transient API failures
- Handle network timeouts gracefully
- Log all API interactions
- Return retryable flag for transient errors

---

## Configuration

```yaml
server:
  name: "circular-protocol-mcp-server"
  version: "1.0.0"

circular_protocol:
  api_url: "https://api.circular-protocol.org"
  testnet_api_url: "https://testnet-api.circular-protocol.org"
  api_timeout: "10s"

  service_wallet:
    address: "abc123def456..."
    private_key_env: "CIRCULAR_PRIVATE_KEY"

  transaction:
    default_timeout_seconds: 30
    fee_cirx: 4.0
```

---

## Success Metrics

- [ ] All 4 tools implemented
- [ ] 90%+ code coverage
- [ ] Integration tests pass on testnet
- [ ] Certification latency < 5 seconds (P95)
- [ ] Zero nonce desyncs in production

---

## References

- Circular Protocol API: https://circular-protocol.gitbook.io/standard-apis
- Steering: `#[[file:../../steering/circular-protocol-integration.md]]`
- MCP Patterns: `#[[file:../../steering/mcp-server-patterns.md]]`
