---
inclusion: always
---

# Project Structure

This document defines the monorepo structure for the certify.ar4s.com platform. We use a **monorepo** approach to manage all 5 components (4 MCP servers + 1 proxy) in a single repository.

## Directory Layout

```
certify-ar4s/
├── mcp-servers/              # All MCP servers (4 total)
│   ├── x402-mcp-server/
│   ├── circular-protocol-mcp-server/
│   ├── data-quote-mcp-server/
│   └── qr-code-mcp-server/
│
├── proxy/                    # MCP Host proxy (certify.ar4s.com)
│
├── pkg/                      # Shared Go packages
│
├── docs/                     # Documentation
│
├── scripts/                  # Development and deployment scripts
│
├── deployments/              # Docker and Kubernetes manifests
│
├── .github/workflows/        # CI/CD pipelines
│
├── .kiro/                    # Kiro spec-driven development
│   ├── steering/
│   └── specs/
│
├── go.mod                    # Go module definition
├── go.sum
├── Makefile                  # Build automation
└── README.md
```

## Component Breakdown

### mcp-servers/

All MCP servers follow the same internal structure:

```
<server-name>/
├── main.go               # Entry point: MCP server initialization
├── config.yaml           # Server configuration
├── tools/                # Tool implementations (1 file per tool)
│   ├── tool1.go
│   └── tool2.go
├── internal/             # Internal packages (unexported)
│   ├── client/           # External API clients
│   └── logic/            # Business logic
└── tests/                # Tests specific to this server
```

**Purpose**: Each MCP server provides specialized tools for the proxy to orchestrate.

**Conventions**:
- Each tool is a separate file in `tools/`
- Tool files named after the tool: `create_payment.go` for `create_payment_requirement` tool
- `internal/` packages are not importable by other servers (encapsulation)
- All servers use mcp-go framework

### proxy/

The HTTP API gateway that orchestrates MCP servers:

```
proxy/
├── main.go                   # Entry point: HTTP server + MCP client connections
├── config.yaml               # Proxy configuration
│
├── api/                      # HTTP layer
│   ├── handlers/             # HTTP request handlers
│   │   ├── quote.go          # POST /v1/quote
│   │   ├── certify.go        # POST /v1/certify
│   │   ├── status.go         # GET /v1/status/:id
│   │   └── qr.go             # GET /v1/qr/:id
│   ├── middleware/           # Gin/Echo middleware
│   │   ├── auth.go           # API key authentication
│   │   ├── cors.go           # CORS handling
│   │   ├── ratelimit.go      # Rate limiting
│   │   └── logging.go        # Structured logging
│   └── router.go             # Route registration
│
├── internal/
│   ├── mcp/                  # MCP client logic
│   │   └── client.go         # Connections to 4 MCP servers
│   ├── orchestration/        # Workflow orchestration
│   │   ├── workflow.go       # Multi-step certification flow
│   │   └── state_machine.go  # State transitions
│   ├── storage/              # Data persistence
│   │   ├── postgres.go       # PostgreSQL operations
│   │   └── redis.go          # Redis caching
│   └── retry/                # Retry logic
│       └── queue.go          # Exponential backoff retry queue
│
├── migrations/               # Database migrations (golang-migrate)
│   ├── 001_init.up.sql
│   └── 001_init.down.sql
│
└── tests/                    # Proxy integration tests
```

**Purpose**: Accepts HTTP requests from any LLM, translates to MCP protocol calls, orchestrates payment → certification workflow.

**Conventions**:
- HTTP handlers in `api/handlers/` (one file per endpoint)
- Middleware applied in `api/router.go`
- MCP client connections initialized in `main.go`, passed to handlers
- State machine in `internal/orchestration/state_machine.go`

### pkg/

Shared packages used by both proxy and MCP servers:

```
pkg/
├── models/                   # Domain models
│   ├── request.go            # CertificationRequest
│   ├── payment.go            # Payment, PaymentRequirement
│   └── certification.go      # Certification, Proof
│
├── crypto/                   # Cryptographic utilities
│   └── signing.go            # Key generation, signing, verification
│
└── errors/                   # Custom error types
    └── errors.go             # PaymentError, CertificationError, etc.
```

**Purpose**: Reduce code duplication, ensure consistent data models.

**Conventions**:
- Only shared code goes here (if used by 2+ components)
- Models must be JSON-serializable (use `json` tags)
- No external dependencies in `pkg/` (keep it lightweight)

### docs/

High-level documentation:

```
docs/
├── OVERVIEW.md               # Moved from SPEC.md
├── API.md                    # HTTP API reference
├── ARCHITECTURE.md           # System architecture diagrams
├── DEPLOYMENT.md             # Deployment guides
└── RUNBOOK.md                # Operations runbook
```

**Purpose**: User-facing and operator-facing documentation.

### scripts/

Development and deployment automation:

```
scripts/
├── setup-dev.sh              # Initialize local dev environment
├── run-all-servers.sh        # Start all 4 MCP servers + proxy
└── migrate.sh                # Run database migrations
```

