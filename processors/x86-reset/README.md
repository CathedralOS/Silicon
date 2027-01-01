# x86 startup

Start at [reset.omg](reset.omg). Follow `create` for the bootstrap CPU,
or `prepare_ap`, `init_ap` and `sipi` for a secondary CPU. Start at `run`
when tracing a board grant.

- For an address fault, follow [memory](memory.omg), [descriptor lookup](descriptors.omg) and [privilege checks](privilege.omg). The [paging tests](tlb_tests.omg) exercise translation and partial transfers.
- For an instruction, compare [legacy forms](legacy.omg), [register blocks](register_blocks.omg), [operations](operations.omg) and [SIMD](simd.omg) against the [shared decoder](../x86/decode.omg).
- For a register accessed across the mode switch, check [MTRRs](mtrr.omg) and the `startup_msr` filter in [cpu.omg](../x86/cpu.omg) before changing [shared MSR behavior](../x86/system/msr.omg).

Run both [startup](build.omg) and [long-mode](../x86/build.omg) test plans after changing the handoff.
