# Rust must-rules

Principles (L0189): RT realtime, EV event-driven, ZC zero-copy, DT domain type systems, NP no primitives.
Each rule: principle (All = all five), why, source (O owner by date, L team log, P template, research), check.

1. Domain types: a primitive is typed where it enters, at a named seam (FFI), and never propagates; no `bool`
   parameter or field, no public newtype field, no bare literal, tests too. DT NP. Why: primitives hide bugs that
   types find. O11-27 L0181 P1, API Guidelines C-NEWTYPE. Check: budgets, trybuild.
2. Sans-IO: domain code takes events, queues effects; no callbacks, clock or I/O. EV RT. Why: realtime is
   event-driven. O11-25 L0094 P2, sans-io. Check: arch, clippy bans, event-waits.
3. Zero-copy: borrow data in place; no allocation per event; no `Box::leak` or `mem::forget`. ZC RT.
   Why: copies cost the hot path. O11-17 O11-26 P4. Check: alloc test, clippy.
4. no_std, no alloc by default; alloc only in silicon at sites `layers.toml` names; std at the app edge, tests.
   ZC RT. Why: no hidden allocation or OS. O11-27 L0111 P5, Embedded Rust Book. Check: bare, layers.
5. unsafe only in silicon, at owner-approved wrap points, behind an API sound for any safe caller; soundness never
   rests on Drop; zerocopy's internals aside. DT. Why: one audited place for UB. O11-25 O11-26 L0109 P6, Reference
   UB list. Check: forbid elsewhere, deny plus one expect per wrap point, confinement, Miri SB+TB per wrap point.
6. `layers.toml` sets each crate's role and dependencies; features additive. EV DT. Why: boundaries hold by build.
   P3. Check: layers, features.
7. Few crates, one per area, modules inside. DT. Why: fewer seams. O11-27 L0181. Check: layers.
8. Threading changes follow papers on threading models and the owner's answer. RT. Why: no guessed concurrency.
   O11-27 L0120. Check: review.
9. Research algorithms, data structures, papers and best implementations, with a baseline, first. RT.
   Why: best of the best. O11-15 O11-25 L0181. Check: sources.
10. Claims measured: same box, equal build and threads, A/A arm, end to end, ranges apart, on the owner's cost,
    else "unmeasured". RT. Why: no apples to oranges. O11-26 L0070 L0072, Mytkowicz 2009.
    Check: instructions.
11. Red first; fix a failing gate in code; lower a budget with its count; raise one in the commit that needs it,
    its message naming the raise; nothing lands red. All. Why: unseen failures prove nothing. P.
    Check: controls, budget-raises.
12. `clippy -D warnings`, treefmt, doctests; edition 2024 unless a delta says. All. Why: no rot.
    P. Check: clippy, format, doctests.
13. Names in full, by subject, not vendor or version. DT. Why: names are read. L0151 L0181. Check: review.
14. Checks run locally; no GitHub Actions or hand scripts. All. Why: one local gate. L0097 L0163.
    Check: no `.github/workflows`.
15. Cite the governing text as `[[source: <key>]]`, pinned in the MANIFEST; strike a wrong claim
    in place. All. Why: claims trace. P. Check: sources.

Known gaps: rules 8 and 13, checked by review only.
