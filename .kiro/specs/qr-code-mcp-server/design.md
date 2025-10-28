# qr-code-mcp-server Design

**Component:** qr-code-mcp-server
**Version:** 1.0.0

---

## Architecture

```
┌────────────────────────────────────┐
│    qr-code-mcp-server              │
│                                    │
│  ┌───────────────────────────────┐│
│  │ Tools                         ││
│  │ • generate_qr_ascii           ││
│  │ • generate_qr_image           ││
│  │ • encode_x402_to_qr           ││
│  └────────────┬──────────────────┘│
│               │                   │
│  ┌────────────▼──────────────────┐│
│  │ QR Library                    ││
│  │ (github.com/skip2/go-qrcode)  ││
│  └───────────────────────────────┘│
└────────────────────────────────────┘
```

---

## Data Models

### QR Options
```go
type QROptions struct {
    Data   string
    Size   int
    Format string // "png", "svg", "ascii"
}
```

---

## Tool Designs

### 1. generate_qr_ascii
- Generate QR bitmap
- Convert to ASCII using █ for black, space for white
- Return multi-line string

### 2. generate_qr_image
- Generate QR code PNG or SVG
- Base64 encode
- Return encoded string

### 3. encode_x402_to_qr
- Extract USDC contract, recipient, amount from payment requirements
- Format as EIP-681 URI:
  `ethereum:{token}@{chain_id}/transfer?address={to}&uint256={amount}`

---

## References

- Requirements: `#[[file:requirements.md]]`
