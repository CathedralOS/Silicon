# Silicon

Domain-grouped, proof-checked hardware simulation and silicon emulation library written in [Omega](https://github.com/CathedralOS/Omega).

`Silicon` owns standard, console-agnostic hardware building blocks (`reaches none`, crash-free core contracts) shared across `Fabrica`, `Atlantis`, `Starlet`, and `OsEmu`:

- `core/` — Master clock & rational tick ratios, deterministic event wheel, static `Bus` / `FastBus` contracts, electrical pin lines, hardware fault taxonomy, and snapshot traits.
- `memory/` — Copy-on-Write (CoW) paged RAM banks, SRAM, DRAM, NOR/NAND Flash (with bad-block & ECC state), and EEPROM.
- `execution/` — Direct-mapped Software Micro-TLB (statically proved bounds, zero host signal handlers), executable-page SMC invalidation, Tier 1 threaded micro-op buffers, and Tier 2 verified Omega/Psi lifter IR.
- `interconnects/` — Generic serial/link shift lines, SPI, I2C, UART, SD, and JOYBUS wire primitives.
- `processors/arm/` — Canonical ARMv4T (`ARM7TDMI`) and ARMv5TEJ (`ARM926EJ-S` + CP15 MMU + TCMs) cores.
- `processors/ppc/` — Canonical PowerPC 750 family (`Gekko` and `Broadway`: BATs, Segment Registers, Hashed Page Table, Paired Singles, and DSI/ISI/double-fault detection).
- `processors/mips/` — Canonical MIPS I (`R3000A`) and MIPS III (`NEC VR4300`: 64-bit GPRs, COP0, 32-entry TLB + I-TLB micro-cache, COP1 IEEE-754 FPU, KSEG0/RDRAM fast-path).
- [`processors/mos/`](processors/mos/) — Ricoh 2A03 CPU for GameCom. Models bus reads and writes, interrupt polling, indexed page crossings and read-modify-write timing. Run `omega build --compare-tests processors/mos/build.omg`.
- [`processors/x86/`](processors/x86/) — Long-mode interpreter with four-level paging, protected interrupt gates, integer and selected SIMD operations, system registers and port I/O. [OsEmu](https://github.com/CathedralOS/OsEmu) uses this core to run Cathedral's UEFI kernel smoke workload through Ring 3. Unsupported instructions stop at an inspectable RIP.
- [`processors/x86-reset/`](processors/x86-reset/) — Reset-vector execution, 16-bit decoding, a flat 32-bit protected-mode subset and the handoff into the x86-64 core. Uses the same physical bus contract. General firmware coverage is in progress.

Run `omega build --compare-tests processors/x86/build.omg` and
`omega build --compare-tests processors/x86-reset/build.omg` to compare Psi
and native execution of both x86 packages.
