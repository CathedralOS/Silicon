# Execution (`silicon_execution`)

ISA-agnostic execution infrastructure shared across Silicon processor packages. Every library module declares `reaches none` with statically verified array bounds and termination proofs.

## Modules

| Module | Responsibility | Key entry points |
| --- | --- | --- |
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

## Verification

```
omega build --compare-tests execution/build.omg
```

### Hot entry persistence

[hot_slots.omg](hot_slots.omg) encodes a bounded profile as ordered
16-byte little-endian (key, weight) records. Decode rejects empty,
partial, duplicate, zero-weight and oversized input. The host owns
storage and versioning. The ISA adapter validates keys and reconstructs
instructions from the current image before use.
