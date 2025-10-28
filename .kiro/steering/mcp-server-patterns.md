---
inclusion:
  fileMatch: ["**/mcp-servers/**"]
---

# MCP Server Patterns

This steering file defines best practices, conventions, and patterns for building MCP servers using the mcp-go framework.

## MCP Server Fundamentals

### What is an MCP Server?

An **MCP (Model Context Protocol) Server** is a service that exposes **tools** to MCP clients (like LLMs or proxy services) via a standardized protocol.

**Key Concepts:**
- **Server:** Application that provides tools
- **Client:** Application that uses tools (proxy in our case)
- **Tool:** A function that the server exposes
- **Transport:** Communication mechanism (stdio, HTTP, SSE)

### Why Separate MCP Servers?

We build 4 separate MCP servers instead of one monolith:
1. **Separation of Concerns:** Each server has a single responsibility
2. **Independent Scaling:** Scale servers based on load
3. **Failure Isolation:** One server failure doesn't bring down everything
4. **Reusability:** Other projects can use individual servers
5. **Testing:** Easier to test isolated functionality

---

## Standard MCP Server Structure

All MCP servers follow this template:

```
<server-name>/
├── main.go               # Server initialization and tool registration
├── config.yaml           # Configuration (API URLs, timeouts, etc.)
├── tools/                # Tool implementations (1 file per tool)
│   ├── tool1.go
│   ├── tool2.go
│   └── tool3.go
├── internal/             # Internal packages (unexported)
│   ├── client/           # External API clients
│   ├── logic/            # Business logic
│   └── types.go          # Data structures
└── tests/                # Unit and integration tests
    ├── tool1_test.go
    └── integration_test.go
```

---

## main.go Template

Every MCP server's `main.go` follows this pattern:

```go
package main

import (
    "log"
    "os"

    "github.com/mark3labs/mcp-go/mcp"
    "github.com/mark3labs/mcp-go/server"
)

func main() {
    // 1. Initialize MCP server
    s := server.NewMCPServer(
        "server-name",  // e.g., "x402-mcp-server"
        "1.0.0",        // Version
        server.WithToolCapabilities(true),
    )

    // 2. Register tools
    s.AddTool(
        mcp.NewTool("tool_name",
            mcp.WithDescription("Clear description of what this tool does"),
            mcp.WithString("param1", mcp.Required(),
                mcp.Description("Parameter description")),
            mcp.WithNumber("param2", mcp.Optional(),
                mcp.Description("Optional parameter")),
        ),
        handleToolName, // Handler function
    )

    // Add more tools...

    // 3. Start server (stdio transport)
    if err := server.ServeStdio(s); err != nil {
        log.Fatalf("Server error: %v", err)
        os.Exit(1)
    }
}
```

---

## Tool Handler Pattern

Each tool handler follows this structure:

```go
// handleToolName implements the tool_name MCP tool
// Input: { "param1": "value", "param2": 123 }
// Output: { "result": "data" } or { "error": "message" }
func handleToolName(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    // 1. Extract and validate inputs
    param1, ok := req.Params["param1"].(string)
    if !ok || param1 == "" {
        return errorResult("invalid_param1", "param1 is required and must be a string")
    }

    param2, _ := req.Params["param2"].(float64) // Optional param with default

    // 2. Execute business logic
    result, err := doBusinessLogic(param1, param2)
    if err != nil {
        return errorResult("operation_failed", err.Error())
    }

    // 3. Return success result
    return successResult(map[string]interface{}{
        "result": result,
        "status": "success",
    })
}
```

---

## Helper Functions

Every MCP server should include these helper functions:

