# Execution (`silicon_execution`)

ISA-agnostic execution infrastructure shared across Silicon processor packages. Every library module declares `reaches none` with statically verified array bounds and termination proofs.

## Modules

| Module | Responsibility | Key entry points |
| --- | --- | --- |
| [window.omg](window.omg) | Bounded execution shared by the x86-64 and VR4300 schedulers. See [grant accounting](#grant-accounting). | `Grant`, `Report`, `limit`, `consume` |
| [hot_slots.omg](hot_slots.omg) | Bounded weighted Space-Saving profile for selecting native entries. Keep the ISA payload in the corresponding slot and freeze both before compilation. | `Profile`, `record`, `find` |
| [`micro_tlb.omg`](micro_tlb.omg) | Direct-mapped software Micro-TLB with RAM/ROM fast-hit permissions and watchpoint/page/global invalidation (no host signal handlers). | `create_micro_tlb`, `lookup_micro_tlb`, `insert_micro_tlb`, `invalidate_page`, `invalidate_all` |
| [`code_generation.omg`](code_generation.omg) | Executable-page self-modifying code (SMC) generation tracker guaranteeing O(1) stale-block rejection. | `create_code_page_tracker`, `mark_page_compiled`, `record_code_write`, `is_generation_current` |
| [`micro_op.omg`](micro_op.omg) | Tier 1 fixed-capacity decoded micro-op buffer and SMC-guarded block cache keyed by `(entry_pc, isa_mode)`. | `create_micro_op_block_cache`, `insert_decoded_block`, `lookup_decoded_block`, `read_block_op`, `flush_block_cache` |
| [`lifter_ir.omg`](lifter_ir.omg) | Tier 2 lifted-region contract (`LiftedRegionProvider`), exit taxonomy, and bit-exact `ArchitecturalChecksum` equivalence verifier. | `make_lifted_region_key`, `compare_tier_equivalence`, `mix_register_digest`, `exit_to_step_disposition` |
| [`profiler.omg`](profiler.omg) | Fixed-capacity, open-addressed hot-block execution profiler shared by ARM7TDMI, VR4300, R3000A, and PowerPC 750 for Tier 2 candidate selection. | `create_hot_block_profiler`, `reset_hot_block_profiler`, `record_block_hit`, `lookup_block_profile`, `select_top_hot_blocks`, `is_backward_branch_target` |
| [`pack.omg`](pack.omg) | Shared Omega library plan and bounded two-pointer dispatch loop. Each generated block returns a successor slot or zero to leave the pack. | `emit_build`, `emit_chain` |
| [`source_writer.omg`](source_writer.omg) | Shared bounds-checked UTF-8 buffer writer used by ARM and PPC Tier 2 Omega source emitters. | `Buffer`, `completed`, `append_byte`, `append_bytes`, `append_hex_u32`, `append_dec_u64`, `append_u32_dec`, `append_hex_u32_literal`, `append_op_var`, `append_gpr_expr`, `buffer_contains`, `reserve_slot`, `patch_slot` |
| [`tests.omg`](tests.omg) | Unit tests for Micro-TLB, SMC tracking, Tier 1 block cache, Tier 2 equivalence contracts, `HotBlockProfiler`, and `source_writer`. | `SiliconExecutionTests::run` |

## Execution Tiers

1. **Tier 0 (Interpreter)** — Cycle-accurate architectural truth owned by each processor package.
2. **Tier 1 (Decoded Micro-Op Superblocks)** — Decoded basic blocks and bounded backward-loop superblocks stored in `MicroOpBlockCache` and guarded by `CodePageTracker`.
3. **Tier 2 (Compiled Omega Superblocks)** — Standalone, zero-dependency, `reaches none` Omega modules emitted with `source_writer.omg` and compiled directly to native machine code by `omega build`, verified bit-exact against Tier 0 via `compare_tier_equivalence`.

## Grant accounting

Use [x86 window.run](../processors/x86/window.omg) or
[VR4300 window.run and window.step](../processors/mips/vr4300/window.omg)
at a board dispatch boundary. The existing entry points remain available.
The adapters wrap one dispatch, with no additional work inside the instruction
loop. They borrow the board's existing storage and retain no host state.

1. Set `Grant.steps` to the remaining work and `Grant.until_event` to the
   number of steps safe before the next board event. Both are relative counts.
   For a grant without a separate event use `0xffff_ffff_ffff_ffffu64` for
   `until_event`. Zero in either field prevents entry. The clock and memory
   checks inside each core remain in force.
2. The adapter returns a `Report` with the full 64-bit entry and resume PCs.
   Pass it to `consume` once. A debit beyond either bound fails without
   changing the grant. Advance the board using its normal synchronization
   rules. The reported cycles already include time charged by the core.
3. Handle a specific stop first, even on the final step. Otherwise an event
   wins a tie with the work limit. Recheck both counters before re-entry.
   `Yield` means the core returned early and needs arbitration. `Fallback`
   requests a different execution path. Never retry a zero-progress result
   without servicing its cause.

| Quantity | x86-64 clocked window | VR4300 |
| --- | --- | --- |
| Steps | Attempts including faults and partial REP iterations | Tier 1 prefix or one full bus step. A rolled-back watchpoint consumes no step. |
| Instructions | Change in `retired` | Change in `instructions_executed`. A dispatched interrupt can consume a step without fetching an instruction. |
| Cycles | One TSC tick per attempt | Elapsed PClocks including stalls, using wrapping counter subtraction |
| ISA detail | `Result.reason` retains the native exit, including port data and page-fault error bits | `Step.disposition` retains the bus result. A vector handled internally is a completed step. Inspect COP0 for Cause, BD, EPC and BadVAddr. |

The board must convert timing constraints to a safe step bound. VR4300 bus
waits and stalls vary, so raw cycle counts cannot be used as step limits.
Tier 1 keeps its Count/Compare horizon and may shorten large requests to
protect its packed counters. A pending delay slot can require a full bus
step. Service a latched watchpoint before either path can resume. The
legacy `GuestHardwareFault` fields retain their original 32-bit layout.
The shared PC fields and x86 fault addresses do not pass through that layout.

## Verification

```
omega build --offline --compare-tests execution/build.omg
omega build --offline --compare-tests processors/x86/build.omg
omega build --offline --compare-tests processors/mips/build.omg
```

### Initial board measurements

On Linux x86-64 with Omega `67a11e155d7`, the unchanged OsEmu `1b7e291`
reset runner and a Nostalgia `25e83656` N64 core harness each produced
byte-identical binaries before and after adding the adapters (Silicon
baseline `c1f6bfa`). Neither board enables the adapters by default.

For a separate integration trial, replace the clocked call in OsEmu
`ram_windows` with `run_nonempty` and the Tier 1 call in Nostalgia
`step_one_inner` with `run`. Give both grant fields the existing remaining
step limit and retain the native scheduler's handling of the result.

| Pinned CPU, median elapsed time | Existing call | Adapter trial |
| --- | ---: | ---: |
| OsEmu `--long`, arithmetic | 25.76 ms | 25.53 ms |
| OsEmu `--long`, memory | 60.95 ms | 60.96 ms |
| OsEmu `--timers`, arithmetic | 24.54 ms | 26.23 ms |
| OsEmu `--timers`, memory | 62.40 ms | 63.15 ms |
| N64 branch loop, 30 process launches | 270 ms | 277.5 ms |

OsEmu numbers pool 25 steady loop samples per row from five
`cpu_bench --long --steady --compare` or `--timers` runs, excluding warmups
and transport controls. Three Alpine checkpoints matched byte for byte
after 50,000,007 steps and again after a 1,000,003-step restart.
The N64 trial alternated eight batches per version, including startup.
Each ran `ADDIU t0,t0,1 / BEQ zero,zero,-2 / NOP` for 600,000 steps and
checked the resume PC, 200,000 increments and 1,200,000 cycles. These
short trials include host noise. Recheck timer overhead and game workloads
before switching defaults.

### Hot entry persistence

[hot_slots.omg](hot_slots.omg) encodes a bounded profile as ordered
16-byte little-endian (key, weight) records. Decode rejects empty,
partial, duplicate, zero-weight and oversized input. The host owns
storage and versioning. The ISA adapter validates keys and reconstructs
instructions from the current image before use.
