# MIPS execution

For scheduled VR4300 execution, [window.run](vr4300/window.omg) attempts
a Tier 1 burst. Use `window.step` with the full bus on fallback. See
[grant accounting](../../execution/README.md#grant-accounting) for
delay slots, watchpoints and timer boundaries.

For a trusted register-only Chi entry inside a Tier 1 block, follow
the [VR4300 frame contract](vr4300/README.md#calling-a-register-only-chi-entry).
The active burst owns validation and clock accounting.

For an installed VR4300 Tier 2 pack, try [dispatch.run](vr4300/dispatch.omg)
before Tier 1. Follow the shared [slot lifetime rules](../../execution/README.md#installed-blocks).
Pair an immutable lifted block and its pack index with the exact export
that was built from them. Pass `selected` to invoke a build-selected
`Vr4300Tier2Pack`. The no-op pack declines with zero steps.

Only the installed index can chain to itself. Entry requires kernel KSEG0,
a current RDRAM page generation and exact instruction words including
any delay slot. Cached execution requires resident I-cache words. A
pending branch, read watch or imminent Count/Compare boundary can force
fallback. Keep the 2,048-page tracker current for external writes. The
adapter propagates pack dirty bits, advances Count and cycles, and revokes
the binding on a self-modifying exit. The pack writes state in place.
Treat a hardware fault from an invalid result as terminal for this run.
The [generated pack verifier](../../tools/vr4300-translate/) exercises
this path against Tier 1 and checks a stale delay instruction.

## R3000A interpreter

Start at [step_r3000a_fast](r3000a.omg) for interrupts, fetch, cache refill
and writeback. [Dispatch](r3000/interpreter/dispatch.omg) reads the operands
and handles branch targets and link registers. Follow the opcode to
[integer and HI/LO operations](r3000/interpreter/integer.omg),
[COP0 and COP2](r3000/interpreter/coprocessors.omg) or
[memory transfers](r3000/interpreter/memory.omg). The memory path handles
cache isolation and forwards pending loads to LWL and LWR.

Each handler returns [instruction effects](r3000/interpreter/outcome.omg).
Return to `run_instruction` in the driver to trace the previous load's
writeback, same-register cancellation, exception state and cycle accounting.

## R3000A cached blocks

For the general micro-op cache, start at [r3000/lifter.omg](r3000/lifter.omg).
Follow [block lowering](r3000/tier1/lower.omg) into [one block](r3000/tier1/execute.omg)
or [chained execution](r3000/tier1/chain.omg). Both use the same
[operation tags and results](r3000/tier1/ops.omg), [integer helpers](r3000/tier1/integer.omg)
and [byte accessors](r3000/tier1/memory.omg). Check each executor for its address
mapping and bailout rules.

For the compact cache, start at [fast_chain.omg](fast_chain.omg). On a miss, follow
[block scanning](fast_chain/lift.omg) into [instruction packing](fast_chain/packed.omg).
The scanner keeps branches with their delay slots and checks whether a loop
can skip ahead. The driver commits to the cache only after checking capacity.
Follow `execute_mips_fast_chain` for grant accounting and fallback.
Compare the guest PC, pending load and branch delay slot at the same cycle.

| Symptom | Follow |
| --- | --- |
| Wrong next block | Start at `dispatch_pc` in the driver. Check the [slot and generation](fast_chain/state.omg) before following the [hot block](fast_chain/block.omg). Its exit code selects completion, a slow operation, a cache miss or a mid-block return. |
| Wrong result on a tight loop | Compare [ALU self loops](fast_chain/alu.omg) with [poll skipping](fast_chain/polls.omg). The latter can depend on exact register and write-log restoration. |
| Incorrect read or wait count | Check [memory classification and snapshot deadlines](fast_chain/memory.omg), then `step_slow_op` in the driver. |
| Coprocessor or arithmetic fallback | Inspect [cold operations](fast_chain/cold.omg). The driver commits the resulting branch, delay and cycle state. |

## Promoting a VR4300 cluster

Use the [generated code map](tiers/README.md) to trace an Omega provider
or Chi binary from the selected PCs to the emitted operations.

1. Call `begin_profile` on the warmed Tier 1 cache at a board-defined
   boundary such as the first completed frame. This clears per-block
   hits and preserves cached code, generation checks and lifetime totals.
   Run the interval of interest. Use `extract_hot_vr4300_tier1_pcs` to
   select up to 256 distinct aligned KSEG0 PCs in one cache scan. A
   higher hit count times block length ranks first. Equal scores keep
   slot order. This score estimates activity. A visit can stop early,
   and repeated device polls can credit several entries. Measure retired
   steps separately for coverage. Pass the occupied slice and a frozen RDRAM
   snapshot to [promotion.select](vr4300/promotion.omg). It takes the
   first seed with a connected group of two to eight same-page integer
   blocks. It skips branch-and-NOP roots, FPU operations including FP
   memory, padding and self loops. For memory trials, `select_memory`
   requires a memory instruction in the root. A zero count means stay in Tier 1.
2. Pass that snapshot and the selected PC prefix in the same order to
   `emit_vr4300_fused_pack_source`. Keep the immutable cluster and its
   unique image ID with that exact export. Never regenerate descriptors
   from unrelated live RAM or attach a different pack to an existing ID.
3. At a resident member PC, call `dispatch.install_region` and keep the
   returned ticket. One binding covers the entire 4 KiB page. On each
   `run_region` call the adapter checks the page generation and mode,
   then enables only slots whose live instruction words still match.
   A stale successor cannot execute. A valid prefix can still commit.
   Observe the stop and debit every reported step before resuming.
4. A profiled build can use `run_vr4300_tier1_until` with the hot root
   as its third constant parameter. It yields on returning to that PC
   at dispatch or by a taken branch inside a lifted block. It permits
   initial progress at the root when the pack declines. The regular
   `run_vr4300_tier1_burst` disables this check with a zero entry.

Regenerate both the fused pack and runtime together. Region flag bit 40
enables stricter guards for integer loads and stores. The generated
helpers admit aligned, in-bounds KSEG0 RAM accesses. Cached accesses can
hit or fill a clean line. Dirty replacement, an active LL reservation
on a store, MI repeat on a store, writes into translated code and
unsupported mappings exit before the offending access. A delay-slot
exit preserves the pending target and branch EPC. For an executable
check see the [generated provider verifier](../../tools/vr4300-translate/README.md).

## Measured clusters

For each candidate from `select` or `select_memory`, save its first PC,
`promotion.signature` and board image ID (the trial's `space`). In a
training build call `promotion.observe` after every `run_region` attempt,
including misses. Supply the per-call change in `region.dispatches` and
the returned report. A partial final block earns no continuation. A
fallback, watchpoint, hardware fault or refused in-cluster handoff counts
as a guard exit. Keep timing runs free of this bookkeeping.

Use Tier 1 as the baseline for [matched replay timing](../../execution/ranking.md).
Pass the frozen RDRAM, image ID and up to 128 trials to
`promotion.select_measured`. It re-lifts each competing root to check the
ordered cluster signature. The highest positive score wins, with earlier
trials breaking ties. A zero count leaves Tier 1 in charge. Use the same
installation and live guards as above.

Choose the processor first. [R3000A](r3000a.omg) uses [MIPS I registers](registers.omg), [decode](r3000/decode.omg), [COP2 GTE silicon](gte.omg) (`gte/{state,arithmetic,transform}.omg`), and [Chi frame adapter](r3000/chi_frame.omg). [VR4300](vr4300.omg) uses [MIPS III registers](vr4300_registers.omg), [decode](vr4300_decode.omg), [translation](vr4300/vr4300_mmu.omg) and [COP1](vr4300/vr4300_fpu.omg). The [R5900](../r5900/r5900.omg) also consumes MIPS III helpers.

From `step_vr4300` follow the fetch through [virtual memory](vr4300/access.omg) and back to `dispatch_decoded`. [Branch and overflow handling](vr4300/branches.omg) and [coprocessors](vr4300/coprocessors.omg) share [exception and Count/Compare state](vr4300/exceptions.omg). The [R3000A fast chain](fast_chain.omg) is separate, consuming generic board-supplied `FastMmioSnapshot` entries and optional `FastWatchTrap` descriptors with zero console-specific addresses in `Silicon`. Its [COP0](cop0.omg) and [COP2](cop2.omg) interfaces are also used directly by boards.

For cached execution start at the [R3000A lifter](r3000/lifter.omg) or the [VR4300 block driver](vr4300_lifter.omg). Follow [VR4300 Tier 1](vr4300/README.md#tier-1-blocks) for lookup, instruction fetch, operation execution and delay slots.

## R3000A Tier 2 source generation

Start at [tier2_emitter.omg](tier2_emitter.omg) for the public API used by the console host and [pack generator](tier2_pack.omg). Keep the emitted ABI in sync with [Tier 2 tests](tests/tier2_tests.omg).

1. [Profiling](tier2/profile.omg) counts entry PCs. [Lifting](tier2/lift.omg) collects instructions and their delay slots into a [bounded block](tier2/block.omg).
2. The emitter checks the block length and selects a [linear block](tier2/emit/linear.omg) or [backward loop](tier2/emit/loops.omg). Both start with the [RAM and helper declarations](tier2/emit/preamble.omg).
3. Follow [operations](tier2/emit/operations.omg) for instruction order, [operands](tier2/emit/operands.omg) for register expressions, and [memory](tier2/emit/memory.omg) for load waits and store logging. The [rollback code](tier2/emit/rollback.omg) preserves the registers a block can change.

### Direct-chained packs

Start at [tier2_chain.omg](tier2_chain.omg). Cluster discovery queues loop
heads, branch targets and fallthroughs before filling gaps with uncovered
sample PCs. The same slot limit bounds discovery and pack emission.

- [Runtime](tier2/chain/runtime.omg) writes shared memory helpers and selects standalone state or provider aliases.
- [Single blocks](tier2/chain/block.omg) choose a linear or loop body. [Fused packs](tier2/chain/pack.omg) resolve local targets and write the entry points.
- Both use [range emission](tier2/chain/range.omg) to track delayed loads, wait cycles and possible exits. Follow [instruction dispatch](tier2/chain/instruction.omg) to [memory operations](tier2/chain/memory.omg) and shared [register and bail expressions](tier2/chain/expressions.omg).

Run `omega build --offline --compare-tests processors/mips/build.omg` from Silicon. Check [interpreter and tier comparisons](tests/vr4300_tests.omg) before changing the packed instruction layout.

## Repeated word polls

A board that guarantees a side-effect-free MMIO read until its next
device synchronization can call [repeat_word_poll](vr4300_lifter.omg)
after a bus step. Pass the physical word address, current value, effective
wait cycles and remaining instruction budget. The guarantee must cover
the entire budget. Recheck interrupts, watchpoints and board stop
conditions first. An ordinary bus step is still required for any read
that can fault, clear a latch or vary with the cycle inside the grant.

The helper starts at a taken BEQ or BNE back to the preceding uncached
LW, with a NOP in the delay slot. It checks the live I-cache words,
effective address, current destination value, branch condition and
timer. Each full trip retires three instructions and costs the read
wait plus five cycles at two cycles per instruction. Add the returned
step count to the board's progress. A zero return leaves state unchanged.
No sample survives the call. Use normal dispatch for the remainder,
including a split delay slot. Keep this path disabled when tracing every
access or checking for a promoted entry on each block.

`repeat_masked_poll` uses the same board contract. It starts immediately
after a completed LW and recognizes this repeated sequence.

1. ANDI masks the loaded register in place. BNE tests it against zero
   and takes the backward edge with a literal NOP delay slot.
2. Zero or more NOPs precede LUI and LW. Both instructions use the
   same register as the mask. The reconstructed uncached address and
   sign-extended sample must match the board grant.
3. The next LW restores the full value, including any bits discarded by
   ANDI. Execution resumes at the mask. For a loop of `n` instructions
   charge `2 * n + wait_cycles - 1` cycles per complete trip.

Require current cached KSEG0 code on one page and a positive hit at
every block, including the handoff to the bus. The path holds at most
ten visits and 64 instructions per trip. The board must keep the
**whole word** stable, even if the tested bit cannot change. Decline a
sample whose busy, interrupt or counter bits can change during a grant.

A board that owns the L1 and block cache exclusively during a run can
start with a zeroed `MaskedPollPath` and pass it to
`repeat_masked_poll_cached`. The path saves only the block slots to
credit. The same PC, instruction-cache generation and lift count allow
reuse of the padding and block checks. Line replacement or invalidation
changes the generation. Publishing a block increments the lift count.
Both counters must remain unique during the run. Discard the path before
resetting, replacing or directly editing either cache, restoring a
snapshot or returning control to a caller that can do so.

The board still supplies a fresh word and grant each time. The CPU
rechecks the mask, load, branch, privilege, interrupt and timer guards
and accounts for every block visit. Call `repeat_masked_poll` to rescan
on every grant without retaining a path.

## Cached byte copies

At an LBU in a validated Tier 1 block, including the first trip,
[byte_copy.omg](vr4300/byte_copy.omg) recognizes
`LBU tmp,0(src)`, `ADDIU src,src,1`, `SB tmp,0(dst)`,
`ADDIU count,count,-1`, `BNE count,zero,loop` and
`ADDIU dst,dst,1` in the delay slot. The four registers must be
distinct and nonzero. The count must be positive and fit signed
32-bit arithmetic. This path runs only with cached KSEG0 enabled,
no active read watches and both full lines resident over RAM.

Stop before the first line crossing or an incomplete six-instruction
budget. Stores update the dirty D-cache word in forward order so
overlapping copies see each newly written byte. Misses, writebacks,
uncached references and a promoted loop head use ordinary dispatch.

`repeat_copy` returns `Progress`. The step count includes the delay
slot of every completed trip. When `finished` is true, the last
branch fell through. Continue six instructions past the LBU, subject
to the same promoted-entry check and timer limit as an ordinary
branch. Otherwise retry at the LBU with the remaining budget. A zero
step count leaves the attempt to the ordinary load path. Neither
the cache layout nor the checkpoint format changes.