```go
// successResult creates a successful tool result
func successResult(data interface{}) (*mcp.CallToolResult, error) {
    jsonBytes, err := json.Marshal(data)
    if err != nil {
        return nil, err
    }

    return &mcp.CallToolResult{
        Content: []interface{}{
            map[string]interface{}{
                "type": "text",
                "text": string(jsonBytes),
            },
        },
        IsError: false,
    }, nil
}

// errorResult creates an error tool result
func errorResult(code, message string) (*mcp.CallToolResult, error) {
    errorData := map[string]interface{}{
        "error":   code,
        "message": message,
    }

    jsonBytes, _ := json.Marshal(errorData)

    return &mcp.CallToolResult{
        Content: []interface{}{
            map[string]interface{}{
                "type": "text",
                "text": string(jsonBytes),
            },
        },
        IsError: true,
    }, nil
}
```

---

## Input Validation Best Practices

### 1. Always Validate Required Parameters

```go
func handleTool(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    // Required string parameter
    param, ok := req.Params["param"].(string)
    if !ok {
        return errorResult("invalid_type", "param must be a string")
    }
    if param == "" {
        return errorResult("missing_param", "param is required")
    }

    // Required number parameter
    amount, ok := req.Params["amount"].(float64)
    if !ok {
        return errorResult("invalid_type", "amount must be a number")
    }
    if amount <= 0 {
        return errorResult("invalid_value", "amount must be positive")
    }
}
```

### 2. Provide Defaults for Optional Parameters

```go
// Optional parameter with default
timeout, _ := req.Params["timeout"].(float64)
if timeout == 0 {
    timeout = 30.0 // Default to 30 seconds
}

// Optional string with default
format, _ := req.Params["format"].(string)
if format == "" {
    format = "json" // Default format
}
```

### 3. Validate Enums

```go
network, ok := req.Params["network"].(string)
if !ok {
    return errorResult("invalid_type", "network must be a string")
}

validNetworks := map[string]bool{
    "base":         true,
    "base-sepolia": true,
    "arbitrum":     true,
}

if !validNetworks[network] {
    return errorResult("invalid_network",
        "network must be one of: base, base-sepolia, arbitrum")
}
```

### 4. Validate Formats (Addresses, Hashes, etc.)

```go
import "regexp"

// Ethereum address validation
addressRegex := regexp.MustCompile(`^0x[a-fA-F0-9]{40}$`)
if !addressRegex.MatchString(address) {
    return errorResult("invalid_address", "address must be a valid Ethereum address")
}

// SHA-256 hash validation
hashRegex := regexp.MustCompile(`^0x[a-fA-F0-9]{64}$`)
if !hashRegex.MatchString(hash) {
    return errorResult("invalid_hash", "hash must be a 32-byte hex string with 0x prefix")
}
```

---

## Error Handling

### Error Response Structure

Always use this structure for errors:

```json
{
  "error": "ERROR_CODE",
  "message": "Human-readable error message",
  "details": {
    "additional": "context"
  }
}
```

**Example:**
```go
return errorResult("invalid_signature", "EIP-3009 signature verification failed")
```

### Error Code Naming

- Use SCREAMING_SNAKE_CASE for error codes
- Be specific: `INVALID_SIGNATURE` not `ERROR`
- Include context: `FACILITATOR_TIMEOUT` not `TIMEOUT`

**Good Examples:**
- `INVALID_SIGNATURE`
- `AMOUNT_MISMATCH`
- `API_REQUEST_FAILED`
- `INSUFFICIENT_BALANCE`

**Bad Examples:**
- `error` (too generic)
- `err1` (not descriptive)
- `InvalidSignature` (wrong case)

---

## Configuration Management

### config.yaml Structure

```yaml
# Server metadata
server:
  name: "x402-mcp-server"
  version: "1.0.0"
  log_level: "info"

# External services
services:
  facilitator:
    url: "https://x402.org/facilitator"
    timeout: "5s"

# Tool-specific configuration
tools:
  create_payment:
    default_timeout_seconds: 300
    supported_networks:
      - base
      - base-sepolia
      - arbitrum

# Network-specific configuration
networks:
  base:
    chain_id: 8453
    usdc_contract: "0x036CbD53842c5426634e7929541eC2318f3dCF7e"
```

### Loading Configuration

