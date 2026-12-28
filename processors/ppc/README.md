# PowerPC 750 (`silicon_ppc`)

Canonical PowerPC 750 family (`Gekko` and `Broadway`) processor cores with BATs, Segment Registers, Hashed Page Table walks, IEEE-754 FPU & Paired Singles, and tiered execution (Tier 0 interpreter, Tier 1 `bdnz`/conditional & MEM1+FPU/PS loop superblocks, and Tier 2 proven-equal Omega source emission). All core library machines declare `reaches none` and operate over a caller-supplied static [`HardwareBus`](../../core/bus.omg).

## Directory Layout

```text
processors/ppc/
  build.omg                  <- Package manifest & test suite registration
  README.md
  gekko_broadway.omg         <- Top-level Gekko/Broadway CPU entry point
  registers.omg              <- Architectural register file & PPC index domains
  decode.omg                 <- Instruction decoder
  mmu.omg                    <- BAT + Segment Register + Hashed Page Table MMU
  fpu.omg                    <- IEEE-754 FPU & Gekko Paired-Singles unit
  lifter.omg                 <- Top-level Tier 1 / Tier 2 lifting & emission facade
  interpreter/               <- Tier 0 execution units
    README.md
    int.omg                  <- Integer ALU, mul/div, rotate/shift, compare, CR ops
    mem.omg                  <- Load/store, lmw/stmw, lswi/stswi, dcbz, lwarx/stwcx., psq_l/psq_st
    system.omg               <- Branches, SPR/MSR/SR, rfi, sc, traps, exception delivery
  tiers/                     <- Tier 1 superblocks & Tier 2 Omega emitters
    README.md
    tier1_alu.omg            <- Tier 1 integer ALU / bdnz loop superblock lifter & executor
    tier1_mem_lifter.omg     <- Tier 1 MEM1 + FPU + Paired-Singles superblock lifter
    tier1_mem_exec.omg       <- Tier 1 MEM1-guarded + SMC-checked superblock executor
    tier2_alu_emitter.omg    <- Tier 2 integer superblock Omega source emitter
    tier2_mem_preamble.omg   <- Tier 2 MEM1/FPU/PS standalone preamble & FP/PS emitter helpers
    tier2_mem_emitter.omg    <- Tier 2 MEM1 + FPU + Paired-Singles superblock Omega emitter
  tests/                     <- Differential & hardware-fidelity test suites
    tests.omg                <- Tier 0 / Tier 1 / SMC / MMU / FPU / PS / Tier 2 ALU tests
    tier2_mem_tests.omg      <- Gekko FPU/PS precision, GQR, lwarx/stwcx., Tier 1/2 MEM1 tests
```

## Entry Points & Module Map

| Module | Tier / Role | Key entry points |
| --- | --- | --- |
| [`gekko_broadway.omg`](gekko_broadway.omg) | Tier 0 Gekko & Broadway execution facade | `create_gekko`, `create_broadway`, `reset_ppc`, `step_ppc`, `run_ppc_cycles` |
| [`registers.omg`](registers.omg) | 32 GPRs, 32 Paired-Single FPRs, CR/XER/LR/CTR/SPRs, BATs, timebase/DEC, and PPC domains (`CrField`, `GqrIndex`, `BatIndex`, `SegmentReg`, `SprgIndex`, `ThrmIndex`, `ByteLane`, `PteSlot`, `ShiftCount32`, `PpcRegU32`) | `PpcCoreState`, `read_gpr`, `write_gpr`, `read_gqr_slot`, `read_segment_reg_slot`, `update_cr0_signed`, `read_spr`, `write_spr` |
| [`decode.omg`](decode.omg) | PowerPC 750 / Gekko / Broadway 32-bit instruction decoder | `decode_ppc`, `PpcOpKind`, `PpcDecodedOp` |
| [`mmu.omg`](mmu.omg) | IBAT/DBAT (including Broadway high BAT4–7), Segment Registers, and Primary/Secondary PTEG hash walk | `translate_address`, `PpcAccessType`, `PpcTranslationResult` |
| [`fpu.omg`](fpu.omg) | IEEE-754 single/double FPU, Gekko `fres`/`frsqrte` ROM precision, and Paired-Singles arithmetic | `exec_fpu_op`, `quantize_psq`, `dequantize_psq` |
| [`lifter.omg`](lifter.omg) | Complete public facade for Tier 1 lifting/execution & Tier 2 Omega emission (downstreams only need `{silicon_ppc}/lifter.omg`) | `PpcLiftResult`, `PpcBlockExecResult`, `PpcMemExecResult`, `PPC_SUB_LOOP_BC`, `lift_ppc_block`, `execute_ppc_superblock`, `lookup_and_execute_ppc_superblock`, `lift_ppc_mem_superblock`, `execute_ppc_mem_superblock`, `emit_ppc_superblock_omega_module`, `emit_ppc_mem_superblock_omega_module` |
| [`interpreter/`](interpreter/README.md) | Tier 0 integer, memory, and branch/system execution units | [`int.omg`](interpreter/int.omg), [`mem.omg`](interpreter/mem.omg), [`system.omg`](interpreter/system.omg) |
| [`tiers/`](tiers/README.md) | Tier 1 superblock lifters/executors and Tier 2 Omega source emitters | [`tier1_alu.omg`](tiers/tier1_alu.omg), [`tier1_mem_lifter.omg`](tiers/tier1_mem_lifter.omg), [`tier1_mem_exec.omg`](tiers/tier1_mem_exec.omg), [`tier2_alu_emitter.omg`](tiers/tier2_alu_emitter.omg), [`tier2_mem_emitter.omg`](tiers/tier2_mem_emitter.omg) |
| [`tests/`](tests/tests.omg) | Differential Tier 0 / Tier 1 / Tier 2 & hardware-fidelity suites | `SiliconPpcTests::run`, `SiliconPpcTier2MemTests::run` |

## Execution Tiers

- **Tier 0**: Exact Gekko/Broadway big-endian interpreter ([`gekko_broadway.omg`](gekko_broadway.omg) + [`interpreter/`](interpreter/README.md)) with DSI/ISI/double-fault detection, quantized Paired Singles (`psq_l`/`psq_st`), and retail SPR coverage.
- **Tier 1**: SMC-guarded `MicroOpBlockCache` basic blocks, counted `bdnz` / conditional backward-loop superblocks (`execute_ppc_superblock`), and MEM1-guarded memory + FPU + Paired-Singles superblocks (`execute_ppc_mem_superblock`).
- **Tier 2**: `emit_ppc_superblock_omega_module` and `emit_ppc_mem_superblock_omega_module` emit zero-dependency, `reaches none` Omega modules containing `PpcTier2State`, specialized loop checks, explicit MEM1 slice bounds + SMC write traps, batched cycle/timebase/DEC commit on exit, and a reusable `execute_superblock` entry point.

## Verification & Benchmark

```
omega build --compare-tests processors/ppc/build.omg
```

See [`tools/tier2_bench/`](../../tools/tier2_bench/README.md) for end-to-end native compilation, bit-exact equivalence verification, and MIPS benchmarking across Tier 0, Tier 1, and Tier 2.
