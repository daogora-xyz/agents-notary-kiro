# data-quote-mcp-server Implementation

**Component:** data-quote-mcp-server
**Version:** 1.0.0

---

## Implementation Tasks

### TASK-018: Server Setup (Week 3, Day 5)
- Initialize Go module
- Create directory structure
- Set up MCP server
- Add CoinGecko client dependency

### TASK-019: Tool - check_data_size (Week 3, Day 5)

```go
func HandleCheckDataSize(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    data := req.Params["data"].(string)

    // Detect encoding and calculate size
    var sizeBytes int
    if strings.HasPrefix(data, "0x") {
        // Hex encoding
        sizeBytes = (len(data) - 2) / 2
    } else {
        // Try base64 decode
        decoded, err := base64.StdEncoding.DecodeString(data)
        if err == nil {
            sizeBytes = len(decoded)
        } else {
            // Plaintext
            sizeBytes = len(data)
        }
    }

    return successResult(map[string]interface{}{
        "size_bytes": sizeBytes,
        "size_human": formatBytes(sizeBytes),
    })
}
```

### TASK-020: Tool - get_cirx_price (Week 3, Day 5)

```go
var priceCache struct {
    sync.RWMutex
    price      float64
    fetchedAt  time.Time
}

func HandleGetCIRXPrice(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    // Check cache
    priceCache.RLock()
    if time.Since(priceCache.fetchedAt) < 5*time.Minute {
        price := priceCache.price
        priceCache.RUnlock()
        return successResult(map[string]interface{}{
            "cirx_price_usd": price,
            "cached": true,
        })
    }
    priceCache.RUnlock()

    // Fetch from CoinGecko
    resp, err := http.Get("https://api.coingecko.com/api/v3/simple/price?ids=circular&vs_currencies=usd")
    if err != nil {
        return errorResult("api_error", err.Error())
    }
    defer resp.Body.Close()

    var result map[string]map[string]float64
    json.NewDecoder(resp.Body).Decode(&result)
    price := result["circular"]["usd"]

    // Update cache
    priceCache.Lock()
    priceCache.price = price
    priceCache.fetchedAt = time.Now()
    priceCache.Unlock()

    return successResult(map[string]interface{}{
        "cirx_price_usd": price,
        "cached": false,
    })
}
```

### TASK-021: Tool - calculate_quote (Week 3, Day 5)

```go
func HandleCalculateQuote(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    cirxPrice, ok := req.Params["cirx_price_usd"].(float64)
    if !ok {
        // Fetch price if not provided
        priceResult, err := HandleGetCIRXPrice(req)
        if err != nil {
            return nil, err
        }
        // Extract price from result...
    }

    margin := getOptionalFloat(req.Params, "margin_percent", 65.0)

    // Calculate
    cirxCost := 4.0 * cirxPrice
    marginAmount := cirxCost * (margin / 100.0)
    total := cirxCost + marginAmount

    quote := QuoteResult{
        USDCAmount:    fmt.Sprintf("%.6f", total),
        CIRXFee:       4.0,
        CIRXPriceUSD:  cirxPrice,
        MarginPercent: margin,
        Breakdown: map[string]string{
            "cirx_cost":      fmt.Sprintf("4 CIRX × $%.4f = $%.4f", cirxPrice, cirxCost),
            "service_margin": fmt.Sprintf("$%.4f (%.0f%%)", marginAmount, margin),
            "total":          fmt.Sprintf("$%.6f", total),
        },
    }

    return successResult(quote)
}
```

---

## Testing

- Test size calculation for base64, hex, plaintext
- Test price fetch and caching
- Test quote calculation with different margins
- Mock CoinGecko API for tests

---

## References

- Requirements: `#[[file:requirements.md]]`
- Design: `#[[file:design.md]]`
