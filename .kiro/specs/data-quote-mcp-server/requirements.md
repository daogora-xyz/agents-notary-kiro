# data-quote-mcp-server Requirements

**Component:** data-quote-mcp-server
**Purpose:** Pricing and data size calculation
**Version:** 1.0.0

---

## Overview

The data-quote-mcp-server provides 3 tools for calculating certification costs: data size checking, CIRX price fetching, and quote calculation.

---

## User Stories

### US-Q001: Check Data Size
- Tool calculates byte size from base64/hex data
- Returns size in bytes and human-readable format

### US-Q002: Get CIRX Price
- Fetches current CIRX/USD from CoinGecko API
- Caches price for 5 minutes
- Returns price with timestamp

### US-Q003: Calculate Quote
- Formula: `(4 CIRX × CIRX_price) × (1 + margin%)`
- Returns USDC amount and detailed breakdown
- Default margin: 65%

---

## Functional Requirements

- CoinGecko API client
- In-memory price cache (5min TTL)
- Data size calculation (base64, hex, plaintext)
- Quote breakdown generation

---

## Configuration

```yaml
pricing:
  cirx_fee: 4.0
  default_margin_percent: 65.0
  coingecko_api_url: "https://api.coingecko.com/api/v3"
  price_cache_ttl: "5m"
```

---

## Success Metrics

- [ ] All 3 tools implemented
- [ ] Price cache works
- [ ] Quote calculation accurate
- [ ] 90%+ test coverage
