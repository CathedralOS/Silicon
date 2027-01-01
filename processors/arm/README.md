# ARM (`silicon_arm`)

An ARMv3 (`ARM7DI`) Tier 0 profile and canonical ARMv4T (`ARM7TDMI`) and ARMv5TEJ (`ARM926EJ-S` + CP15 MMU) processor cores with tiered execution (Tier 0 interpreter, Tier 1 superblock lifter, and Tier 2 proven-equal Omega source emitter). All core library machines declare `reaches none` and operate over a caller-supplied static [`HardwareBus`](../../core/bus.omg).

## Follow an instruction

1. Start with the board's [ARM7DI](arm7di.omg), [ARM7TDMI](arm7tdmi.omg) or [ARM926EJ-S](arm926ejs.omg) entry. [The executor](executor.omg) checks conditions and selects an execution path.
2. Follow [arithmetic](execute/exec_alu.omg), [memory transfers](execute/exec_mem.omg) or [Thumb](exec_thumb.omg). Register banking and the program counter rules live in [registers](registers.omg).
3. For cached execution start at [the lifter](lifter.omg). The direct [ARM32](arm32_superblock.omg) and [Thumb](thumb_superblock.omg) paths share the register domains in [core](../../core/domains.omg).

## Entry Points & Module Map

| Module | Tier / Role | Key entry points |
| --- | --- | --- |
| [`arm7di.omg`](arm7di.omg), [`armv3.omg`](execute/armv3.omg) | Tier 0 ARMv3 in 32-bit configuration | `create_arm7di`, `reset_arm7di`, `step_arm7di` |
| [`arm7tdmi.omg`](arm7tdmi.omg) | Tier 0 ARMv4T core | `create_arm7tdmi`, `step_arm7tdmi`, `run_arm7tdmi_cycles` |
| [`arm926ejs.omg`](arm926ejs.omg) | Tier 0 ARMv5TEJ + CP15 MMU core | `create_arm926ejs`, `step_arm926`, `run_arm926_cycles` |
| [`registers.omg`](registers.omg) | Architectural state, CPSR/SPSR banking, condition & NZCV flag helpers | `ArmCoreState`, `evaluate_condition`, `set_add_flags`, `set_sub_flags` |
| [`decode.omg`](decode.omg), [`shifter.omg`](shifter.omg) | ARM32 / Thumb16 decoders and exact barrel shifter (LSL/LSR/ASR/ROR/RRX) | `decode_arm32`, `decode_thumb16`, `shift_immediate`, `shift_register` |
| [`executor.omg`](executor.omg), [`exec_alu.omg`](execute/exec_alu.omg), [`exec_mem.omg`](execute/exec_mem.omg), [`exec_thumb.omg`](exec_thumb.omg), [`cp15_mmu.omg`](cp15_mmu.omg) | Tier 0 instruction dispatch, ALU/multiply, load/store/SWP/LDM/STM, Thumb16, and L1/L2 page-table walk | `execute_arm32_instruction`, `execute_thumb16_instruction`, `translate_arm926_address` |
| [`lifter.omg`](lifter.omg) | Public facade for Tier 1 lifting & Tier 2 emission | Re-exports `blocks/tier1_lifter.omg`, `blocks/tier2_emitter.omg`, `tier2_mem_emitter.omg`, `tier2_provider.omg` |
| [`tier1_lifter.omg`](blocks/tier1_lifter.omg) | Tier 1 basic-block & counted-loop superblock lifter + SMC-guarded executor | `lift_arm32_block`, `lift_arm32_superblock`, `lift_thumb16_superblock`, `lookup_and_execute_arm_superblock`, `checksum_arm_core_state` |
| [`thumb_superblock.omg`](thumb_superblock.omg) | Memory-aware packed-`u64` Thumb16 superblock cache & direct-bus executor | `ThumbBlockCache`, `lookup_and_execute_thumb_fast_block`, `execute_thumb_fast_block` |
| [`tier2_emitter.omg`](blocks/tier2_emitter.omg) | Tier 2 proven-equal ARM32 ALU Omega source & zero-dependency superblock module emitter (uses `{silicon_execution}/source_writer.omg`) | `emit_omega_block_source`, `emit_standalone_omega_module`, `emit_arm_superblock_omega_module` |
| [`tier2_provider.omg`](tier2_provider.omg) | `Provider<R>`-shaped Tier 2 boundary trait, POD bus/waitstate/outcome types & `NoOp` provider | `ArmTier2BlockProvider`, `NoOpArmTier2BlockProvider`, `ArmTier2FastBus`, `ArmTier2BusMeta`, `ArmTier2WaitProfile`, `ArmTier2Outcome`, `gba_waitcnt_profile` |
| [`tier2_mem_preamble.omg`](tier2_mem_preamble.omg), [`tier2_mem_emitter.omg`](tier2_mem_emitter.omg) | Retail GBA Thumb16 (Formats 1–18) + ARM32 + fast-RAM (EWRAM/IWRAM/ROM) Tier 2 superblock & multi-block provider emitter | `emit_thumb16_mem_superblock_module`, `emit_arm32_mem_superblock_module`, `emit_arm_mem_superblock_from_bytes`, `emit_arm_tier2_provider_module` |
| [`tier2_memory/lift.omg`](tier2_memory/lift.omg) | Build and finalize blocks with [instruction lowering](tier2_memory/lower.omg) and the [shared operation format](tier2_memory/operations.omg) | `lift_thumb16_slice`, `lift_arm32_slice`, `lift_from_bytes` |
| [`tier2_memory/block.omg`](tier2_memory/block.omg) | Write step and loop control flow. Follow [inline ALU operations](tier2_memory/alu.omg), [memory transfers](tier2_memory/transfers.omg) and [shared expressions](tier2_memory/expressions.omg) | `emit_lifted_block_machine` |
| [`tests.omg`](tests/tests.omg) | Differential Tier 0 / Tier 1 / SMC / MMU / Tier 2 & provider verification suite | `SiliconArmTests::run`, `SiliconArmTier2MockTests::run` |

