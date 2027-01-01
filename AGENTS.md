# Working in Silicon

Start at [README.md](README.md) and the processor guide. Keep the dependency graph pointing from processors toward execution, memory, interconnects and core. Keep consoles, host I/O and title-specific behavior outside this library.

- Silicon owns reusable hardware, including chip state, clock edges, address decoding, register side effects and cartridge wiring, even with a single consumer. Make changes to pins and banks explicit so interpreter and Chi execution can observe the same transitions. Leave media identification, clock scheduling and bus arbitration to the consuming board.
- Separate instruction dispatch from decode, register state, memory accesses and execution tiers. Follow the flow in [the PPC driver](processors/ppc/gekko_broadway.omg). Keep bus behavior explicit through typed contracts.
- Keep reusable bounds in core and ISA-specific bounds beside the register file. See [PPC slot handling](processors/ppc/registers.omg). Preserve architectural masks, zero registers, alignment faults, exception ordering, wait cycles and partial-write behavior.
- Keep public package paths stable for downstream boards. Search sibling consumers before moving modules or changing signatures.

## Use Omega

- Use Omega whenever it can feasibly do the work. This includes processor cores, execution tiers, tests, scripts, benchmarks, and one-off local automation. Use `omega run` for scripts or an Omega build plan for a native executable.
- Do not write, generate, run or require Python or Node/JavaScript tooling for work Omega can do.

## Keep changes easy to follow

- Give each subsystem one obvious starting file named for the subsystem or its driver. Link back to its caller and forward to the next steps in a short header or local README when imports alone leave that unclear. Avoid circular imports for navigation.
- Aim for 3–8 distinct choices per level. Flat catalogs of interchangeable commands, instructions or tests are fine. Split mixed responsibilities behind meaningful entry points. Skip empty forwarding layers.
- Name parameters, locals and import aliases by role. Avoid single letters and generic numbered names. Preserve public field names and established technical vocabulary.
- Reuse an Omega domain for a recurring invariant. Validate at the boundary and carry the refined value through helpers. Keep relational bounds tied to their actual buffers. Introduce a domain with its first consumer.
- Update imports, links and examples in the same change. Keep refactors behavior-preserving and separate from new features.

## Verification

Run `omega build --offline --compare-tests processors/<isa>/build.omg` and the affected core or execution plan. For shared interfaces also run a consuming board. For execution changes compare interpreter and lifted paths, including fault cases. Benchmark changes to dispatch or memory hot paths on the same workload.

When Nostalgia is checked out beside Silicon, verify cross-package imports, core import aliases, and local links using Omega tools (such as Nostalgia's pure-Omega `tools/boundary_check`).
