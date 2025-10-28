---
inclusion: always
---

# Technology Stack

## Language & Runtime

### Go 1.23+
**Why Go:**
- Native concurrency with goroutines (essential for MCP client connections)
- Strong static typing (prevents runtime errors in payment/certification flows)
- Fast compilation and execution (critical for sub-10s certification SLA)
- Excellent stdlib (HTTP, crypto, JSON)
- Low memory footprint (cost-effective deployment)

**Conventions:**
- Use `go fmt` for formatting
- Follow https://github.com/golang-standards/project-layout for structure
- Error handling: always check errors, wrap with `fmt.Errorf("context: %w", err)`
- Context propagation: pass `context.Context` as first parameter

## MCP Framework

### mcp-go (github.com/mark3labs/mcp-go)
**Why mcp-go:**
- Official Go implementation of Model Context Protocol
- Supports stdio, HTTP, and SSE transports
- Type-safe tool definitions with JSON schema validation
- Built-in error handling and recovery
- Active maintenance by Mark III Labs

**Usage Patterns:**
```go
// Server setup
s := server.NewMCPServer("ServerName", "1.0.0",
    server.WithToolCapabilities(true),
)

// Tool registration
s.AddTool(
    mcp.NewTool("tool_name",
        mcp.WithDescription("Tool description"),
        mcp.WithString("param", mcp.Required()),
    ),
    handleToolFunc,
)

// Client connections
c, err := client.NewStdioClient("go", nil, "run", "/path/to/server/main.go")
```

Reference: `#[[file:.kiro/steering/mcp-server-patterns.md]]` for detailed patterns

## HTTP Framework

### Gin or Echo
**Why Gin/Echo:**
- Fast HTTP router (handles 100+ concurrent requests easily)
- Middleware support (auth, CORS, rate limiting, logging)
- Clean API for JSON request/response
- Extensive community support

**Preferred**: Gin for now (more examples, slightly faster)

**Usage Patterns:**
```go
r := gin.Default()
r.Use(authMiddleware, rateLimitMiddleware)
r.POST("/v1/certify", handleCertify)
r.GET("/v1/status/:id", handleStatus)
```

## Data Layer

### PostgreSQL 16+
**Why PostgreSQL:**
- ACID compliance (critical for payment tracking)
- JSONB support (flexible storage for payment payloads)
- Strong consistency (no lost payments or certifications)
- Mature ecosystem (reliable drivers, pgAdmin, backups)

**Conventions:**
- Use `sqlx` for Go database access (not full ORM)
- Always use parameterized queries (prevent SQL injection)
- Migrations via `golang-migrate`
- Connection pooling: max 50 connections
- Indexes on: request_id, status, created_at

### Redis 7+
**Why Redis:**
- Fast caching (CIRX price, payment status - 5min TTL)
- Rate limiting (atomic INCR operations)
- Pub/Sub for real-time updates (optional)

**Conventions:**
- Use `go-redis/redis/v9` client
- Key naming: `<service>:<entity>:<id>` e.g., `certify:price:cirx_usd`
- Always set TTL on cached data

## Blockchain Integration

### EVM Chains - go-ethereum (geth)
**Why geth:**
- Standard Go client for Ethereum-compatible chains
- Full RPC support (eth_call, eth_sendTransaction, etc.)
- EIP-3009 compatible (signature recovery)
- Multi-network support (Base, Arbitrum, Polygon)

**Networks Supported:**
- Base Mainnet (Chain ID: 8453)
- Base Sepolia (Chain ID: 84532 - testnet)
- Arbitrum (Chain ID: 42161)

### Circular Protocol - HTTP REST API
**Why REST:**
- Circular Protocol provides HTTP API (no Go SDK available)
- Simple POST/GET operations
- Standard JSON responses

**Endpoints:**
- `POST Circular_AddTransaction_`: Submit certification
- `GET Circular_GetWalletNonce_`: Retrieve nonce
- `GET transaction by ID`: Poll status

Reference: `#[[file:.kiro/steering/circular-protocol-integration.md]]`

## Payment Protocol

### x402 (Coinbase Open Standard)
**Why x402:**
- Industry standard for HTTP-based crypto payments
- Uses HTTP 402 status code (Payment Required)
- EIP-3009 support (gasless USDC transfers)
- Facilitator handles blockchain complexity
- Works with MetaMask, Coinbase Wallet, Rainbow

**Components:**
- x402 Go library: `github.com/coinbase/x402/go` (if available) or custom implementation
- Facilitator: `https://x402.org/facilitator`
- EIP-3009 signature verification (manual implementation)

Reference: `#[[file:.kiro/steering/x402-integration.md]]`

## Monitoring & Observability

### Prometheus
**Why Prometheus:**
- Industry standard for metrics
- Pull-based (no agent required)
- PromQL for flexible queries
- Alerting via Alertmanager

