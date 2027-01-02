# MIPS generated code (VR4300 & R3000A)

Start with [promotion](../vr4300/promotion.omg) for a hot VR4300 PC from the
[Tier 1 cache](../vr4300_lifter.omg), or [R3000A Chi binary](#r3000a-chi-binary)
for direct-chained MIPS I clusters. For a mismatch, identify which artifact
the caller requested.

## Retaining installed blocks

Use `retain_vr4300_rdram_span` in the [preamble](vr4300_tier2_preamble.omg)
when a board can reuse a translation after rechecking the guest bytes.
Pass the same PC and word count used by `hash_vr4300_rdram_span`. Both
helpers align the PC to an instruction and cap the length at 48 words.
A span that crosses a 4 KiB boundary watches both pages. A decoder
that stops on a page boundary needs only the first page.

The returned generation belongs to the first page. Watch the tracker’s
`total_invalidations` for changes to either page. Refresh the slot mask
using RDRAM and the guest instruction cache before the next dispatch.
See [page tracking](../../../execution/README.md#watching-installed-code-across-revalidation)
for tracker lifetime and writes after revalidation.

## Omega source

- [Cluster selection and chaining](vr4300_tier2_chain.omg) collects entry
  PCs and emits a fused provider. Check [block emission](vr4300_tier2_emitter.omg)
  for one instruction, then follow the [ALU](vr4300_tier2_alu_emitter.omg)
  or [memory](vr4300_tier2_mem_emitter.omg) emitter.
- The [preamble](vr4300_tier2_preamble.omg) defines the lifted block and
  emits runtime helpers. The [pack writer](vr4300_tier2_pack.omg) emits
  the wrapper and build plan.
- At execution time, [dispatch](../vr4300/dispatch.omg) checks the
  binding before calling the [provider contract](vr4300_tier2_contract.omg).

## Chi binary

Start at `emit_vr4300_chi_cluster` in the [cluster compiler](vr4300_chi_cluster.omg).
It emits runtime helpers, one machine per accepted block and a dispatcher
in that order. The [wire writer](../../../execution/chi_wire_writer.omg)
serializes the module.

- If a block is missing, check `collect_vr4300_hot_chi_pcs` for seed priority,
  then the KSEG0 address, page limit and delay word in [decode](cluster/decode.omg).
- For an early exit, follow the budget and validity guards in the
  [block emitter](cluster/block.omg). It also decides whether to execute a
  branch-likely delay slot. [Control flow](cluster/control.omg) chains known
  static targets from register-only blocks. Register jumps return to the host.
- For a wrong register value, trace [instruction emission](cluster/operations.omg)
  and the [local register cache](cluster/registers.omg). Memory faults flush
  earlier writes before the faulting load can change its destination. The
  [runtime helpers](vr4300_chi_runtime_emit.omg) implement cache refills and memory access.

See the [Tier 2 tests](../tests/vr4300_tier2_tests.omg) for both paths.

### Cluster boundaries

Register-only blocks can jump directly to a known member of the cluster.
The compact emitter returns on an indirect target or after a block that
contains a memory operation, including one in a delay slot. A cache
refill can write a dirty line back to RDRAM even on a guest load.
The board needs to check for invalidated code before chaining again.
This also keeps calls to the memory helpers outside recursive transition
cycles. Omega `b1ab54eb47a` accepts these cycles in Psi but refuses native
emission when a cycle contains a borrowed memory helper call.

The [native example](../../../tools/chi-translate/README.md#installing-a-vr4300-cluster)
checks both a register loop and a memory loop after installation.

### Repeating a cached byte loop

With ranked PCs, pass `cache_first = true` to
`emit_ranked_vr4300_chi_cluster` to consider the first accepted block for
a second body. The ordinary `emit_vr4300_chi_cluster` keeps its original
wire size. The extra body consumes more wire space and compile time.
If the buffers fill, retry with the compact emitter. The public block
indices, validity mask and provider signature stay the same.

The [loop check](cluster/cache_loop.omg) admits a BEQ or BNE back edge,
LBU and at most one SB, ADDIU, DADDIU and NOP. All probes must precede
the store or be the store itself. No probe can be in the delay slot.
GPR writes remain local until the last possible miss. The first trip
uses the full helpers. If it wrote to RDRAM, ordinary loops return
before repeating. Each cached trip checks the budget,
validity, cached KSEG0 mapping, watch flag, RAM limit and cache tags.
On failure the caller gets the original loop PC and the number of
steps already retired. The next invocation can refill normally. A
cache hit updates the same packed word, tag and line bitmap as SB.

The counted copy from [Tier 1](../vr4300/byte_copy.omg) has an additional
fast path. A byte load advances the source, a byte store precedes a
decrement, and a branch on the new count advances the destination in
its delay slot. All four registers must be distinct and nonzero.
The cached body handles positive signed word counts. Other counts
return to the loop head for ordinary execution.

The decoder bounds the whole loop, including its delay slot, to one
KSEG0 page. For a counted copy on one of the 2,048 tracked pages,
check its bit in the RDRAM writeback bitmap before every cached group.
A writeback on that page ends the run. Other pages can wait until the
caller drains the bitmap because the cached group can only repeat
itself and cannot refill. Preserve all dirty bits for that handoff.
Outside the bitmap use the ordinary writeback check.

A private scalar helper bounds each group by the count, the remaining
whole six-step trips, and the room in both big-endian cache words.
When the destination follows the source, the distance also limits
the group. This lets the next load observe a preceding overlapping
store. The loop records the final loaded byte and delay slot, marks
the changed cache line and checks both tags before the next group.
The helper follows the cache-only machine in the image and has no
entry in the public block table.

### Choosing memory helpers

The decoder records load and store use for each admitted block, including
its delay slot. The cluster combines those requirements before writing
any machine. Either operation needs refill and dirty writeback. A
store-only module puts its store immediately after refill, in the slot
occupied by the load in a mixed module. Register-only modules start at
machine zero. Use the emitted indices for the entry switch and direct
successors. The standalone runtime helper API still emits the full set.

Each access width in bytes contributes a distinct bit to the load or
store mask. A word load and a byte store need different masks. The
decoder and the block emitter use the same opcode classification.
If a helper has one possible width, it emits the corresponding RDRAM
and cache operations directly. Multiple widths retain a switch. A
refill still transfers the whole line, even for a byte access.

### Delay slots at a cluster exit

Clear `CHI_W_LAST_DELAY` before invoking the cluster. The
[native adapter](../../../tools/chi-provider/native/cluster.omg)
does this for every dispatched call. A completed slot records the
total work through that slot in word 1620. For a positive return,
set the CPU's last-instruction delay flag exactly when the count
matches the returned work. A zero-step exit leaves the flag unchanged.

This works through direct transitions. A budget refusal at the next
entry preserves the count. Retiring an ordinary instruction advances
the total beyond it. An annulled slot or a memory bailout before slot
completion never records a new count. On exit flag 2, the board must
also restore the pending branch target and set the exception PC for
the pending slot to the slot PC minus four.

## R3000A Chi binary

Start at `emit_r3000a_chi_cluster_ex` in the
[R3000A cluster compiler](r3000a_chi_cluster.omg). It emits one self-chaining
`run_cluster(state, ram, budget, cycles, slot) -> u64` machine (all up to 64
blocks as `match slot` arms) and a thin `public machine main(state, ram, arg)`
entry point using the [wire writer](../../../execution/chi_wire_writer.omg) and
the 512-word state layout in
[r3000a_chi_runtime_emit.omg](r3000a_chi_runtime_emit.omg).

- **Seed selection & deduplication**: `collect_r3000a_hot_chi_pcs_excluding`
  and `collect_r3000a_hot_chi_pcs_phase` take cycle-weighted hot block-entry
  PCs, skip seeds falling inside an already-accepted block span, and BFS-expand
  branch targets and fallthroughs (reserving half a phase cluster for loop
  closure). Check [decode](r3000a_cluster/decode.omg) for block limits,
  cross-page branch delay-slot decoding, and pure-poll loop detection.
- **Inline memory, load-delay, and SMC**: [operations](r3000a_cluster/operations.omg)
  emits straight-line 32-bit ALU, `MULT`/`MULTU`/`DIV`/`DIVU`, `LWL`/`LWR`/`SWL`/`SWR`,
  and inline little-endian Main RAM (+4 wait) and Scratchpad (+0 wait) loads
  and stores with compile-time 1-cycle MIPS I load-delay tracking and inline
  512-page dirty-page and code-page SMC guards (`EXIT_FLAGS = 3`).
  [registers](r3000a_cluster/registers.omg) operates in write-through GPR mode
  so bailout arms stay compact.
- **Read-only MMIO snapshot & pure-poll fast-forward**: blocks enabled via
  `mmio_block_mask` (or `is_pure_poll`) probe a board-populated O(1) 32-slot
  direct-mapped snapshot (`r3000a_mmio_slot`). Pure-poll self-loops fast-forward
  to `min(budget, mmio_cap)` in one division inside
  [control](r3000a_cluster/control.omg). `R3000aChiClusterMeta.uses_mmio` lets
  hosts skip snapshot construction entirely for pure-RAM clusters.
- **Strict board isolation**: this module contains zero console-specific MMIO
  addresses or timing tables; boards supply their own MMIO hint masks,
  deadlines, and peripheral synchronization outside `Silicon`.
