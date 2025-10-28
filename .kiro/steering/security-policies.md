---
inclusion: always
---

# Security Policies

This document defines security policies, best practices, and critical validation procedures for the certify.ar4s.com platform.

## Threat Model

### Assets to Protect
1. **Service Wallet Private Key**: Controls CIRX funds for certifications
2. **User Payment Data**: EIP-3009 authorizations contain sensitive financial info
3. **API Keys**: Control access to paid service
4. **Certification Data**: User data submitted for blockchain certification
5. **Database**: Contains payment records, user data, API keys

### Threat Actors
1. **Malicious Users**: Attempt to bypass payment, replay transactions, spam service
2. **External Attackers**: Attempt to steal wallet keys, API keys, or user data
3. **Compromised Dependencies**: Vulnerable libraries or supply chain attacks
4. **Insider Threats**: Unauthorized access to production systems

---

## Wallet Security

### Private Key Management

**Storage:**
- Private keys MUST be encrypted at rest using AES-256
- Encryption key stored separately (environment variable or Vault)
- Never commit keys to version control
- Separate keys for testnet and mainnet environments

**Access Control:**
- Keys accessible only to proxy service
- No direct SSH access to key files
- Use Kubernetes Secrets or HashiCorp Vault in production
- Implement key rotation process (every 90 days recommended)

**Example Configuration (YAML):**
```yaml
circular:
  service_wallet:
    address_env: CIRX_WALLET_ADDRESS           # Public address (safe to log)
    encrypted_key_path: /secrets/cirx_key.enc  # AES-256 encrypted key file
    encryption_passphrase_env: CIRX_KEY_PASSPHRASE  # Passphrase from env
```

**Encryption Implementation:**
```go
// Encrypt private key (one-time setup)
func encryptPrivateKey(privKeyHex, passphrase string) ([]byte, error) {
    block, err := aes.NewCipher([]byte(passphrase))
    if err != nil {
        return nil, err
    }
    gcm, err := cipher.NewGCM(block)
    if err != nil {
        return nil, err
    }
    nonce := make([]byte, gcm.NonceSize())
    rand.Read(nonce)
    ciphertext := gcm.Seal(nonce, nonce, []byte(privKeyHex), nil)
    return ciphertext, nil
}

// Decrypt at runtime
func decryptPrivateKey(ciphertext []byte, passphrase string) (string, error) {
    block, err := aes.NewCipher([]byte(passphrase))
    gcm, _ := cipher.NewGCM(block)
    nonceSize := gcm.NonceSize()
    nonce, ciphertext := ciphertext[:nonceSize], ciphertext[nonceSize:]
    plaintext, err := gcm.Open(nil, nonce, ciphertext, nil)
    return string(plaintext), err
}
```

**Logging Restrictions:**
- NEVER log private keys
- NEVER log encryption passphrases
- Only log wallet address (public info)

**Key Rotation Process:**
1. Generate new wallet address and private key
2. Transfer CIRX balance from old wallet to new wallet
3. Update encrypted key file with new key
4. Update `CIRX_WALLET_ADDRESS` environment variable
5. Deploy updated configuration
6. Verify new wallet is operational
7. Archive old wallet key (encrypted, cold storage)

---

## Payment Security

### EIP-3009 Signature Verification

**Critical Validation Steps (ALL must pass):**