## ARM7DI profile

Use `create_arm7di(console_index, fault_policy)` and call `step_arm7di::<Board, DeviceBus>(@mutable cpu, @mutable board, lines)` once per instruction or exception entry. Supply a little-endian physical bus. Advance device clocks by the change in `cpu.total_cycles`, which includes bus wait states. Save the complete `ArmCoreState` alongside the board and its interrupt and timing state. `reset_arm7di` preserves console identity and fault policy, selects supervisor mode with IRQ and FIQ masked, and starts at address zero. Registers with unspecified power-on contents start at zero for reproducibility.

The profile follows the [ARM7DI data sheet, ARM DDI 0027D](https://www.mi.fu-berlin.de/inf/groups/ag-tech/projects/ScatterWeb/moduleComponents/ARM7_DDI0027D_7di_ds.pdf), sections 3 and 4. It shares the ARM32 ALU, branch, transfer and banked exception paths. Condition checks precede instruction restrictions. Unsupported later encodings, including BX, long multiply, halfword and signed transfers, take the undefined vector. Figure 18 documents MSR field 8 for flags and 9 for register writes to the whole PSR. Reserved bits are masked. The multiplier uses the unsigned Rs ranges in section 4.6.3 for both MUL and MLA. MUL with Rd equal to Rm returns zero. Flag-setting multiplies preserve C as a deterministic choice for the unspecified carry result.

Use the Tier 0 entry point only. ARM and Thumb block lifting requests for this profile return interpreter fallback. CP15, Thumb, 26-bit operation and external coprocessors are outside this profile. An invalid restored mode, a multiply using R15, or an indeterminate MLA destination overlap stops with `GuestHardwareCrash`. The shared functional bus models SWP as a read and write in one step. Use `HaltOnAnyBusFault` to stop on unimplemented addresses. Other policies can accept recoverable open-bus values. External abort pins, pin-level bus timing, exact pipeline prefetch, and every unpredictable operand case remain unverified.

[`tests_di.omg`](tests/tests_di.omg) checks hand-encoded instructions, cycle boundaries, bus effects, interrupt priority, state restoration and profile gates against the published specification. These are synthetic vectors. No ARM7DI hardware trace suite was available.

## Execution Tiers

- **Tier 0**: Exact ARM7TDMI / ARM926EJ-S cycle-stepped interpreter handling exceptions, banked modes, Thumb interworking, and CP15 MMU faults.
- **Tier 1**: SMC-guarded `MicroOpBlockCache` basic blocks and intra-block backward-loop superblocks (`execute_arm_superblock`) bounded by `(cycle_budget, max_iterations)`.
- **Tier 2**: `emit_arm_superblock_omega_module` emits a zero-dependency, `reaches none` Omega module containing `ArmTier2State`, inline flag/shifter helpers, a tight native tail-recursive loop (`terminates by budget`), and reusable `execute_superblock(cpu, budget)` entry point.

## Verification & Benchmark

```
omega build --compare-tests processors/arm/build.omg
```

See [`tools/tier2_bench/`](../../tools/tier2_bench/README.md) for end-to-end native compilation, bit-exact equivalence verification, and MIPS benchmarking across Tier 0, Tier 1, and Tier 2.
