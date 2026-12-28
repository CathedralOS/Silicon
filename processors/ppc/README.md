# PowerPC 750 (`silicon_ppc`)

Canonical PowerPC 750 family (`Gekko` and `Broadway`) processor cores with BATs, Segment Registers, Hashed Page Table walks, IEEE-754 FPU & Paired Singles, and tiered execution (Tier 0 interpreter, Tier 1 `bdnz`/conditional loop superblocks, and Tier 2 proven-equal Omega source emission). All core library machines declare `reaches none` and operate over a caller-supplied static [`HardwareBus`](../../core/bus.omg).

## Entry Points & Module Map

| Module | Tier / Role | Key entry points |
| --- | --- | --- |
| [`gekko_broadway.omg`](gekko_broadway.omg) | Tier 0 Gekko & Broadway execution facade | `create_gekko`, `create_broadway`, `reset_ppc`, `step_ppc`, `run_ppc_cycles` |
| [`registers.omg`](registers.omg) | 32 GPRs, 32 Paired-Single FPRs, CR/XER/LR/CTR/SPRs, BATs, timebase/DEC | `PpcCoreState`, `read_gpr`, `write_gpr`, `update_cr0_signed`, `read_spr`, `write_spr` |
| [`mmu.omg`](mmu.omg) | IBAT/DBAT (including Broadway high BAT4–7), Segment Registers, and Primary/Secondary PTEG hash walk | `translate_address` |
| [`decode.omg`](decode.omg), [`exec_int.omg`](exec_int.omg), [`exec_mem.omg`](exec_mem.omg), [`exec_system.omg`](exec_system.omg), [`fpu.omg`](fpu.omg) | Tier 0 decoder, integer ALU/rotate/shift, load/store/`lswi`/`dcbz`/`lwarx`, branch/system/exception, and FPU/Paired-Singles | `decode_ppc`, `raise_ppc_exception_with_dsisr` |
| [`lifter.omg`](lifter.omg) | Public facade for Tier 1 lifting & Tier 2 emission | Re-exports `tier1_lifter.omg` and `tier2_emitter.omg` |
| [`tier1_lifter.omg`](tier1_lifter.omg) | Tier 1 basic-block & `bdnz`/`addic.` loop superblock lifter + SMC-guarded executor | `lift_ppc_block`, `execute_ppc_superblock`, `lookup_and_execute_ppc_superblock`, `checksum_ppc_core_state` |
| [`tier2_emitter.omg`](tier2_emitter.omg) | Tier 2 proven-equal Omega source & zero-dependency superblock module emitter (uses `{silicon_execution}/source_writer.omg`) | `emit_ppc_omega_block_source`, `emit_ppc_standalone_omega_module`, `emit_ppc_superblock_omega_module` |
| [`tests.omg`](tests.omg) | Differential Tier 0 / Tier 1 / SMC / MMU / FPU / Paired-Singles / Tier 2 test suite | `SiliconPpcTests::run` |

## Execution Tiers

- **Tier 0**: Exact Gekko/Broadway big-endian interpreter with DSI/ISI/double-fault detection, quantized Paired Singles (`psq_l`/`psq_st`), and retail SPR coverage.
- **Tier 1**: SMC-guarded `MicroOpBlockCache` basic blocks and counted `bdnz` / conditional backward-loop superblocks (`execute_ppc_superblock`).
- **Tier 2**: `emit_ppc_superblock_omega_module` emits a zero-dependency, `reaches none` Omega module containing `PpcTier2State`, specialized `bdnz`/`bdz`/`bne`/`beq` checks, a tight native tail-recursive loop (`terminates by budget`), batched cycle/timebase/DEC commit on exit, and a reusable `execute_superblock(cpu, budget)` entry point.

## Verification & Benchmark

```
omega build --compare-tests processors/ppc/build.omg
```

See [`tools/tier2_bench/`](../../tools/tier2_bench/README.md) for end-to-end native compilation, bit-exact equivalence verification, and MIPS benchmarking across Tier 0, Tier 1, and Tier 2.