```go
func verifyPayment(payment PaymentHeader, requirements PaymentRequirements) error {
    // 1. Decode base64 payment header
    decoded, err := base64.StdEncoding.DecodeString(payment.Header)
    if err != nil {
        return errors.New("invalid_base64")
    }

    // 2. Parse authorization data
    auth := parseEIP3009Authorization(decoded)

    // 3. Validate amounts match EXACTLY
    if auth.Value != requirements.MaxAmountRequired {
        return fmt.Errorf("amount_mismatch: got %d, expected %d",
            auth.Value, requirements.MaxAmountRequired)
    }

    // 4. Validate recipient address matches service wallet
    if strings.ToLower(auth.To) != strings.ToLower(requirements.PayTo) {
        return errors.New("recipient_mismatch")
    }

    // 5. Validate token contract address (USDC)
    if strings.ToLower(auth.Token) != strings.ToLower(requirements.Asset) {
        return errors.New("token_mismatch")
    }

    // 6. Validate time window
    now := time.Now().Unix()
    if now < auth.ValidAfter {
        return errors.New("authorization_not_yet_valid")
    }
    if now >= auth.ValidBefore {
        return errors.New("authorization_expired")
    }

    // 7. Check nonce uniqueness (prevent replay attacks)
    exists, _ := db.NonceExists(auth.Nonce)
    if exists {
        return errors.New("duplicate_nonce")
    }

    // 8. Recover signer from signature
    signer, err := recoverEIP3009Signer(auth, payment.Signature)
    if err != nil {
        return fmt.Errorf("signature_recovery_failed: %w", err)
    }

    // 9. Verify signer matches "from" address
    if strings.ToLower(signer) != strings.ToLower(auth.From) {
        return errors.New("signer_mismatch")
    }

    // 10. Store nonce to prevent reuse
    err = db.StoreNonce(auth.Nonce, auth.ValidBefore)
    if err != nil {
        return fmt.Errorf("nonce_storage_failed: %w", err)
    }

    return nil
}
```

**Nonce Management:**
- Store used nonces in database or Redis
- Index nonces for fast lookup
- Set expiration based on `validBefore` timestamp (auto-cleanup)
- Prevent race conditions with database transactions

**Schema:**
```sql
CREATE TABLE payment_nonces (
    nonce VARCHAR(66) PRIMARY KEY,
    used_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    expires_at TIMESTAMP NOT NULL,
    INDEX idx_expires (expires_at)
);
```

**Signature Recovery:**
Use go-ethereum's `crypto.SigToPub()`:
```go
func recoverEIP3009Signer(auth Authorization, sig []byte) (string, error) {
    // Hash authorization per EIP-712
    hash := hashEIP3009Authorization(auth)

    // Recover public key
    pubKey, err := crypto.SigToPub(hash, sig)
    if err != nil {
        return "", err
    }

    // Convert to address
    address := crypto.PubkeyToAddress(*pubKey)
    return address.Hex(), nil
}
```

---

## API Security

### Authentication

**API Key Format:**
- Generate: 32-byte random string, base64-encoded
- Example: `ak_live_abc123def456...` (prefix indicates environment)
- Store: bcrypt hash in database (cost factor 12)

**Generation:**
```go
func generateAPIKey() (string, error) {
    bytes := make([]byte, 32)
    _, err := rand.Read(bytes)
    if err != nil {
        return "", err
    }
    key := "ak_live_" + base64.URLEncoding.EncodeToString(bytes)
    return key, nil
}

func hashAPIKey(key string) (string, error) {
    hash, err := bcrypt.GenerateFromPassword([]byte(key), 12)
    return string(hash), err
}
```

**Validation:**
```go
func validateAPIKey(providedKey string) (clientID string, valid bool) {
    // Lookup hashed key in database
    record, err := db.GetAPIKey(providedKey[:20]) // Use prefix for lookup
    if err != nil {
        return "", false
    }

    // Compare bcrypt hash
    err = bcrypt.CompareHashAndPassword([]byte(record.Hash), []byte(providedKey))
    if err != nil {
        return "", false
    }

    return record.ClientID, true
}
```

**Middleware:**
```go
func authMiddleware(next http.Handler) http.Handler {
    return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
        apiKey := r.Header.Get("X-API-Key")
        if apiKey == "" {
            respondError(w, 401, "MISSING_API_KEY", "X-API-Key header required")
            return
        }

        clientID, valid := validateAPIKey(apiKey)
        if !valid {
            respondError(w, 401, "INVALID_API_KEY", "API key is invalid or revoked")
            return
        }

        // Store client ID in context for downstream handlers
        ctx := context.WithValue(r.Context(), "client_id", clientID)
        next.ServeHTTP(w, r.WithContext(ctx))
    })
}
```