```go
import (
    "gopkg.in/yaml.v3"
    "os"
)

type Config struct {
    Server struct {
        Name     string `yaml:"name"`
        Version  string `yaml:"version"`
        LogLevel string `yaml:"log_level"`
    } `yaml:"server"`

    Services struct {
        Facilitator struct {
            URL     string `yaml:"url"`
            Timeout string `yaml:"timeout"`
        } `yaml:"facilitator"`
    } `yaml:"services"`
}

func loadConfig(path string) (*Config, error) {
    data, err := os.ReadFile(path)
    if err != nil {
        return nil, err
    }

    var config Config
    err = yaml.Unmarshal(data, &config)
    return &config, err
}
```

---

## Logging

### Structured Logging with Zap

```go
import (
    "go.uber.org/zap"
)

var logger *zap.Logger

func init() {
    logger, _ = zap.NewProduction()
}

func handleTool(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    logger.Info("tool invoked",
        zap.String("tool", "tool_name"),
        zap.Any("params", req.Params),
    )

    // ... tool logic ...

    logger.Info("tool completed",
        zap.String("tool", "tool_name"),
        zap.Duration("duration", time.Since(start)),
        zap.Bool("success", true),
    )

    return result, nil
}
```

### Log Levels

- **DEBUG:** Detailed diagnostic info (not in production)
- **INFO:** Normal operations (tool invoked, API called, result returned)
- **WARN:** Recoverable issues (retry triggered, validation warning)
- **ERROR:** Failures requiring attention (API error, invalid input)

---

## Testing MCP Servers

### Unit Testing Tools

```go
func TestHandleToolName_Success(t *testing.T) {
    // Given
    req := mcp.CallToolRequest{
        Params: map[string]interface{}{
            "param1": "value",
            "param2": 123.0,
        },
    }

    // When
    result, err := handleToolName(req)

    // Then
    assert.NoError(t, err)
    assert.False(t, result.IsError)

    // Parse result
    var output map[string]interface{}
    json.Unmarshal([]byte(result.Content[0].(map[string]interface{})["text"].(string)), &output)

    assert.Equal(t, "success", output["status"])
}

func TestHandleToolName_MissingParam(t *testing.T) {
    // Given
    req := mcp.CallToolRequest{
        Params: map[string]interface{}{
            // param1 missing
        },
    }

    // When
    result, err := handleToolName(req)

    // Then
    assert.NoError(t, err)
    assert.True(t, result.IsError)

    // Parse error
    var output map[string]interface{}
    json.Unmarshal([]byte(result.Content[0].(map[string]interface{})["text"].(string)), &output)

    assert.Equal(t, "missing_param", output["error"])
}
```

### Integration Testing

```go
func TestMCPServer_Integration(t *testing.T) {
    // Start MCP server
    server := startTestServer(t)
    defer server.Stop()

    // Create MCP client
    client, err := client.NewStdioClient("go", nil, "run", "./main.go")
    assert.NoError(t, err)
    defer client.Close()

    // List tools
    tools, err := client.ListTools()
    assert.NoError(t, err)
    assert.Contains(t, toolNames(tools), "tool_name")

    // Call tool
    result, err := client.CallTool("tool_name", map[string]interface{}{
        "param1": "value",
    })
    assert.NoError(t, err)
    assert.False(t, result.IsError)
}
```

---

## Performance Best Practices

### 1. Use Connection Pooling for HTTP Clients

```go
var httpClient = &http.Client{
    Timeout: 10 * time.Second,
    Transport: &http.Transport{
        MaxIdleConns:        100,
        MaxIdleConnsPerHost: 10,
        IdleConnTimeout:     90 * time.Second,
    },
}
```

### 2. Implement Caching

