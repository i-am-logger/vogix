# Rust must-rules

Every Rust repo vendors this file byte for byte. Its CLAUDE.md imports it on line 1, followed by that repo's deltas.
A rule's source is in italics: P is a template pillar, D a decision.

1. **Domain types.** No raw primitive in a public API outside a named seam (`budgets.toml`), no `bool` parameter or
   field, no public newtype field, and no bare literal, in tests and examples too. *P1, D0094, D0181*
2. **Event-driven, sans-IO.** Domain code takes events and queues effects. It holds no callbacks, clock
   or I/O; time arrives as an event, and an adapter reads the machine. *P2, D0094*
3. **Layering.** `layers.toml` gives each crate its role and allowed dependencies. Features are additive. *P3*
4. **Zero-copy.** Borrow input. No allocation in domain code, and no `Box::leak` or `mem::forget`. *P4*
5. **no_std by default, no alloc.** alloc only in silicon's memory area. std only at the app edge and in tests, each
   use named. *P5, D0111*
6. **unsafe only in silicon,** at wrap points the owner approved one by one. The public API stays safe, and every
   other repo forbids `unsafe_code`. *P6, D0109*
7. **Few crates.** One per area, with modules. Split only for a measured reason. *D0181*
8. **Threading.** No threading change without a research note and the owner's answer. *D0120*
9. **Research first.** Before building a codec or protocol, read up on the algorithms, the literature and the best
   implementations, and measure a baseline. *D0181*
10. **Measured claims.** Run on the same box, with an A/A arm, like for like and end to end, and quote ranges that
    don't overlap. Gate on the owner's cost (throughput, total CPU), not a proxy. Anything else is "unmeasured".
    *template, D0070, D0072*
11. **Red first.** Every gate is seen failing for its reason. A failing gate is fixed in code, and a budget moves
    only in a commit of its own that says why. Nothing lands red. *template*
12. **Warnings are errors.** `clippy -D warnings` and `treefmt --fail-on-change` gate every commit, and every example
    in docs runs as a test. Edition 2024 unless a repo's delta says why. *template*
13. **Names in full,** with no abbreviations. Name by subject, never by vendor or version. *D0151, D0181*
14. **Checks and releases through cops.** No GitHub Actions and no hand scripts. *D0097, D0137, D0163*
15. **Sources.** Read the governing text first, cite it as `[[source: <key>]]` with its clause, and pin it in
    `docs/research/sources/MANIFEST.toml`. Strike a wrong claim through in place, and say what replaced it.
    *template*
