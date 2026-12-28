# Graphics Support Unit

Start at [cpu.omg](cpu.omg). Zero a [Chip](state.omg), then call `power` with ROM and RAM address masks and the version register value. Supply power-of-two memories and monotonically increasing input clock counts to `sync`. Keep the memories outside the chip and checkpoint both memories and chip state together. The host drives the register port in [io.omg](io.omg) after synchronizing.

The processor keeps a prefetched byte. R15 addresses the next fetch while the preceding instruction executes, including a branch delay slot. A partial cache line, immediate operand, pending ROM fetch, pending writes and the pixel buffers can all survive a return to the caller.

| File | Responsibility |
| --- | --- |
| [cpu.omg](cpu.omg) | Event loop, dispatch, completion and retirement |
| [registers.omg](registers.omg) | Flags, register writes and side effects on R14 and R15 |
| [cache.omg](cache.omg) | Cache tags, line transfers and instruction bytes |
| [control.omg](control.omg) | Register prefixes, branches, links, loops and STOP |
| [alu.omg](alu.omg) | Arithmetic, shifts, logical operations and both multiplier widths |
| [transfer.omg](transfer.omg) | Instruction waits for external data and pixel operations |
| [memory.omg](memory.omg) | Address folding, read latch, byte stores and completion of asynchronous transfers |
| [plot.omg](plot.omg) | Pixel addresses, planar masks and readback |
| [timing.omg](timing.omg) | Instruction occupancy estimated from measured loops |

Run `omega build --compare-tests processors/gsu/build.omg` from Silicon. The [unit tests](tests.omg) check observable intermediate states as well as results. The separate SuperGameCom tests/gsu runner compares cartridge timing against [hardware observations](https://github.com/paulb-nl/sfx_speed_test/tree/b9df23f310ca94346f6720ff4729832d4f336ea5/reference). Loop counts constrain total elapsed time. They cannot identify every internal pipeline phase. MC1 behavior, overlapping memory requests, mid-transfer grant changes, cache invalidation and readback timing need further independent tests.
