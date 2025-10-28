---
inclusion: manual
---

# Testing Patterns

This steering file defines comprehensive testing strategies, patterns, and conventions for the certify.ar4s.com platform.

## Testing Philosophy

**Test Pyramid:**
```
        /\
       /  \        E2E Tests (10%)
      /____\       - Full flow on testnets
     /      \      - Real blockchain interactions
    /________\     Integration Tests (30%)
   /          \    - Component interactions
  /____________\   - Database, Redis, MCP servers
 /              \  Unit Tests (60%)
/__________________\ - Individual functions
                     - Mocked dependencies
```

**Principles:**
1. **Fast Feedback:** Unit tests run in <5 seconds total
2. **Isolation:** Tests don't depend on each other
3. **Deterministic:** Same input always produces same output
4. **Readable:** Test names clearly describe what's being tested
5. **Coverage Target:** 80%+ code coverage

---

## Test Organization

### Directory Structure

```
<component>/
├── tools/
│   ├── tool1.go
│   └── tool1_test.go        # Unit tests co-located with code
├── internal/
│   ├── logic/
│   │   ├── handler.go
│   │   └── handler_test.go
│   └── client/
│       ├── api.go
│       └── api_test.go
└── tests/
    ├── integration_test.go  # Integration tests
    └── e2e_test.go          # End-to-end tests
```

### Test File Naming

- Unit tests: `<filename>_test.go` (co-located with source)
- Integration tests: `integration_test.go` or `<feature>_integration_test.go`
- E2E tests: `e2e_test.go` or `<workflow>_e2e_test.go`

---

## Unit Testing

### Test Function Naming

**Pattern:** `Test<FunctionName>_<Scenario>`

**Examples:**
- `TestHandleCreatePayment_Success`
- `TestHandleCreatePayment_InvalidAmount`
- `TestHandleCreatePayment_UnsupportedNetwork`
- `TestVerifyPayment_ExpiredAuthorization`
- `TestCertifyData_InsufficientBalance`

### Test Structure (AAA Pattern)

**Arrange-Act-Assert:**

```go
func TestHandleCreatePayment_Success(t *testing.T) {
    // Arrange: Set up test data
    req := mcp.CallToolRequest{
        Params: map[string]interface{}{
            "amount_usdc": "0.050000",
            "network":     "base",
            "pay_to":      "0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb",
        },
    }

    // Act: Execute the function being tested
    result, err := handleCreatePayment(req)

    // Assert: Verify the outcome
    assert.NoError(t, err)
    assert.False(t, result.IsError)

    var output map[string]interface{}
    json.Unmarshal([]byte(result.Content[0].(map[string]interface{})["text"].(string)), &output)

    assert.Equal(t, "exact", output["scheme"])
    assert.Equal(t, "50000", output["maxAmountRequired"])
}
```

### Table-Driven Tests

For testing multiple scenarios:

```go
func TestValidateNetwork(t *testing.T) {
    tests := []struct {
        name    string
        network string
        wantErr bool
    }{
        {
            name:    "valid base network",
            network: "base",
            wantErr: false,
        },
        {
            name:    "valid base-sepolia network",
            network: "base-sepolia",
            wantErr: false,
        },
        {
            name:    "invalid network",
            network: "ethereum",
            wantErr: true,
        },
        {
            name:    "empty network",
            network: "",
            wantErr: true,
        },
    }

    for _, tt := range tests {
        t.Run(tt.name, func(t *testing.T) {
            err := validateNetwork(tt.network)
            if tt.wantErr {
                assert.Error(t, err)
            } else {
                assert.NoError(t, err)
            }
        })
    }
}
```

### Mocking External Dependencies

**Interface-Based Mocking:**

```go
// Define interface
type CircularClient interface {
    GetWalletNonce(address string) (int, error)
    SubmitTransaction(tx Transaction) (string, error)
}

// Real implementation
type HTTPCircularClient struct {
    baseURL string
}

func (c *HTTPCircularClient) GetWalletNonce(address string) (int, error) {
    // Real HTTP call
}

// Mock implementation for tests
type MockCircularClient struct {
    GetWalletNonceFunc    func(string) (int, error)
    SubmitTransactionFunc func(Transaction) (string, error)
}

func (m *MockCircularClient) GetWalletNonce(address string) (int, error) {
    return m.GetWalletNonceFunc(address)
}

func (m *MockCircularClient) SubmitTransaction(tx Transaction) (string, error) {
    return m.SubmitTransactionFunc(tx)
}

// Test using mock
func TestCertifyData_Success(t *testing.T) {
    mockClient := &MockCircularClient{
        GetWalletNonceFunc: func(address string) (int, error) {
            return 42, nil
        },
        SubmitTransactionFunc: func(tx Transaction) (string, error) {
            return "tx_abc123", nil
        },
    }

    // Use mockClient in test...
}
```

