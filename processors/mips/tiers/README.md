# VR4300 generated code

Start with [promotion](../vr4300/promotion.omg) for a hot PC from the
[Tier 1 cache](../vr4300_lifter.omg). For a mismatch, identify which
artifact the caller requested.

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
For a missing block, check the KSEG0 address, page limit and delay word
in `decode_chi_block`. For an incorrect load or store, follow the emitted
[cache refill and memory helpers](vr4300_chi_runtime_emit.omg).
The [wire writer](../../../execution/chi_wire_writer.omg) serializes the module.

See the [Tier 2 tests](../tests/vr4300_tier2_tests.omg) for both paths.

### Cluster boundaries

Register-only blocks can jump directly to a known member of the cluster.
Return to the board on an indirect target or at the end of a block that
contains a memory operation, including one in a delay slot. A cache
refill can write a dirty line back to RDRAM even on a guest load.
The board needs to check for invalidated code before chaining again.
This also keeps calls to the memory helpers outside recursive transition
cycles. Omega `b1ab54eb47a` accepts these cycles in Psi but refuses native
emission when a cycle contains a borrowed memory helper call.

The [native example](../../../tools/chi-translate/README.md#installing-a-vr4300-cluster)
checks both a register loop and a memory loop after installation.

### Choosing memory helpers

The decoder records load and store use for each admitted block, including
its delay slot. The cluster combines those requirements before writing
any machine. Either operation needs refill and dirty writeback. A
store-only module puts its store immediately after refill, in the slot
occupied by the load in a mixed module. Register-only modules start at
machine zero. Use the emitted indices for the entry switch and direct
successors. The standalone runtime helper API still emits the full set.