**Purpose**: Make common tasks scriptable.

**Conventions**:
- Bash scripts with clear error handling
- Scripts assume they're run from project root
- Include usage instructions in script comments

### deployments/

Docker and Kubernetes manifests:

```
deployments/
├── docker/
│   ├── Dockerfile.proxy          # certify.ar4s.com service
│   └── Dockerfile.mcp-server     # Base image for all MCP servers
│
├── kubernetes/
│   ├── proxy-deployment.yaml     # Proxy deployment + service
│   ├── mcp-servers-deployment.yaml
│   └── configmap.yaml            # Configuration
│
└── docker-compose.yml            # Local development stack
```

**Purpose**: Production-ready deployment configs.

**Conventions**:
- Multi-stage Docker builds (build → runtime)
- Kubernetes manifests use ConfigMaps for config
- `docker-compose.yml` includes PostgreSQL, Redis, proxy, and all 4 MCP servers

### .kiro/

Kiro spec-driven development files:

```
.kiro/
├── steering/                     # Project-wide context
│   ├── product-overview.md       # Mission, value prop (inclusion: always)
│   ├── tech-stack.md             # Technology decisions (inclusion: always)
│   ├── project-structure.md      # This file (inclusion: always)
│   ├── api-standards.md          # API conventions (inclusion: always)
│   ├── security-policies.md      # Security guidelines (inclusion: always)
│   ├── x402-integration.md       # x402 specifics (fileMatch: x402-mcp-server/**)
│   ├── circular-protocol-integration.md
│   ├── mcp-server-patterns.md    # MCP best practices (fileMatch: mcp-servers/**)
│   └── testing-patterns.md       # Testing guidelines (inclusion: manual)
│
└── specs/                        # Feature specs (3 files each)
    ├── x402-mcp-server/
    │   ├── requirements.md
    │   ├── design.md
    │   └── implementation.md
    ├── circular-protocol-mcp-server/
    ├── data-quote-mcp-server/
    ├── qr-code-mcp-server/
    └── certify-proxy/
```

**Purpose**: Spec-driven development following Kiro methodology.

**Conventions**:
- Steering files: Project-wide knowledge
- Specs: Feature-specific requirements, design, implementation tasks
- See `.kiro/steering/` files for more details

## File Naming Conventions

### Go Files
- Use snake_case for file names: `state_machine.go`, `create_payment.go`
- Test files: `<name>_test.go`
- One primary struct/interface per file (match file name to struct name)

### Configuration Files
- `config.yaml` for each service (YAML format)
- Environment-specific overrides: `config.dev.yaml`, `config.prod.yaml`

### Documentation
- All caps for root-level docs: `README.md`, `LICENSE`
- Sentence case for nested docs: `api-guide.md`, `deployment-checklist.md`

## Import Paths

Given Go module: `github.com/yourusername/certify-ar4s`

Example imports:
```go
// Shared models
import "github.com/yourusername/certify-ar4s/pkg/models"

// Proxy internal packages (from within proxy/)
import "github.com/yourusername/certify-ar4s/proxy/internal/mcp"

// MCP server tools (from within that server)
import "github.com/yourusername/certify-ar4s/mcp-servers/x402-mcp-server/tools"
```

**Rules**:
- `pkg/` is importable by all components
- `internal/` packages are NOT importable outside their parent directory
- Cross-server imports are NOT allowed (servers are independent)

## Build Targets

The Makefile provides these targets:

```makefile
make build          # Build all binaries (proxy + 4 MCP servers)
make test           # Run all tests
make lint           # Run golangci-lint
make migrate        # Run database migrations (requires DATABASE_URL)
make dev            # Start local dev environment (docker-compose up)
make docker         # Build Docker images
make deploy-k8s     # Deploy to Kubernetes (requires kubectl configured)
```

## Version Control

### .gitignore
Exclude:
- `bin/` (compiled binaries)
- `*.env` (secrets)
- `*.key`, `*.pem` (private keys)
- IDE configs (`.vscode/`, `.idea/`)
- OS files (`.DS_Store`, `Thumbs.db`)

### Commit Conventions
Follow Conventional Commits:
- `feat(proxy): add status endpoint`
- `fix(x402): correct signature verification`
- `docs: update API reference`
- `chore: bump dependencies`

## Development Workflow

1. **Setup**: `make dev` (starts PostgreSQL, Redis, services)
2. **Develop**: Edit code in `proxy/`, `mcp-servers/<server>/`
3. **Test**: `make test` (runs all unit + integration tests)
4. **Lint**: `make lint` (catches issues early)
5. **Build**: `make build` (compiles binaries to `bin/`)
6. **Commit**: Follow Conventional Commits format
7. **Push**: CI runs tests + linting automatically

## References

- Go project layout: https://github.com/golang-standards/project-layout
- Kiro methodology: https://kiro.dev/docs/steering & https://kiro.dev/docs/specs
- mcp-go examples: https://mcp-go.dev
