Inputs that must make `scripts/ValidateRules.swift` exit non-zero:
valid JSON with invalid semantics, and malformed JSON. The oversize case
(150,001 rules) is generated on demand, see `docs/findings-phase-0.md`.
