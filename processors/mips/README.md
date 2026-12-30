# MIPS execution

Choose the processor first. [R3000A](r3000a.omg) uses [MIPS I registers](registers.omg) and [decode](r3000/decode.omg). [VR4300](vr4300.omg) uses [MIPS III registers](vr4300_registers.omg), [decode](vr4300_decode.omg), [translation](vr4300/vr4300_mmu.omg) and [COP1](vr4300/vr4300_fpu.omg). The [R5900](../r5900/r5900.omg) also consumes MIPS III helpers.

From `step_vr4300` follow the fetch through [virtual memory](vr4300/access.omg) and back to `dispatch_decoded`. [Branch and overflow handling](vr4300/branches.omg) and [coprocessors](vr4300/coprocessors.omg) share [exception and Count/Compare state](vr4300/exceptions.omg). The [R3000A fast chain](fast_chain.omg) is separate. Its [COP0](cop0.omg) and [COP2](cop2.omg) interfaces are also used directly by boards.

For cached execution start at the [R3000A lifter](r3000/lifter.omg) or the [VR4300 block driver](vr4300_lifter.omg). The VR4300 driver fills blocks through [lowering](vr4300/lowering.omg), executes frequent instructions directly and delegates [uncommon instructions](vr4300/cold.omg). Both paths use the same [memory and invalidation helpers](vr4300/fast_memory.omg).

For R3000A code generation follow [the source emitter](tier2_emitter.omg) to [the pack ABI](tier2_pack.omg). Check [Tier 2 tests](tests/tier2_tests.omg) when changing the generated memory layout.

Run `omega build --offline --compare-tests processors/mips/build.omg` from Silicon. Check [interpreter and tier comparisons](tests/vr4300_tests.omg) before changing the packed instruction layout.
