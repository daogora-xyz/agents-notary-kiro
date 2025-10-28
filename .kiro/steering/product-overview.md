---
inclusion: always
---

# certify.ar4s.com Product Overview

## Mission

**certify.ar4s.com** is an MCP Host proxy service that enables ANY LLM—regardless of native MCP support—to certify data on the Circular Protocol blockchain with automatic payment handling via x402.

## Core Value Proposition

Transform any LLM into a blockchain-capable entity without requiring:
- Native MCP protocol support
- Direct blockchain integration knowledge
- Manual payment processing
- Cryptocurrency wallet management expertise

## The Problem We Solve

Most LLMs (GPT-4, Gemini, Claude API, etc.) cannot natively:
1. Connect to MCP servers
2. Handle blockchain transactions
3. Process cryptocurrency payments
4. Certify data on distributed ledgers

## Our Solution

A **universal gateway** that:
1. Accepts standard HTTP requests from any LLM
2. Translates requests into MCP protocol interactions
3. Orchestrates multi-chain payment flows (x402 on EVM)
4. Submits certifications to Circular Protocol blockchain
5. Returns proofs in simple JSON responses

## Architecture Philosophy

### Separation of Concerns
We build **4 specialized MCP servers**:
- `x402-mcp-server`: Payment operations (EIP-3009, facilitator integration)
- `circular-protocol-mcp-server`: Blockchain certification operations
- `data-quote-mcp-server`: Pricing and cost calculation
- `qr-code-mcp-server`: QR code generation for mobile wallets

### Universal Payment Protocol
All three user workflows use **x402** as the universal payment initiation mechanism:
- **AI Agents**: Programmatic EIP-3009 signature signing
- **Browser Users**: MetaMask deep links for wallet extensions
- **Mobile Users**: QR codes scanned by mobile wallets

### State Machine Orchestration
Clear state transitions ensure reliability:
```
INITIATED → QUOTED → PAYMENT_PENDING → PAYMENT_VERIFIED → CERTIFYING → COMPLETED/FAILED
```

## Target Users

1. **AI Agents**: LLMs with programmatic wallet access (automated workflows)
2. **Browser Developers**: Users with MetaMask/Coinbase Wallet extensions
3. **Mobile Users**: Users with Rainbow, Coinbase Wallet, or MetaMask mobile apps
4. **Service Operators**: DevOps teams monitoring the platform

## Business Model

### Pricing
- **Cost**: 4 CIRX per certification (~$0.0176 at current prices)
- **Revenue**: $0.05 USDC per certification
- **Margin**: 65% gross margin
- **Break-even**: 284 certifications/day

### Revenue Streams
- Pay-per-certification (primary)
- Volume discounts for enterprise
- SLA-backed premium tier
- White-label API licensing (future)

## Success Metrics

### Technical
- P95 latency < 10 seconds
- 99.5% uptime SLA
- < 2% certification failure rate

### Business
- 1,000+ certifications in first month
- Positive cash flow within 90 days
- All 3 user workflows operational

## Why This Matters

Blockchain certification proves data integrity, timestamps, and provenance. By making this accessible to ANY LLM through a simple HTTP API, we enable:
- AI-generated content verification
- Compliance and audit trails for AI outputs
- Tamper-proof records of AI decision-making
- Decentralized trust layer for autonomous agents

## Strategic Differentiators

1. **No MCP Requirement**: Unlike other services, LLMs don't need native MCP support
2. **Multi-Chain**: Payment on EVM (USDC), certification on Circular Protocol
3. **Universal Payment**: x402 works for agents, browsers, and mobile
4. **Modular Architecture**: MCP servers are reusable by other projects
5. **Production-Ready**: Complete error handling, retry queues, monitoring

## Technology Stack

- **Language**: Go 1.23+
- **MCP Framework**: mcp-go (github.com/mark3labs/mcp-go)
- **Payment Protocol**: x402 (Coinbase open standard)
- **Blockchains**: EVM (Base, Arbitrum) + Circular Protocol L1
- **Database**: PostgreSQL + Redis
- **Deployment**: Docker + Kubernetes

## Next Steps

This overview provides context for all development work. For specific technical details, consult:
- `#[[file:.kiro/steering/tech-stack.md]]` - Technology choices and conventions
- `#[[file:.kiro/steering/api-standards.md]]` - HTTP and MCP API patterns
- `#[[file:.kiro/specs/certify-proxy/requirements.md]]` - Core service requirements