---

## Integration Testing

### Database Integration Tests

**Setup and Teardown:**

```go
func setupTestDB(t *testing.T) *sql.DB {
    db, err := sql.Open("postgres", "postgres://localhost/test_db")
    if err != nil {
        t.Fatal(err)
    }

    // Run migrations
    runMigrations(db)

    // Clean up after test
    t.Cleanup(func() {
        db.Exec("DROP SCHEMA public CASCADE; CREATE SCHEMA public;")
        db.Close()
    })

    return db
}

func TestStoreCertification_Integration(t *testing.T) {
    db := setupTestDB(t)

    // Test database operations
    cert := Certification{
        RequestID: "req_123",
        DataHash:  "0xabc...",
        TxID:      "tx_456",
    }

    err := storeCertification(db, cert)
    assert.NoError(t, err)

    // Verify stored
    retrieved, err := getCertification(db, "req_123")
    assert.NoError(t, err)
    assert.Equal(t, cert.DataHash, retrieved.DataHash)
}
```

### Redis Integration Tests

```go
func setupTestRedis(t *testing.T) *redis.Client {
    client := redis.NewClient(&redis.Options{
        Addr: "localhost:6379",
        DB:   15, // Use separate DB for tests
    })

    // Flush test DB after test
    t.Cleanup(func() {
        client.FlushDB(context.Background())
        client.Close()
    })

    return client
}

func TestCachePrice_Integration(t *testing.T) {
    client := setupTestRedis(t)

    // Test caching
    err := cachePrice(client, "cirx_usd", 0.0044, 5*time.Minute)
    assert.NoError(t, err)

    // Verify cached
    price, err := getCachedPrice(client, "cirx_usd")
    assert.NoError(t, err)
    assert.Equal(t, 0.0044, price)
}
```

### MCP Server Integration Tests

```go
func TestMCPServer_Integration(t *testing.T) {
    // Start MCP server as subprocess
    cmd := exec.Command("go", "run", "./mcp-servers/x402-mcp-server/main.go")
    stdin, _ := cmd.StdinPipe()
    stdout, _ := cmd.StdoutPipe()

    err := cmd.Start()
    assert.NoError(t, err)
    defer cmd.Process.Kill()

    // Send list tools request
    listToolsRequest := `{"jsonrpc":"2.0","method":"tools/list","id":1}` + "\n"
    stdin.Write([]byte(listToolsRequest))

    // Read response
    scanner := bufio.NewScanner(stdout)
    scanner.Scan()
    response := scanner.Text()

    // Verify tools are registered
    assert.Contains(t, response, "create_payment_requirement")
    assert.Contains(t, response, "verify_payment")
}
```

---

## End-to-End Testing

### E2E Test Setup

**Prerequisites:**
- Access to testnets (Base Sepolia, Circular Protocol testnet)
- Test wallet with USDC and CIRX
- Test API keys

**Environment:**
```bash
# .env.test
E2E_TEST_ENABLED=true
E2E_CIRX_WALLET_ADDRESS=abc123...
E2E_CIRX_PRIVATE_KEY=...
E2E_USDC_WALLET_ADDRESS=0x123...
E2E_USDC_PRIVATE_KEY=...
BASE_SEPOLIA_RPC=https://sepolia.base.org
CIRCULAR_TESTNET_API=https://testnet-api.circular-protocol.org
```

### Full Certification Flow E2E Test

