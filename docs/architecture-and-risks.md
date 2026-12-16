```markdown
# Architecture Specification, Capacity Valuation, and Risk Controls

## 1. Tokenizing Robot Productive Capacity

Each robot capacity RWA tranche represents a measurable, time-bounded unit of work rather than static equity:
- **Capability Tier:** Standardized classification (e.g., precision assembly, logistics transport, edge AI inference).
- **Capacity Unit:** Verified operating hours or completed task units within a defined epoch.
- **Utilization & SLA Attestation:** Cryptographic proof signed by trusted hardware enclaves (TEE) and operational oracles confirming uptime and task completion.

---

## 2. Multi-Chain Role Separation

### 2.1 Plume (RWA Layer)
- Mints ERC-20 / ERC-1155 capacity tranche tokens backed by registered fleet operators.
- Enforces reserve buffers and maintenance holdbacks so hardware downtime does not immediately default active tranches.

### 2.2 Linea (R2R Settlement Layer)
- Enables autonomous agents and robots to lease idle capacity from peer robots using Account Abstraction (AA) session keys.
- High-value bulk capacity contracts use a **two-step lock-and-settle flow** so abnormal agent behavior can be halted before final payout.

### 2.3 ether.fi / ethFi (DeFi Layer)
- Deposits stablecoins or ETH-denominated liquidity into a structured vault that underwrites active robot capacity tranches.
- Distributes R2R lease fees back to vault participants while keeping liquid receipt tokens composable across DeFi.

---

## 3. Key Risks & Mitigations

1. **Hardware Downtime or Damage:** Require operator collateral reserves (first-loss buffer) and automated capacity reallocation across backup fleet units.
2. **Oracle Spoofing (Fake Work Reports):** Combine hardware-level TEE signatures with cross-checking from counterparty robots receiving the work output.
3. **Liquidity Mismatch in DeFi Vaults:** Match DeFi withdrawal epochs with underlying R2R lease settlement cycles and maintain a liquid reserve tranche.
4. **Autonomous Agent Runaway Spending:** Enforce per-epoch spending caps and dual-signal timelocks on robot AA wallets.
