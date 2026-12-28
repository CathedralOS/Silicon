# Hitachi HG51B

[**cpu.omg**](cpu.omg) selects a program page and dispatches 16-bit instructions. The caller owns the oscillator, bus wiring and interrupts. [Chip](state.omg) contains all processor state, including the two 512-byte program pages, 3 KiB of byte RAM and a 1,024-word constant table.

1. Call `power` and populate `table` with the part's 24-bit constants. Set the external program base, bank and entry PC before releasing halt.
2. Advance pending external transfers before issuing another instruction. [registers.omg](registers.omg) captures the address at issue. A read updates MDR on completion. A write samples MDR on completion. Delay clocks still service the bus.
3. Call `select` when ready to fetch. A hit returns 0. On 1 the caller loads 512 bytes into the selected page and records `address` in its tag. Result 2 means both pages are locked and neither matches.
4. Call `execute` once per instruction. A nonzero `delay` counts extra clocks required before another fetch. Check `halt` after each instruction.

[control.omg](control.omg) implements skips, jumps, calls, the eight-deep return stack and page rollover. [transfer.omg](transfer.omg) moves registers, selects individual bytes in the RAM buffer and fetches table words. [alu.omg](alu.omg) handles the 24-bit accumulator, flags, shifts and 48-bit signed product.

Run `omega build --compare-tests processors/hg51b/build.omg` from Silicon. [Synthetic instruction vectors](tests.omg) cover the high and low halves of a negative product, arithmetic and comparisons, register aliases, byte addressing, page locks, PC rollover, branch delays and a pending external transfer.

The model follows the [ares HG51B processor](https://github.com/ares-emulator/ares/tree/master/ares/component/processor/hg51b) and [Mesen Cx4 instructions](https://github.com/SourMesen/Mesen2/blob/master/Core/SNES/Coprocessors/CX4/Cx4.Instructions.cpp). Both use the same overflow sign test on addition and subtraction. Unknown encodings act as no-ops. Overflow, pipeline timing on page boundaries and overlapping external transfers need physical measurements.
