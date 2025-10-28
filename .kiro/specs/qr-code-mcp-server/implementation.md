# qr-code-mcp-server Implementation

**Component:** qr-code-mcp-server
**Version:** 1.0.0

---

## Implementation Tasks

### TASK-022: Server Setup (Week 4, Day 1)
- Initialize Go module
- Install `github.com/skip2/go-qrcode`
- Set up MCP server

### TASK-023: Tool - generate_qr_ascii (Week 4, Day 1)

```go
func HandleGenerateQRAscii(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    data := req.Params["data"].(string)
    size := getOptionalInt(req.Params, "size", 256)

    // Generate QR code
    qr, err := qrcode.New(data, qrcode.Medium)
    if err != nil {
        return errorResult("generation_failed", err.Error())
    }

    // Get bitmap
    bitmap := qr.Bitmap()

    // Convert to ASCII
    var ascii strings.Builder
    for _, row := range bitmap {
        for _, cell := range row {
            if cell {
                ascii.WriteString("█")
            } else {
                ascii.WriteString(" ")
            }
        }
        ascii.WriteString("\n")
    }

    return successResult(map[string]string{
        "ascii_qr": ascii.String(),
    })
}
```

### TASK-024: Tool - generate_qr_image (Week 4, Day 1)

```go
func HandleGenerateQRImage(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    data := req.Params["data"].(string)
    format := getOptionalString(req.Params, "format", "png")
    size := getOptionalInt(req.Params, "size", 256)

    var imgData []byte
    var err error

    if format == "png" {
        imgData, err = qrcode.Encode(data, qrcode.Medium, size)
    } else if format == "svg" {
        // SVG generation (if library supports)
        return errorResult("unsupported_format", "SVG not yet supported")
    } else {
        return errorResult("invalid_format", "Format must be png or svg")
    }

    if err != nil {
        return errorResult("generation_failed", err.Error())
    }

    // Base64 encode
    encoded := base64.StdEncoding.EncodeToString(imgData)

    return successResult(map[string]interface{}{
        "format":     format,
        "image_data": encoded,
        "size":       size,
    })
}
```

### TASK-025: Tool - encode_x402_to_qr (Week 4, Day 1)

```go
func HandleEncodeX402ToQR(req mcp.CallToolRequest) (*mcp.CallToolResult, error) {
    requirementsData, _ := json.Marshal(req.Params["payment_requirements"])
    var requirements struct {
        Asset             string `json:"asset"`
        PayTo             string `json:"payTo"`
        MaxAmountRequired string `json:"maxAmountRequired"`
        Network           string `json:"network"`
    }
    json.Unmarshal(requirementsData, &requirements)

    // Get chain ID for network
    chainID := getChainID(requirements.Network)

    // Build EIP-681 URI
    eip681URI := fmt.Sprintf(
        "ethereum:%s@%d/transfer?address=%s&uint256=%s",
        requirements.Asset,
        chainID,
        requirements.PayTo,
        requirements.MaxAmountRequired,
    )

    return successResult(map[string]string{
        "eip681_uri": eip681URI,
    })
}
```

---

## Testing

- Test ASCII QR code generation
- Test PNG image generation and base64 encoding
- Test EIP-681 URI formatting
- Scan QR codes with mobile wallet to verify

---

## References

- Requirements: `#[[file:requirements.md]]`
- Design: `#[[file:design.md]]`
