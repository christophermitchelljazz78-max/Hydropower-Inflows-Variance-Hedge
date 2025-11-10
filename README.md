# Hydropower-Inflows-Variance-Hedge

Parametric revenue hedge for hydropower via seasonal inflow anomalies.

This repository provides a minimal, self-contained Clarinet project implementing:

- basin-inflows-oracle: on-chain registry to publish seasonal hydrologic signals (e.g., SWE, precipitation, runoff forecasts) indexed by period.
- energy-revenue-model: simple price × volume revenue calculator and exposure helpers to reason about energy-revenue under inflow-driven volumes.
- variance-payouts: a variance-band parametric payout contract that pays when realized variance of inflows deviates beyond configured bands.

The contracts are intentionally independent: no cross-contract calls or trait usage. This keeps design simple and auditable and allows composing off-chain.

## Problem motivation
Hydropower generators face revenue volatility driven by seasonal inflow anomalies. Snowpack and precipitation determine reservoir inflows and thus production volumes, while market prices vary independently.

A parametric hedge can reduce revenue variance by paying out when inflows (or their variance) deviate outside expected bands for the season.

## High-level design
- Oracle: Curated publisher can upsert period-indexed tuples of {swe, precip, runoff}. Consumers read off-chain and build analytics.
- Revenue model: Pure functions that compute totals and basic dispersion metrics from caller-supplied lists (no state coupling to keep isolation).
- Variance hedge: Positions have upper/lower variance bands. When realized variance exceeds a band, payout is linear in the distance beyond the band. STX is used for deposits and claims.

## Data model
- Period identifiers: uints chosen by publisher (e.g., 202501 for Jan-2025). The contracts do not parse dates.
- Oracle rows: tuple { swe: uint, precip: uint, runoff: uint } stored by period.
- Hedge position: { owner, band-lower, band-upper, baseline, payout-per-delta, balance, realized } keyed by an app-defined uint id.

## Workflows
1) Publisher posts data
- Admin sets itself with `set-admin` then calls `upsert-inflow` each period.

2) Configure hedge
- Owner calls `create-hedge`, then `fund-hedge` to deposit STX.
- When variance is known, owner calls `record-realized-variance`. If outside the bands, `claim-payout` transfers STX up to the computed amount.

3) Revenue reasoning (offline-friendly)
- Use `energy-revenue-model` with lists of monthly prices and volumes to compute total revenue and variance estimates.

## Development
- Create contracts: `clarinet contract new <name>`
- Lint/typecheck: `clarinet check`
- Test: The project includes a Vitest/Typescript harness; add tests to `tests/`.

## Security and assumptions
- No cross-contract calls or traits are used.
- Only the oracle admin can mutate oracle rows; reads are open.
- Hedge payouts depend solely on parameters and the provided realized variance; oracle and hedge are intentionally decoupled.
- This is a demo; no upgradeability or role revocation is implemented.

## Project structure
- contracts/: Clarity contracts (.clar)
- tests/: JavaScript/TypeScript tests
- Clarinet.toml: Clarinet configuration
- package.json: Node tooling for tests

## Commands
```
clarinet check
clarinet console
clarinet test
```

## License
MIT