```go
func TestFullCertificationFlow_E2E(t *testing.T) {
    if os.Getenv("E2E_TEST_ENABLED") != "true" {
        t.Skip("E2E tests disabled")
    }

    // 1. Request quote
    quoteResp, err := http.Post("http://localhost:8080/v1/quote",
        "application/json",
        strings.NewReader(`{"data":"dGVzdCBkYXRh"}`)) // "test data" in base64
    assert.NoError(t, err)
    assert.Equal(t, 200, quoteResp.StatusCode)

    var quote QuoteResponse
    json.NewDecoder(quoteResp.Body).Decode(&quote)
    assert.NotEmpty(t, quote.QuoteID)

    // 2. Initiate certification (no payment)
    certReq := CertifyRequest{
        RequestID: "req_e2e_test_" + randomString(10),
        Data:      "dGVzdCBkYXRh",
        Network:   "base-sepolia",
    }
    certResp, err := postJSON("http://localhost:8080/v1/certify", certReq)
    assert.NoError(t, err)
    assert.Equal(t, 402, certResp.StatusCode)

    var paymentRequired PaymentRequiredResponse
    json.NewDecoder(certResp.Body).Decode(&paymentRequired)

    // 3. Sign EIP-3009 authorization
    auth := signEIP3009Authorization(
        paymentRequired.Payment,
        loadTestPrivateKey(),
    )

    // 4. Retry with payment
    certReqWithPayment := certReq
    certReqWithPayment.XPayment = base64.StdEncoding.EncodeToString(auth)

    certResp2, err := postJSONWithHeaders("http://localhost:8080/v1/certify",
        certReqWithPayment,
        map[string]string{"X-PAYMENT": certReqWithPayment.XPayment})
    assert.NoError(t, err)

    // May be 200 (sync) or 202 (async)
    assert.True(t, certResp2.StatusCode == 200 || certResp2.StatusCode == 202)

    // 5. Poll status until completed
    requestID := certReq.RequestID
    var status StatusResponse

    for i := 0; i < 30; i++ {
        time.Sleep(2 * time.Second)

        statusResp, _ := http.Get(fmt.Sprintf("http://localhost:8080/v1/status/%s", requestID))
        json.NewDecoder(statusResp.Body).Decode(&status)

        if status.Status == "completed" {
            break
        }
        if status.Status == "failed" {
            t.Fatalf("Certification failed: %v", status.Error)
        }
    }

    // 6. Verify completion
    assert.Equal(t, "completed", status.Status)
    assert.NotEmpty(t, status.Certification.TxID)
    assert.NotEmpty(t, status.Certification.BlockID)

    // 7. Verify on block explorer (manual verification URL printed)
    t.Logf("Verification URL: %s", status.Certification.VerificationURL)
}
```

---

## Test Data Generators

### Generate Test Wallets

```go
func generateTestWallet() (address string, privateKey *ecdsa.PrivateKey) {
    privateKey, _ = crypto.GenerateKey()
    address = crypto.PubkeyToAddress(privateKey.PublicKey).Hex()
    return
}
```

### Generate Test EIP-3009 Authorization

```go
func generateTestEIP3009Auth() EIP3009Authorization {
    return EIP3009Authorization{
        From:        "0x" + randomHex(40),
        To:          "0x" + randomHex(40),
        Value:       "50000",
        ValidAfter:  time.Now().Unix() - 60,
        ValidBefore: time.Now().Unix() + 300,
        Nonce:       "0x" + randomHex(64),
    }
}

func randomHex(length int) string {
    bytes := make([]byte, length/2)
    rand.Read(bytes)
    return hex.EncodeToString(bytes)
}
```

### Generate Test Request IDs

```go
func generateTestRequestID() string {
    return "req_test_" + randomString(16)
}

func randomString(length int) string {
    const charset = "abcdefghijklmnopqrstuvwxyz0123456789"
    result := make([]byte, length)
    for i := range result {
        result[i] = charset[rand.Intn(len(charset))]
    }
    return string(result)
}
```

---

## Test Coverage

### Running Tests with Coverage

```bash
# Run all tests with coverage
go test ./... -cover

# Generate detailed coverage report
go test ./... -coverprofile=coverage.out
go tool cover -html=coverage.out -o coverage.html

# View coverage in terminal
go tool cover -func=coverage.out
```

### Coverage Goals

| Component | Target Coverage |
|-----------|-----------------|
| MCP Server Tools | 90%+ |
| Proxy API Handlers | 85%+ |
| Internal Business Logic | 80%+ |
| Integration Glue Code | 60%+ |

### Excluding Code from Coverage

```go
// Use build tags for generated or test-only code
//go:build !test

// Or explicitly mark with comment
// SKIP_COVERAGE
func generatedCode() {
    // ...
}
```

