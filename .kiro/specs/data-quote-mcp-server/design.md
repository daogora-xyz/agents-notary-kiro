# data-quote-mcp-server Design

**Component:** data-quote-mcp-server
**Version:** 1.0.0

---

## Architecture

```
┌─────────────────────────────────────┐
│   data-quote-mcp-server             │
│                                     │
│  ┌────────────────────────────────┐│
│  │ Tools                          ││
│  │ • check_data_size              ││
│  │ • get_cirx_price               ││
│  │ • calculate_quote              ││
│  └─────┬──────────────┬───────────┘│
│        │              │            │
│  ┌─────▼────┐  ┌──────▼─────┐    │
│  │ Pricing  │  │ CoinGecko  │    │
│  │ Logic    │  │ Client     │    │
│  └──────────┘  └────────────┘    │
└─────────────────────────────────────┘
                    │
                    ▼
            ┌───────────────┐
            │ CoinGecko API │
            └───────────────┘
```

---

## Data Models

### Quote Result
```go
type QuoteResult struct {
    USDCAmount     string           `json:"usdc_amount"`
    CIRXFee        float64          `json:"cirx_fee"`
    CIRXPriceUSD   float64          `json:"cirx_price_usd"`
    MarginPercent  float64          `json:"margin_percent"`
    Breakdown      map[string]string `json:"breakdown"`
}
```

---

## Tool Designs

### 1. check_data_size
- Detect encoding (base64, hex, plaintext)
- Calculate byte size
- Format human-readable (KB, MB)

### 2. get_cirx_price
- GET `/simple/price?ids=circular&vs_currencies=usd`
- Cache in memory (5min TTL)
- Return price with fetch timestamp

### 3. calculate_quote
- `cost = 4 * cirx_price`
- `margin = cost * margin%`
- `total = cost + margin`
- Return detailed breakdown

---

## References

- Requirements: `#[[file:requirements.md]]`
- Steering: `#[[file:../../steering/mcp-server-patterns.md]]`