### Rate Limiting

**Implementation (Redis-based sliding window):**
```go
func rateLimiter(clientID string, limit int, window time.Duration) (bool, error) {
    key := fmt.Sprintf("ratelimit:%s:%d", clientID, time.Now().Unix()/int64(window.Seconds()))

    // Increment counter
    count, err := redisClient.Incr(ctx, key).Result()
    if err != nil {
        return false, err
    }

    // Set expiration on first request
    if count == 1 {
        redisClient.Expire(ctx, key, window)
    }

    return count <= int64(limit), nil
}
```

**Limits:**
- Free tier: 10 requests/minute
- Paid tier: 100 requests/minute
- Burst allowance: 2x for 10 seconds, then strict enforcement

**Response Headers:**
```http
X-RateLimit-Limit: 100
X-RateLimit-Remaining: 95
X-RateLimit-Reset: 1698504000
```

---

## Input Validation

### Data Size Limits
- **Maximum data size:** 10MB per certification request
- **Reason:** Prevent DoS, control blockchain costs

**Validation:**
```go
const (
    MaxDataSizeMB    = 10
    MaxDataSizeBytes = MaxDataSizeMB * 1024 * 1024
)

func validateDataSize(base64Data string) error {
    decodedSize := (len(base64Data) * 3) / 4
    if decodedSize > MaxDataSizeBytes {
        return fmt.Errorf("data_too_large: %d bytes exceeds max %d bytes",
            decodedSize, MaxDataSizeBytes)
    }
    return nil
}
```

### Request ID Format
- **Format:** `req_[a-zA-Z0-9_-]{10,50}`
- **Purpose:** Idempotency key, must be unique per request
- **Validation:**
```go
var requestIDRegex = regexp.MustCompile(`^req_[a-zA-Z0-9_-]{10,50}$`)

func validateRequestID(requestID string) error {
    if !requestIDRegex.MatchString(requestID) {
        return errors.New("invalid_request_id_format")
    }
    return nil
}
```

### Network Validation
```go
var validNetworks = map[string]bool{
    "base":         true,
    "base-sepolia": true,
    "arbitrum":     true,
}

func validateNetwork(network string) error {
    if !validNetworks[network] {
        return errors.New("invalid_network")
    }
    return nil
}
```

### Callback URL Validation
```go
func validateCallbackURL(callbackURL string) error {
    if callbackURL == "" {
        return nil // Optional field
    }

    u, err := url.Parse(callbackURL)
    if err != nil {
        return errors.New("invalid_callback_url_format")
    }

    // HTTPS required in production
    if os.Getenv("ENV") == "production" && u.Scheme != "https" {
        return errors.New("callback_url_must_be_https")
    }

    return nil
}
```

---

## CORS Policy

**Configuration:**
```go
corsConfig := cors.Config{
    AllowOrigins:     loadAllowedOrigins(), // Whitelist from config
    AllowMethods:     []string{"GET", "POST", "OPTIONS"},
    AllowHeaders:     []string{"Content-Type", "X-API-Key", "X-PAYMENT", "X-Request-ID"},
    ExposeHeaders:    []string{"X-RateLimit-Limit", "X-RateLimit-Remaining"},
    AllowCredentials: false,
    MaxAge:           3600, // 1 hour
}
```

**Allowed Origins (Production):**
- Only whitelisted domains (configured per client)
- NO wildcard `*` in production
- Development: Allow `http://localhost:*`

---

## Logging and Monitoring

### Sensitive Data Exclusions

**NEVER log:**
- Private keys
- API keys (log first 8 chars only: `ak_live_abc12...`)
- EIP-3009 signatures (log hash of signature only)
- Full payment payloads (log hash only)

**Safe to log:**
- Wallet addresses (public info)
- Transaction hashes (public on blockchain)
- Request IDs
- Data hashes (not data itself)
- Amounts and networks

