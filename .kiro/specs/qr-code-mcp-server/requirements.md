# qr-code-mcp-server Requirements

**Component:** qr-code-mcp-server
**Purpose:** QR code generation for mobile wallet payments
**Version:** 1.0.0

---

## Overview

The qr-code-mcp-server provides 3 tools for QR code generation: ASCII art for terminals, PNG/SVG images, and EIP-681 encoding for x402 payments.

---

## User Stories

### US-QR001: Generate ASCII QR Code
- Tool generates terminal-displayable QR code using █ character
- Input: data string, optional size
- Output: ASCII art QR code

### US-QR002: Generate QR Code Image
- Tool generates PNG or SVG QR code
- Input: data string, format (png/svg), size
- Output: Base64-encoded image

### US-QR003: Encode x402 Payment for QR
- Tool encodes x402 payment requirements in EIP-681 format
- Input: payment requirements, callback URL
- Output: EIP-681 URI for QR encoding

---

## Functional Requirements

- QR code library integration (`github.com/skip2/go-qrcode`)
- ASCII QR code generation with block characters
- PNG/SVG image generation
- Base64 encoding for JSON responses
- EIP-681 URI formatting

---

## Configuration

```yaml
qr:
  default_size: 256
  default_format: "png"
  ascii_block_char: "█"
```

---

## Success Metrics

- [ ] All 3 tools implemented
- [ ] QR codes scannable by mobile wallets
- [ ] ASCII codes display correctly in terminal
- [ ] 90%+ test coverage