**Metrics to Track:**
- `certify_certifications_total{status}`: Counter of certifications
- `certify_certification_duration_seconds`: Histogram of latency
- `certify_cirx_wallet_balance`: Gauge of CIRX balance
- `certify_http_request_duration_seconds{method,path,status}`: HTTP latency

### Grafana
**Why Grafana:**
- Beautiful dashboards
- Integrates with Prometheus
- Alerting capabilities
- Sharable JSON dashboard configs

### Zap (Structured Logging)
**Why Zap:**
- Fast structured logger (minimal performance impact)
- JSON output (machine-parsable)
- Multiple log levels (DEBUG, INFO, WARN, ERROR)

**Conventions:**
```go
logger.Info("payment verified",
    zap.String("request_id", reqID),
    zap.String("tx_hash", txHash),
    zap.Float64("amount_usdc", amount),
)
```

### OpenTelemetry (Distributed Tracing)
**Why OpenTelemetry:**
- Standard for distributed tracing
- Tracks requests across services (proxy → MCP servers → blockchains)
- Jaeger backend for visualization

## Deployment

### Docker
**Why Docker:**
- Consistent environments (dev, staging, prod)
- Multi-stage builds (smaller images)
- Standard container format

**Images:**
- `Dockerfile.proxy`: certify.ar4s.com service
- `Dockerfile.mcp-server`: All 4 MCP servers (same base image)

### Kubernetes
**Why Kubernetes:**
- Horizontal scaling (add more proxy replicas under load)
- Health checks and auto-restart
- ConfigMaps for configuration
- Secrets for wallet keys
- HPA (Horizontal Pod Autoscaler)

**Alternative**: Fly.io for simpler deployment

### GitHub Actions (CI/CD)
**Why GitHub Actions:**
- Integrated with repository
- Free for open source
- Docker build support
- Kubernetes deployment support

**Workflows:**
- `.github/workflows/ci.yaml`: Tests, linting, build on PR
- `.github/workflows/deploy.yaml`: Deploy to staging/prod

## Development Tools

### Make
Build automation:
```makefile
.PHONY: build test lint migrate

build:
	go build -o bin/proxy ./proxy
	go build -o bin/x402-server ./mcp-servers/x402-mcp-server

test:
	go test ./... -v -cover

lint:
	golangci-lint run

migrate:
	migrate -path ./proxy/migrations -database $(DATABASE_URL) up
```

### golangci-lint
Static analysis:
- Catches bugs, security issues, style violations
- Runs in CI pipeline

### golang-migrate
Database migrations:
- Up/down migrations for schema changes
- Version-controlled in `proxy/migrations/`

## Security

### Vault (HashiCorp)
**Why Vault:**
- Encrypted storage for wallet private keys
- Dynamic secrets
- Audit logging
- API access for key retrieval

**Alternative**: Kubernetes Secrets (less secure but simpler)

### bcrypt
Password hashing for API keys:
```go
hashedKey, _ := bcrypt.GenerateFromPassword([]byte(apiKey), bcrypt.DefaultCost)
```

## Testing

### Go test + testify
**Why testify:**
- Assertions: `assert.Equal(t, expected, actual)`
- Mocking: `mock.Mock` for interfaces
- Suites: Group related tests

**Coverage Target**: 80%+

**Test Types:**
- Unit tests: Individual functions with mocked dependencies
- Integration tests: Database, Redis, MCP server interactions
- E2E tests: Full flow with testnets

## External Services

### CoinGecko API
**Why CoinGecko:**
- Free tier available
- Reliable CIRX/USD price data
- JSON API

**Endpoint**: `https://api.coingecko.com/api/v3/simple/price?ids=circular&vs_currencies=usd`

### x402 Facilitator
**Service**: `https://x402.org/facilitator`
**Purpose**: Settles EIP-3009 payments on-chain

## Decision Log

### Why Not Node.js/TypeScript?
- Go has better performance for concurrent MCP connections
- Go's static typing prevents runtime errors in payment flows
- mcp-go is the most mature Go MCP library

### Why Not Python?
- Go is faster for high-throughput HTTP APIs
- Better concurrency primitives
- Smaller deployment footprint

### Why PostgreSQL over MongoDB?
- ACID transactions critical for payment tracking
- Strong consistency guarantees
- Better tooling for financial data

### Why Not GraphQL?
- Simple REST API sufficient for current use case
- x402 protocol is REST-based (consistency)
- Easier for LLM clients to integrate

## Version Requirements

```
Go: 1.23+
PostgreSQL: 16+
Redis: 7+
Docker: 24+
Kubernetes: 1.28+
```

## References

- Go Standards: https://github.com/golang-standards/project-layout
- mcp-go Docs: https://mcp-go.dev
- x402 Spec: https://github.com/coinbase/x402
- Circular Protocol API: https://circular-protocol.gitbook.io/standard-apis