**Example:**
```go
logger.Info("payment verified",
    zap.String("request_id", reqID),
    zap.String("api_key_prefix", apiKey[:12]+"..."),
    zap.String("payer_address", payerAddr),
    zap.Float64("amount_usdc", amount),
    zap.String("network", network),
    zap.String("signature_hash", hashSignature(sig)),
)
```

### Security Alerts

**Trigger alerts for:**
- Failed authentication attempts (>5 in 1 minute from same IP)
- Rate limit violations (>100 in 1 minute from same client)
- Payment verification failures (>10 in 5 minutes)
- CIRX wallet balance < 100 CIRX
- Unusual spending patterns (>1000 CIRX per hour)
- Failed certification after payment (critical!)

**Implementation (Prometheus Alerting):**
```yaml
groups:
  - name: security_alerts
    rules:
      - alert: HighAuthFailureRate
        expr: rate(auth_failures_total[1m]) > 5
        for: 1m
        annotations:
          summary: "High authentication failure rate detected"

      - alert: PaidNotCertified
        expr: certifications_failed{paid="true"} > 0
        for: 0s
        annotations:
          summary: "CRITICAL: Certification failed after payment"
```

---

## Dependency Security

### Go Module Integrity
- Use `go.sum` for checksum verification
- Run `go mod verify` in CI pipeline
- Use Dependabot for automated dependency updates

### Vulnerability Scanning
- Run `govulncheck` in CI pipeline
- Scan Docker images with Trivy
- Fail builds on HIGH or CRITICAL vulnerabilities

**CI Pipeline:**
```yaml
- name: Vulnerability Scan
  run: |
    go install golang.org/x/vuln/cmd/govulncheck@latest
    govulncheck ./...
```

### Pinned Dependencies
- Pin exact versions in `go.mod` (not `latest`)
- Review updates before merging
- Test thoroughly after dependency updates

---

## Incident Response

### Security Incident Checklist

**If private key compromised:**
1. Immediately revoke compromised key
2. Generate new wallet and transfer remaining funds
3. Deploy updated configuration
4. Audit recent transactions for unauthorized activity
5. Notify affected users if applicable

**If payment fraud detected:**
1. Block fraudulent API key
2. Analyze attack pattern
3. Add additional validation if needed
4. Report to authorities if significant financial loss

**If DoS attack:**
1. Enable stricter rate limiting
2. Block attacking IPs at load balancer
3. Scale up infrastructure if needed
4. Analyze attack vectors and patch

### Contact Information
- Security email: security@ar4s.com
- On-call rotation: PagerDuty integration
- Bug bounty program: (To be established)

---

## Compliance

### Data Retention
- Payment records: 7 years (financial compliance)
- Certification records: Indefinite (blockchain immutability)
- Logs: 90 days
- Failed requests: 30 days

### Data Privacy
- No PII collected (wallet addresses are pseudonymous)
- Data submitted for certification is user-controlled
- GDPR: Right to erasure applies to off-chain data only

### Audit Trail
- All state transitions logged
- Immutable append-only log for payment/certification events
- Operator actions logged with user ID and timestamp

---

## Security Review Checklist

Before deploying to production:

- [ ] Private keys encrypted at rest
- [ ] API keys hashed with bcrypt
- [ ] EIP-3009 signature verification implemented correctly
- [ ] Nonce replay protection active
- [ ] Rate limiting configured
- [ ] CORS whitelist configured (no wildcard)
- [ ] Input validation on all endpoints
- [ ] Sensitive data excluded from logs
- [ ] Security alerts configured in monitoring
- [ ] Vulnerability scanning in CI pipeline
- [ ] Incident response plan documented
- [ ] Key rotation process tested

---

## References

- EIP-3009: https://eips.ethereum.org/EIPS/eip-3009
- OWASP API Security: https://owasp.org/www-project-api-security/
- Go Cryptography: https://pkg.go.dev/crypto
- Secure Coding Guidelines: https://go.dev/doc/security/
