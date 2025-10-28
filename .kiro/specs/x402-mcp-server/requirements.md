# x402-mcp-server Requirements

**Component:** x402-mcp-server
**Purpose:** Payment operations MCP server implementing x402 protocol and EIP-3009
**Version:** 1.0.0

---

## Overview

The x402-mcp-server is an MCP server that provides 5 tools for handling cryptocurrency payments via the x402 protocol. It implements EIP-3009 gasless USDC transfers and supports three user workflows: AI agents (programmatic), browser users (wallet extensions), and mobile users (QR codes).

**Key Responsibilities:**
- Generate x402 payment requirements
- Verify EIP-3009 payment authorizations
- Settle payments via facilitator
- Generate browser wallet deep links
- Encode payment data for QR codes

---

## User Stories

### US-P001: Generate Payment Requirements

**As a** proxy service
**I want to** generate x402-compliant payment requirements
**So that** clients can initiate payments for certification services

**Acceptance Criteria:**
- [ ] Tool accepts amount (USDC), network, recipient address, resource URL
- [ ] Returns x402 v1 payment requirements JSON
- [ ] Converts USDC decimal to atomic units (6 decimals)
- [ ] Looks up USDC contract address for specified network
- [ ] Supports Base, Base Sepolia, Arbitrum networks
- [ ] Includes maxTimeoutSeconds (default 300)
- [ ] Returns error for unsupported networks

**Example Input:**
```json
{
  "amount_usdc": "0.050000",
  "network": "base",
  "pay_to": "0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb",
  "resource": "https://certify.ar4s.com/v1/certify"
}
```

**Example Output:**
```json
{
  "x402_version": 1,
  "scheme": "exact",
  "network": "base",
  "maxAmountRequired": "50000",
  "asset": "0x036CbD53842c5426634e7929541eC2318f3dCF7e",
  "payTo": "0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb",
  "maxTimeoutSeconds": 300,
  "resource": "https://certify.ar4s.com/v1/certify"
}
```

---

### US-P002: Verify Payment Authorization

**As a** proxy service
**I want to** verify EIP-3009 payment authorization signatures
**So that** I can ensure payments are valid before settlement

**Acceptance Criteria:**
- [ ] Tool accepts base64-encoded X-PAYMENT header
- [ ] Decodes and parses EIP-3009 authorization
- [ ] Validates amount matches payment requirements
- [ ] Validates recipient address matches
- [ ] Validates token contract matches (USDC)
- [ ] Validates time window (validAfter/validBefore)
- [ ] Checks nonce uniqueness (no replays)
- [ ] Recovers signer from EIP-712 signature
- [ ] Verifies signer matches 'from' address
- [ ] Returns is_valid: true/false with details
- [ ] Returns clear error codes for failures

**Validation Steps:**
1. Decode base64 payment header
2. Parse authorization JSON
3. Validate amounts match
4. Validate addresses match
5. Validate time window
6. Check nonce uniqueness
7. Recover signer via EIP-712
8. Verify signer matches from address

**Error Codes:**
- `invalid_base64`: Cannot decode header
- `amount_mismatch`: Payment amount incorrect
- `recipient_mismatch`: Wrong recipient
- `token_mismatch`: Wrong USDC contract
- `expired`: Authorization expired
- `not_yet_valid`: Authorization not active yet
- `duplicate_nonce`: Nonce already used
- `invalid_signature`: Signature verification failed
- `signer_mismatch`: Recovered signer doesn't match from

---

### US-P003: Settle Payment On-Chain

**As a** proxy service
**I want to** settle verified payments on-chain via facilitator
**So that** USDC is transferred from payer to service wallet

**Acceptance Criteria:**
- [ ] Tool accepts payment header and requirements
- [ ] POSTs payment to x402 facilitator
- [ ] Timeout: 5 seconds
- [ ] Returns tx_hash on success
- [ ] Returns error with retryable flag on failure
- [ ] Handles facilitator timeouts gracefully
- [ ] Handles network errors gracefully

**Example Input:**
```json
{
  "payment_header": "base64_encoded_payment",
  "payment_requirements": { /* ... */ },
  "network": "base"
}
```

**Example Output (Success):**
```json
{
  "settled": true,
  "tx_hash": "0xabc123...",
  "block_number": 12345678,
  "settled_at": "2025-10-28T12:35:54Z"
}
```

**Example Output (Failure):**
```json
{
  "settled": false,
  "error": "facilitator_timeout",
  "retryable": true
}
```

---

### US-P004: Generate Browser Wallet Link

**As a** proxy service
**I want to** generate deep links for browser wallet extensions
**So that** browser users can pay with one click

**Acceptance Criteria:**
- [ ] Tool accepts payment requirements
- [ ] Supports MetaMask, Coinbase Wallet, Rainbow
- [ ] Generates wallet-specific deep link format
- [ ] URL-encodes all parameters
- [ ] Returns deep link URL

