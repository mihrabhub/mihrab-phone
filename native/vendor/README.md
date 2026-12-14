# Vendored crates (QR reading)

Downloaded from crates.io on 2026-12-01 with the user's approval, kept here because builds run offline and nothing
may be written outside My_Git (the shared cargo cache is outside it).

| Crate | Version | License |
|---|---|---|
| rqrr | 0.11.0 | (MIT OR Apache-2.0) AND ISC |
| g2p | 1.2.2 | MIT/Apache-2.0 |
| g2gen | 1.2.2 | MIT/Apache-2.0 |
| g2poly | 1.2.2 | MIT/Apache-2.0 |
| lru | 0.18.0 | MIT |

Only the manifests were changed: registry dependencies between these crates point to the sibling folders by
`path`, and dev-dependencies plus rqrr's optional `image` feature were removed. Sources are untouched. Each
folder keeps its original license files.
