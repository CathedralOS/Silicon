# Execution (`silicon_execution`)

ISA-agnostic execution infrastructure shared across Silicon processor packages. Every library module declares `reaches none` with statically verified array bounds and termination proofs.

## Modules

| Module | Responsibility | Key entry points |
| --- | --- | --- |
| [window.omg](window.omg) | Bounded execution shared by the x86-64 and VR4300 schedulers. See [grant accounting](#grant-accounting). | `Grant`, `Report`, `limit`, `consume` |
| [dispatch.omg](dispatch.omg) | Shared identity and lifetime of a translated block. See [installed blocks](#installed-blocks). | `Binding`, `install`, `current`, `invalidate_write`, `invalidate` |
| [chi_series.omg](chi_series.omg) | Run [dependent reads](../tools/chi-translate/README.md#dependent-ram-reads) on private registers under one grant with optional x86 guards for [fallthrough](../tools/chi-translate/README.md#guarding-an-x86-fallthrough) or [forward jumps](../tools/chi-translate/README.md#following-a-taken-forward-branch), optionally ending with [one RAM write](../tools/chi-translate/README.md#one-write-after-dependent-reads). | `Plan`, `Slot`, `Run`, `install`, `install_store`, `begin`, `stage`, `accept`, `publish`, `publish_store` |
| [chi_frame.omg](chi_frame.omg) | Stage register inputs and check the [overflow guard](../tools/chi-translate/README.md#checked-vr4300-arithmetic) and outputs for a [compiled Chi block](../tools/chi-translate/README.md#returning-all-outputs). For a [copy](../tools/chi-translate/README.md#one-deferred-copy) or [computed store](../tools/chi-translate/README.md#one-computed-store), commit the exact RAM write before publishing registers. | `Layout`, `Sample`, `Control`, `valid`, `address`, `stage`, `reads_flags`, `stage_control`, `commit`, `CopyDestination`, `commit_copy`, `commit_store` |
| [hot_slots.omg](hot_slots.omg) | Bounded weighted Space-Saving profile for selecting native entries. Keep the ISA payload in the corresponding slot and freeze both before compilation. | `Profile`, `record`, `find` |
| [region_rank.omg](region_rank.omg) | Rank measured replay savings for whole x86-64 pairs and VR4300 clusters. See [the trial protocol](ranking.md). | `Trial`, `Counters`, `record`, `score` |
| [`micro_tlb.omg`](micro_tlb.omg) | Direct-mapped software Micro-TLB with RAM/ROM fast-hit permissions and watchpoint/page/global invalidation (no host signal handlers). | `create_micro_tlb`, `lookup_micro_tlb`, `insert_micro_tlb`, `invalidate_page`, `invalidate_all` |
| [`code_generation.omg`](code_generation.omg) | Executable-page self-modifying code (SMC) generation tracker guaranteeing O(1) stale-block rejection. | `create_code_page_tracker`, `mark_page_compiled`, `retain_compiled_page`, `record_code_write`, `is_generation_current` |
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

## Installed blocks

See [profile-guided chaining measurements](chaining.md) for the Alpine
and N64 console trials, including the unmodified consumer baselines.

The board can try a trusted compiled block before the ordinary window.
Use the [x86-64](../processors/x86-translate/dispatch.omg) or
[VR4300](../processors/mips/vr4300/dispatch.omg) adapter for admission
and invocation. Each owns the ISA checks for a single contiguous code
interval within one 4 KiB page. Both return the same window report.

1. Give each immutable provider image a unique nonzero ID. Keep the
   callable, metadata and code alive together. These bindings register
   existing Omega exports. Compilation, loading and trust remain host
   responsibilities.
2. Start with a zeroed slot. Keep the nonzero ticket returned by the ISA
   installer with that slot. Replacing a block revokes its previous ticket.
   Failure returns zero and preserves the old slot. Serials never wrap.
   Discard saved tickets before reinitializing any slot.
3. Supply the live mapping and the remaining grant on every call. The
   binding checks ISA, image, full guest PC, physical address, address
   space and mode. The adapter checks current code and execution conditions.
   Debit any progress before handling a stop, even on fallback.
4. Route physical writes including DMA to `invalidate_write` on every
   potentially overlapping binding. Maintain the processor's own caches
   and page generations as usual. Serialize writes, replacement and
   execution. Invalidate bindings on restore, reset and unload, then
   release the image once calls have drained. Keep slots out of snapshots.

## Verification

```
omega build --offline --compare-tests execution/build.omg
omega build --offline --compare-tests processors/x86/build.omg
omega build --offline --compare-tests processors/x86-translate/build.omg
omega build --offline --compare-tests processors/mips/build.omg
```

### Installed block measurements

Linux x86-64, Omega `67a11e155d7`, one pinned CPU, eight alternating
batches per mode. Times are medians per process including startup and
excluding compilation. The unchanged OsEmu `1b7e291` reset runner and
Nostalgia `25e83656` N64 harness both matched their pre-dispatch binaries
byte for byte (Silicon `03444c2`). Both integrations below are opt-in.

| Workload | Mode | Launches per batch | ms per launch |
| --- | --- | ---: | ---: |
| x86 cpu64 arithmetic | Interpreter, caches off | 1 | 241.50 |
| x86 cpu64 arithmetic | Direct generated call per body | 10 | 7.90 |
| x86 cpu64 arithmetic | Installed call per body | 4 | 28.25 |
| x86 cpu64 arithmetic | Installed loop including JNZ | 40 | 0.95 |
| N64 branch loop | Original console scheduler | 30 | 7.70 |
| N64 branch loop | Generated pack plus Tier 1 fallback | 30 | 6.57 |

The [x86 verifier](../tools/x86-translate/#optional-timing) uses
524,288 iterations of the OsEmu arithmetic kernel. The per-body
adapter adds overhead relative to direct calls. The final mode gives
the compiled loop one uninterrupted grant including all back edges.
Real board events limit how much work can share one guard.

For the N64 trial, use the branch loop described below. In a private
copy of the console, select the [generated pack](../tools/vr4300-translate/),
prime the instruction line, install slot zero and attempt it at the
existing Tier 1 boundary with both grant fields set to the remaining
budget. Resume ordinary dispatch on a miss. The pack ran 398,502 of
600,000 steps. Both versions checked the final PC, t0 and elapsed cycles.
These synthetic tests measure neither a game nor a full OS boot.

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

### Watching installed code across revalidation

Use `mark_page_compiled` for a block that the first invalidating write
discards. Use `retain_compiled_page` when an installed entry can survive
that write and run again after a byte check. Register every page covered
by the entry. A decoder that proves the entire block, including any
delay slot, lies on one page needs just the entry page.

A retained page reports **every** write through `record_code_write`.
Even a write outside the instruction span changes the generation. The
first write may leave the instructions intact and the next may change
them. On a generation change, check the guest code and instruction
cache again before issuing any retained translation. A board using
`total_invalidations` to cache valid slots must refresh the affected
masks before another dispatch.

Retention belongs to the tracker and survives ordinary registrations
and global invalidations. A global invalidation advances the counter
once per retained page and makes all previous generations stale.
Discard all dependent entries before replacing the tracker. Prefer
ordinary registrations for transient blocks so unrelated future data
writes can skip the extra notifications.
