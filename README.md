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
- [`processors/x86/`](processors/x86/) — Initial long-mode instruction interpreter and four-level paging for [OsEmu](https://github.com/CathedralOS/OsEmu). Supports direct entry, a subset of MOV, CMP, TEST and branch encodings, port I/O and interrupt exits, HLT and precise memory faults. Unsupported instructions stop execution. Run `omega build --compare-tests processors/x86/build.omg` to exercise both execution engines.