---

## Continuous Integration (CI)

### GitHub Actions Workflow

```yaml
name: Tests

on: [push, pull_request]

jobs:
  test:
    runs-on: ubuntu-latest

    services:
      postgres:
        image: postgres:16
        env:
          POSTGRES_PASSWORD: postgres
          POSTGRES_DB: test_db
        options: >-
          --health-cmd pg_isready
          --health-interval 10s
          --health-timeout 5s
          --health-retries 5

      redis:
        image: redis:7
        options: >-
          --health-cmd "redis-cli ping"
          --health-interval 10s
          --health-timeout 5s
          --health-retries 5

    steps:
      - uses: actions/checkout@v3

      - uses: actions/setup-go@v4
        with:
          go-version: '1.23'

      - name: Install dependencies
        run: go mod download

      - name: Run unit tests
        run: go test ./... -v -short

      - name: Run integration tests
        env:
          DATABASE_URL: postgres://postgres:postgres@localhost/test_db
          REDIS_URL: redis://localhost:6379
        run: go test ./... -v -run Integration

      - name: Generate coverage report
        run: |
          go test ./... -coverprofile=coverage.out
          go tool cover -func=coverage.out

      - name: Check coverage threshold
        run: |
          coverage=$(go tool cover -func=coverage.out | grep total | awk '{print $3}' | sed 's/%//')
          if (( $(echo "$coverage < 80.0" | bc -l) )); then
            echo "Coverage $coverage% is below 80% threshold"
            exit 1
          fi
```

---

## Performance Testing

### Benchmark Tests

```go
func BenchmarkHandleCreatePayment(b *testing.B) {
    req := mcp.CallToolRequest{
        Params: map[string]interface{}{
            "amount_usdc": "0.050000",
            "network":     "base",
            "pay_to":      "0x742d35Cc6634C0532925a3b844Bc9e7595f0bEb",
        },
    }

    b.ResetTimer()
    for i := 0; i < b.N; i++ {
        handleCreatePayment(req)
    }
}
```

**Run benchmarks:**
```bash
go test -bench=. -benchmem
```

### Load Testing (Optional)

Use tools like `k6` or `vegeta` for HTTP load testing:

```javascript
// k6 script
import http from 'k6/http';

export let options = {
  vus: 100,
  duration: '30s',
};

export default function() {
  let payload = JSON.stringify({
    data: 'dGVzdCBkYXRh',
  });

  http.post('http://localhost:8080/v1/quote', payload, {
    headers: { 'Content-Type': 'application/json' },
  });
}
```

---

## Test Helpers and Utilities

### Assertion Library (testify)

```bash
go get github.com/stretchr/testify
```

**Usage:**
```go
import (
    "testing"
    "github.com/stretchr/testify/assert"
    "github.com/stretchr/testify/require"
)

func TestExample(t *testing.T) {
    // assert: test continues even if fails
    assert.Equal(t, expected, actual, "Values should match")

    // require: test stops immediately if fails
    require.NoError(t, err, "Must not error")
}
```

### HTTP Test Helpers

```go
func postJSON(url string, payload interface{}) (*http.Response, error) {
    body, _ := json.Marshal(payload)
    return http.Post(url, "application/json", bytes.NewReader(body))
}

func getJSON(url string, target interface{}) error {
    resp, err := http.Get(url)
    if err != nil {
        return err
    }
    defer resp.Body.Close()

    return json.NewDecoder(resp.Body).Decode(target)
}
```

---

## Testing Checklist

Before merging code:

- [ ] All unit tests pass (`go test ./... -short`)
- [ ] All integration tests pass
- [ ] Code coverage >= 80%
- [ ] No race conditions (`go test -race ./...`)
- [ ] Benchmarks show acceptable performance
- [ ] E2E tests pass on testnets (manual or CI)
- [ ] Error cases are tested
- [ ] Edge cases are covered
- [ ] Mocks are used for external dependencies
- [ ] Tests are deterministic (no flaky tests)

---

## References

- Go Testing: https://pkg.go.dev/testing
- Testify: https://github.com/stretchr/testify
- Go Test Coverage: https://go.dev/blog/cover
- Table-Driven Tests: https://dave.cheney.net/2013/06/09/writing-table-driven-tests-in-go
