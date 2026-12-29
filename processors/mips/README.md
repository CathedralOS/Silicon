# MIPS execution

Choose the processor first. [R3000A](r3000a.omg) uses [MIPS I registers](registers.omg) and [decode](decode.omg). [VR4300](vr4300.omg) uses [MIPS III registers](vr4300_registers.omg), [decode](vr4300_decode.omg), [translation](vr4300_mmu.omg) and [COP1](vr4300_fpu.omg). The [R5900](../r5900/r5900.omg) also consumes MIPS III helpers.

For cached execution start at the [R3000A lifter](lifter.omg) or the [VR4300 block driver](vr4300_lifter.omg). The VR4300 driver fills blocks through [lowering](vr4300/lowering.omg), executes frequent instructions directly and delegates [uncommon instructions](vr4300/cold.omg). Both paths use the same [memory and invalidation helpers](vr4300/fast_memory.omg).

Run `omega build --offline --compare-tests processors/mips/build.omg` from Silicon. Check [interpreter and tier comparisons](vr4300_tests.omg) before changing the packed instruction layout.
