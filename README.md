# Silicon

Domain-grouped, proof-checked hardware simulation and silicon emulation library written in [Omega](https://github.com/CathedralOS/Omega).

`Silicon` owns hardware ICs and silicon building blocks (`reaches none`, crash-free core contracts) with clean, datasheet-defined boundaries that can be verified or reused independently across `Nostalgia`, `Fabrica`, `Atlantis`, `Starlet`, and `OsEmu`. Motherboard wiring, console address maps, boot/security handoffs, savestates, and emulator host/GPU offload bridges stay in the consuming board repo.

- `core/` — Master clock & rational tick ratios, deterministic event wheel, static `Bus` / `FastBus` contracts, electrical pin lines, hardware fault taxonomy, and snapshot traits.
- `memory/` — Copy-on-Write (CoW) paged RAM banks, SRAM, DRAM, RDRAM, NOR/NAND Flash / FlashRAM, and EEPROM chips.
- [`audio/`](audio/README.md) — YM2612 ports, operators, LFO, DAC and timers, and the Sega integrated PSG.
- [`video/vdp16/`](video/vdp16/README.md) — Sega VDP ports, timing, FIFO, DMA engine, planes and sprites.
- [`cartridge/`](cartridge/README.md) — Address and data pin decoding, ROM mapping, RAM and EEPROM wiring, and controller multiplexing.
- [`execution/`](execution/) — Direct-mapped Software Micro-TLB (statically proved bounds, zero host signal handlers), executable-page SMC invalidation, Tier 1 threaded micro-op buffers, shared Tier 2 `source_writer`, and Tier 2 verified Omega/Psi lifter IR.
- `interconnects/` — Generic serial/link shift lines, SPI, I2C, UART, SD, and Joybus 1-wire protocol primitives.
- `video/` & `audio/` — Self-contained discrete graphics and sound ICs with clean command or register-port boundaries (including [`video/rdp/`](video/rdp/README.md), the pure LLE SGI/Nintendo Reality Display Processor, and [`video/vi/`](video/vi/README.md), the pure LLE Reality Video Interface DAC/filter pipeline).
- [`processors/arm/`](processors/arm/) — Canonical ARMv4T (`ARM7TDMI`) and ARMv5TEJ (`ARM926EJ-S` + CP15 MMU + TCMs) cores with Tier 0/1/2 execution.
- [`processors/ppc/`](processors/ppc/) — Canonical PowerPC 750 family (`Gekko` and `Broadway`: BATs, Segment Registers, Hashed Page Table, Paired Singles, and DSI/ISI/double-fault detection) with Tier 0/1/2 execution.
- [processors/ppc64/](processors/ppc64/README.md) — Big-endian PowerPC64 interpreter with integer, floating-point, VMX and optional Xenon VMX128 support for freestanding guests on a caller-supplied 64-bit bus.
- [processors/mips/](processors/mips/README.md) — Canonical MIPS I (`R3000A`) and MIPS III (`NEC VR4300`: 64-bit GPRs, COP0, 32-entry TLB + I-TLB micro-cache, COP1 IEEE-754 FPU, KSEG0/RDRAM fast-path).
- [`processors/rsp/`](processors/rsp/README.md) — Pure LLE SGI/Nintendo Reality Signal Processor (MIPS I scalar core, 128-bit 8-lane COP2 Vector Unit, 4 KiB DMEM/IMEM + decoded block cache, 2D SP DMA, and COP0 RDP link).
- [`processors/r5900/`](processors/r5900/) — R5900 scalar interpreter with 128-bit GPR storage, branch delay slots and precise instruction stops. See the [processor guide](processors/r5900/README.md).
- [`processors/sh4/`](processors/sh4/) — SH-4 integer interpreter with a static bus, delay slots and inspectable fault results. See the [processor guide](processors/sh4/README.md).
- [`processors/m68k/`](processors/m68k/) — MC68000 reset, addressing, transfers, logic and control flow with a big-endian 16-bit bus. See [coverage and verification](processors/m68k/README.md).
- [`processors/z80/`](processors/z80/README.md) — Z80 interpreter with separate memory and I/O spaces, interrupt modes 0–2 and instruction timing in T-states.
- [`processors/mos/`](processors/mos/) — Ricoh 2A03 CPU for GameCom. Models bus reads and writes, interrupt polling, indexed page crossings and read-modify-write timing. Run `omega build --compare-tests processors/mos/build.omg`.
- [`processors/wdc65816/`](processors/wdc65816/) — W65C816 byte-bus interpreter and [Tier 1 lifter](processors/wdc65816/tier1/lifter.omg) for immutable code, plus [generated Omega blocks](processors/wdc65816/tier2/emitter.omg). The caller supplies storage and timing.
- [`processors/spc700/`](processors/spc700/) — Sony SPC700 instruction core with a separate sound memory bus.
- [`processors/gsu/`](processors/gsu/) — Super FX instruction pipeline, cache, buffered ROM and RAM transfers, and planar pixel engine. See [the processor guide](processors/gsu/README.md).
- [`processors/aica_dsp/`](processors/aica_dsp/) — AICA effect DSP interpreter with parallel fixed-point arithmetic, rotating storage and delayed wave-memory transfers. See the [processor guide](processors/aica_dsp/README.md).
- [`processors/upd96050/`](processors/upd96050/) — NEC µPD96050 fixed-point DSP, parallel transfers, dual accumulators and external data handshake. See [the processor guide](processors/upd96050/README.md).
- [`processors/ssp1601/`](processors/ssp1601/README.md) — Samsung SSP1601 word-addressed DSP with signed multiply-accumulate, two RAM banks and a caller-supplied external bus.
- [`processors/hg51b/`](processors/hg51b/) — Hitachi HG51B 24-bit DSP, program cache, internal RAM and register transfers. See [the processor guide](processors/hg51b/README.md).
- [`processors/sm83/`](processors/sm83/) — Sharp LR35902 SM83 instruction core for Game Boy and Game Boy Color with per-M-cycle bus timing, CB prefix, EI delay, HALT/HALT bug, STOP/CGB speed-switch hook, and prioritized interrupt dispatch. See [the processor guide](processors/sm83/README.md).
- [`processors/x86/`](processors/x86/) — Long-mode interpreter with four-level paging, protected interrupt gates, integer and selected SIMD operations, system registers and port I/O. [OsEmu](https://github.com/CathedralOS/OsEmu) uses this core to run Cathedral's UEFI kernel smoke workload through Ring 3. Unsupported instructions stop at an inspectable RIP.
- [`processors/x86-reset/`](processors/x86-reset/) — Reset-vector execution, 16-bit decoding, a flat 32-bit protected-mode subset and the handoff into the x86-64 core. Uses the same physical bus contract. General firmware coverage is in progress.
- [`processors/powervr2/`](processors/powervr2/README.md) — PowerVR2 tile accelerator, polygon input, object lists and textured triangle parameters in caller-owned video memory.
- [Direct Chi translation](tools/chi-translate/) for x86-64 and VR4300, with a [Linux compiler and native copy verifier](tools/chi-translate/README.md#compile-and-call-the-copy-examples).
- [`tools/tier2_bench/`](tools/tier2_bench/) — End-to-end Tier 0 / Tier 1 / Tier 2 native emission, bit-exact equivalence verification, and MIPS throughput benchmark for ARM7TDMI and PowerPC 750.

Run `omega build --compare-tests processors/x86/build.omg` and
`omega build --compare-tests processors/x86-reset/build.omg` to compare Psi
and native execution of both x86 packages.