```go
import "time"

type CachedValue struct {
    Value     interface{}
    ExpiresAt time.Time
}

var cache = make(map[string]CachedValue)

func getCachedOrFetch(key string, ttl time.Duration, fetchFunc func() (interface{}, error)) (interface{}, error) {
    // Check cache
    if cached, ok := cache[key]; ok {
        if time.Now().Before(cached.ExpiresAt) {
            return cached.Value, nil
        }
    }

    // Fetch fresh data
    value, err := fetchFunc()
    if err != nil {
        return nil, err
    }

    // Cache result
    cache[key] = CachedValue{
        Value:     value,
        ExpiresAt: time.Now().Add(ttl),
    }

    return value, nil
}
```

### 3. Set Timeouts for All External Calls

```go
ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
defer cancel()

req, _ := http.NewRequestWithContext(ctx, "GET", url, nil)
resp, err := httpClient.Do(req)
```

---

## Security Best Practices

### 1. Never Log Sensitive Data

```go
// Bad
logger.Info("payment received", zap.String("signature", signature))

// Good
logger.Info("payment received", zap.String("signature_hash", hashSignature(signature)))
```

### 2. Validate All Inputs

```go
// Always validate inputs before processing
if !isValidAddress(address) {
    return errorResult("invalid_address", "Address format is invalid")
}
```

### 3. Use Environment Variables for Secrets

```go
// Bad: Hardcoded in config.yaml
api_key: "sk_live_abc123..."

// Good: Reference environment variable
apiKey := os.Getenv("API_KEY")
if apiKey == "" {
    log.Fatal("API_KEY environment variable not set")
}
```

---

## Deployment Considerations

### Stdio Transport

All our MCP servers use **stdio transport**:
- Server reads requests from stdin
- Server writes responses to stdout
- Client launches server as subprocess

**Why stdio?**
- Simple deployment (no network ports)
- Automatic lifecycle management (client kills server on exit)
- No authentication needed (server only accessible to parent process)

### Running MCP Server Manually

```bash
# Start server (reads from stdin, writes to stdout)
go run ./mcp-servers/x402-mcp-server/main.go

# Send MCP request (JSON-RPC format)
echo '{"jsonrpc":"2.0","method":"tools/list","id":1}' | go run ./mcp-servers/x402-mcp-server/main.go
```

### Docker Deployment

```dockerfile
FROM golang:1.23-alpine AS builder
WORKDIR /app
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN go build -o /mcp-server ./mcp-servers/x402-mcp-server

FROM alpine:latest
COPY --from=builder /mcp-server /mcp-server
ENTRYPOINT ["/mcp-server"]
```

---

## Common Pitfalls

### 1. Not Handling Type Assertions Safely

```go
// Bad: Will panic if param is not a string
param := req.Params["param"].(string)

// Good: Check type assertion
param, ok := req.Params["param"].(string)
if !ok {
    return errorResult("invalid_type", "param must be a string")
}
```

### 2. Forgetting to Close Resources

```go
// Bad: Resource leak
resp, _ := http.Get(url)
body, _ := ioutil.ReadAll(resp.Body)

// Good: Always defer Close()
resp, err := http.Get(url)
if err != nil {
    return errorResult("request_failed", err.Error())
}
defer resp.Body.Close()

body, _ := ioutil.ReadAll(resp.Body)
```

### 3. Not Setting Timeouts

```go
// Bad: Can hang indefinitely
resp, _ := http.Get(url)

// Good: Set timeout
client := &http.Client{Timeout: 5 * time.Second}
resp, err := client.Get(url)
```

---

## MCP Protocol Reference

### Tool Call Request Format

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "tool_name",
    "arguments": {
      "param1": "value",
      "param2": 123
    }
  }
}
```

### Tool Call Response Format

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "result": {
    "content": [
      {
        "type": "text",
        "text": "{\"result\":\"data\"}"
      }
    ],
    "isError": false
  }
}
```

---

## References

- mcp-go Documentation: https://pkg.go.dev/github.com/mark3labs/mcp-go
- MCP Specification: https://spec.modelcontextprotocol.io
- Go Best Practices: https://go.dev/doc/effective_go
- Zap Logging: https://pkg.go.dev/go.uber.org/zap
