# ARM (`silicon_arm`)

Canonical ARMv4T (`ARM7TDMI`) and ARMv5TEJ (`ARM926EJ-S` + CP15 MMU) processor cores with tiered execution (Tier 0 interpreter, Tier 1 superblock lifter, and Tier 2 proven-equal Omega source emitter). All core library machines declare `reaches none` and operate over a caller-supplied static [`HardwareBus`](../../core/bus.omg).

## Entry Points & Module Map

| Module | Tier / Role | Key entry points |
| --- | --- | --- |
| [`arm7tdmi.omg`](arm7tdmi.omg) | Tier 0 ARMv4T core | `create_arm7tdmi`, `step_arm7tdmi`, `run_arm7tdmi_cycles` |
| [`arm926ejs.omg`](arm926ejs.omg) | Tier 0 ARMv5TEJ + CP15 MMU core | `create_arm926ejs`, `step_arm926`, `run_arm926_cycles` |
| [`registers.omg`](registers.omg) | Architectural state, CPSR/SPSR banking, condition & NZCV flag helpers | `ArmCoreState`, `evaluate_condition`, `set_add_flags`, `set_sub_flags` |
| [`decode.omg`](decode.omg), [`shifter.omg`](shifter.omg) | ARM32 / Thumb16 decoders and exact barrel shifter (LSL/LSR/ASR/ROR/RRX) | `decode_arm32`, `decode_thumb16`, `shift_immediate`, `shift_register` |
| [`executor.omg`](executor.omg), [`exec_alu.omg`](exec_alu.omg), [`exec_mem.omg`](exec_mem.omg), [`exec_thumb.omg`](exec_thumb.omg), [`cp15_mmu.omg`](cp15_mmu.omg) | Tier 0 instruction dispatch, ALU/multiply, load/store/SWP/LDM/STM, Thumb16, and L1/L2 page-table walk | `execute_arm32_instruction`, `execute_thumb16_instruction`, `translate_arm926_address` |
| [`lifter.omg`](lifter.omg) | Public facade for Tier 1 lifting & Tier 2 emission | Re-exports `tier1_lifter.omg` and `tier2_emitter.omg` |
| [`tier1_lifter.omg`](tier1_lifter.omg) | Tier 1 basic-block & counted-loop superblock lifter + SMC-guarded executor | `lift_arm32_block`, `lift_arm32_superblock`, `lift_thumb16_superblock`, `lookup_and_execute_arm_superblock`, `checksum_arm_core_state` |
| [`thumb_superblock.omg`](thumb_superblock.omg) | Memory-aware packed-`u64` Thumb16 superblock cache & direct-bus executor | `ThumbBlockCache`, `lookup_and_execute_thumb_fast_block`, `execute_thumb_fast_block` |
| [`tier2_emitter.omg`](tier2_emitter.omg) | Tier 2 proven-equal Omega source & zero-dependency superblock module emitter (uses `{silicon_execution}/source_writer.omg`) | `emit_omega_block_source`, `emit_standalone_omega_module`, `emit_arm_superblock_omega_module` |
| [`tests.omg`](tests.omg) | Differential Tier 0 / Tier 1 / SMC / MMU / Tier 2 verification suite | `SiliconArmTests::run` |

## Execution Tiers

- **Tier 0**: Exact ARM7TDMI / ARM926EJ-S cycle-stepped interpreter handling exceptions, banked modes, Thumb interworking, and CP15 MMU faults.
- **Tier 1**: SMC-guarded `MicroOpBlockCache` basic blocks and intra-block backward-loop superblocks (`execute_arm_superblock`) bounded by `(cycle_budget, max_iterations)`.
- **Tier 2**: `emit_arm_superblock_omega_module` emits a zero-dependency, `reaches none` Omega module containing `ArmTier2State`, inline flag/shifter helpers, a tight native tail-recursive loop (`terminates by budget`), and reusable `execute_superblock(cpu, budget)` entry point.

## Verification & Benchmark

```
omega build --compare-tests processors/arm/build.omg
```

See [`tools/tier2_bench/`](../../tools/tier2_bench/README.md) for end-to-end native compilation, bit-exact equivalence verification, and MIPS benchmarking across Tier 0, Tier 1, and Tier 2.