**Wallet Formats:**
- **MetaMask:** `https://metamask.app.link/send?token={USDC}&to={PAY_TO}&value={AMOUNT}`
- **Coinbase Wallet:** `https://go.cb-w.com/dapp?url={RESOURCE}`
- **Rainbow:** `https://rnbwapp.com/wc?token={USDC}&recipient={PAY_TO}&amount={AMOUNT}`

---

### US-P005: Encode Payment for QR Code

**As a** proxy service
**I want to** encode payment data in EIP-681 format
**So that** mobile wallets can scan QR codes and initiate payments

**Acceptance Criteria:**
- [ ] Tool accepts payment requirements and callback URL
- [ ] Generates EIP-681 URI
- [ ] Format: `ethereum:{token}@{chain_id}/transfer?address={recipient}&uint256={amount}`
- [ ] Returns URI string for QR encoding

**Example Output:**
```
ethereum:0x036CbD53842c5426634e7929541eC2318f3dCF7e@8453/transfer?address=0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb&uint256=50000
```

---

## Functional Requirements

### FR-P001: x402 Protocol Compliance
- Implement x402 v1 specification
- Generate payment requirements per spec
- Support "exact" payment scheme
- Include all required fields

### FR-P002: EIP-3009 Implementation
- Implement EIP-3009 receiveWithAuthorization
- Support EIP-712 typed data hashing
- Recover signer from signature
- Validate all authorization fields

### FR-P003: Multi-Network Support
- Support Base Mainnet (Chain ID: 8453)
- Support Base Sepolia testnet (Chain ID: 84532)
- Support Arbitrum (Chain ID: 42161)
- Lookup network-specific USDC contracts

### FR-P004: Nonce Management
- Check nonce uniqueness before verification
- Store used nonces to prevent replay attacks
- Set nonce expiration based on validBefore
- Use Redis or shared database for nonce storage

### FR-P005: Facilitator Integration
- HTTP client for facilitator API
- POST /settle endpoint
- 5-second timeout
- Parse settlement response
- Handle errors with retry flag

### FR-P006: Error Handling
- Return structured error responses
- Use consistent error codes
- Include retryable flag for transient errors
- Log all errors with context

---

## Non-Functional Requirements

### NFR-P001: Performance
- Payment requirement generation: < 100ms
- Payment verification: < 500ms
- Payment settlement: < 2 seconds (P95)
- Tool call overhead: < 10ms

### NFR-P002: Security
- Never log private keys or signatures
- Validate all inputs before processing
- Use cryptographically secure random for test data
- Prevent nonce replay attacks
- Use go-ethereum crypto library (battle-tested)

### NFR-P003: Reliability
- Handle network errors gracefully
- Retry facilitator requests on timeout
- Validate signature recovery
- Log all validation failures

### NFR-P004: Maintainability
- Clear separation of concerns (tools/, internal/)
- Well-documented functions
- Comprehensive unit tests (90%+ coverage)
- Integration tests with mock facilitator

### NFR-P005: Observability
- Log all tool invocations
- Log verification results (success/failure)
- Log settlement attempts
- Structured logging with Zap

---

## Dependencies

### External Services
- **x402 Facilitator:** `https://x402.org/facilitator`
- **USDC Contracts:** Base, Base Sepolia, Arbitrum
- **Nonce Storage:** Redis or PostgreSQL (via proxy)

### Go Libraries
- `github.com/mark3labs/mcp-go`: MCP server framework
- `github.com/ethereum/go-ethereum/crypto`: EIP-712, signature recovery
- `github.com/ethereum/go-ethereum/common`: Address handling
- Standard library: net/http, encoding/json, encoding/base64

---

## Configuration

### config.yaml Structure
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
  verify_payment:
    check_nonce_via: "redis"  # or "proxy_tool"
  settle_payment:
    timeout_seconds: 5
    max_retries: 3
```

---

## Constraints and Assumptions

### Constraints
- Must use stdio transport for MCP (no HTTP/SSE)
- Must work with mcp-go v1.x
- Must support EIP-3009 (not other payment methods)
- USDC only (not other ERC-20 tokens)

### Assumptions
- x402 facilitator is available and operational
- USDC contracts are deployed on supported networks
- Nonce storage is accessible (Redis or proxy database)
- Private keys are managed by calling service (proxy), not this MCP server

---

## Success Metrics

- [ ] All 5 tools implemented and registered
- [ ] 90%+ code coverage
- [ ] Payment verification latency < 500ms
- [ ] Settlement success rate > 95% (excluding invalid payments)
- [ ] Zero nonce replay attacks in production
- [ ] Integration tests pass with mock facilitator

---

## References

- x402 Specification: https://github.com/coinbase/x402
- EIP-3009: https://eips.ethereum.org/EIPS/eip-3009
- EIP-712: https://eips.ethereum.org/EIPS/eip-712
- EIP-681: https://eips.ethereum.org/EIPS/eip-681
- mcp-go Documentation: https://pkg.go.dev/github.com/mark3labs/mcp-go
- Steering: `#[[file:../../steering/x402-integration.md]]`
