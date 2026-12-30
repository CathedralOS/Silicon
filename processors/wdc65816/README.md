# W65C816

Start in [cpu.omg](cpu.omg). Supply a [bus](bus.omg) and a [register file](registers.omg). Reset reads the bank-zero reset vector. Each step polls interrupt inputs and executes one instruction or one byte of a repeatable block move. A stopped processor requires reset. The caller owns time, memory mapping, DMA and peripheral events.

[Control flow](control.omg), [stack and implied instructions](implied.omg) and [memory instructions](memory.omg) share [address generation](address.omg) and the [ALU](alu.omg). The interpreter uses byte transactions. An internal cycle does not invoke the memory decoder.

For a bus hold immediately after opcode fetch, a board can split an ordinary instruction into `bus.fetch` and `cpu.execute_fetched`. Save the fetched byte with the board state during the hold. The program counter already points past that byte. Complete the instruction before sampling the next interrupt. Continue using `cpu.step` for interrupt dispatch and stopped or waiting states.

## Tier 1

[The lifter](tier1/lifter.omg) caches up to eight sequential instructions per block in the [shared micro-op store](../../execution/micro_op.omg). Allocate a zeroed `Cache` per worker. Reuse it across rollbacks to the same immutable image. Call `flush` before changing the image or its address mapping. Keep the cache out of snapshots.

Pass a contiguous code slice starting at PBR:origin and covering the current PC. End the slice at or before the next mapping, fetch-price or bank boundary. A burst can chain up to 16 blocks inside this window. It returns on a repeated two-instruction loop so a board can observe polling. [Decode](tier1/decode.omg) distinguishes emulation, accumulator and index widths and short windows. It stops at branches, calls, returns and status changes. The current 122 opcodes cover immediate ALU, direct and absolute memory operations including indexing, register and flag changes, relative branches, absolute JMP, JSR, RTS and selected pushes and pulls.

Only enter [execution](tier1/execute.omg) through `lifter.run` when the CPU owns the bus and has no pending interrupts. Give it an instruction allowance and an exclusive event deadline in the same units as the fetch, idle and data-byte prices. The storage provider must either complete the whole transfer at the stated price or return `REFUSED` without effects. Only plain storage can combine two bytes. Let the interpreter handle observable ordering, devices, mapping changes and writable code.

Set `Budget.read_code` only if absolute data reads in the entire code window have no side effects and cost the fetch price per byte. Both tiers require the data bank to match the program bank and the whole indexed operand to fit. Writes and other reads still use the storage provider or the interpreter.

Charge `Burst.ticks` and `Burst.steps` and propagate the last data byte when at least one instruction retired. A zero-step burst leaves CPU and memory untouched. If `fallback` is set, resume through the ordinary bus at the first unexecuted instruction when the caller has budget. Cache misses and retirement counters are diagnostic only.

## Verification

[Tests](tests.omg) sweep all 256 opcodes in emulation and four native width combinations, comparing each lifted instruction with a bus step. Separate tests cover event stops, short windows, hits and remounts.

Run `omega build --compare-tests processors/wdc65816/build.omg` from Silicon. The companion SuperGameCom tests/processor runner compares the [v1 instruction suite](https://github.com/SingleStepTests/65816) in both modes. See the [WDC data sheet](https://www.westerndesigncenter.com/wdc/documentation/w65c816s.pdf) for processor conventions. Cycle counts and memory transactions do not encode passive address lines, qualification pins, interrupt sampling phases or Ricoh-specific timing.

## Tier 2

The lifter calls `Specialize.attempt` before a Tier 1 lookup. An observer can [record](tier2/profile.omg) the suffix at `cpu.pc - burst.origin` of the supplied immutable code window and leave the burst unchanged. [Emission](tier2/emitter.omg) consumes that profile and builds a table and a freestanding Omega source module. Use a zeroed profile, a page-aligned bank-zero data window and a mask identifying banks which mirror it. Set `Window.linear_bank` to the first of two contiguous banks backed by the whole data array, or 256 to disable them. A zero source length indicates invalid bounds or insufficient capacity. Discard both the module and the table in that case.

The host compiles the module with the [shared build plan](../../execution/pack.omg) and supplies the loaded entry to [dispatch](tier2/dispatch.omg). Bind the table and image to one immutable mapping. Retire workers before unloading. The first two arguments point to a 32-word exchange area and a 128 KiB byte array. A full bank, PC, E/M/X and span check precedes each call. A guard failure before the first block returns zero without effects. A later refusal returns the completed prefix and resumes at the declined PC. Do not use this backend for writable code, device memory or storage requiring write hooks.

[Generated operations](tier2/operations.omg) cover binary ALU, transfers, branches, jumps, direct and absolute data including guarded indexing, and a single contiguous stack operation per block. The emitter can use a safe prefix before a status pull, unsupported transfer or second stack access. It checks the maximum clock cost and remaining instruction budget before committing registers, memory, bus data and the last two instruction addresses. Run the processor plan for key, extent and capacity tests. The consuming host must also check live compiled execution against the interpreter.

### Native chaining

[Links](tier2/links.omg) resolves fallthroughs, both branch outcomes, absolute jumps and subroutine calls after slot selection. The key includes the post-REP/SEP width and emulation mode. An indirect return, missing successor or two-instruction polling loop returns control to the caller. Every linked block checks both ends of the active code mapping, the remaining watchdog and the exclusive deadline before memory effects. Indexed page crossings and misaligned direct pages add their actual idle costs. The caller and the generated [dispatch loop](../../execution/pack.omg) share a limit of 16 blocks per burst. Set `Table.single_block` to compare both paths with the same image.

The generated entry and each successor borrow the current code window as a third argument. Dispatch passes an empty slice if data reads are disabled. Generated code checks the profiled bank and the effective address before committing any effects. Table values stay out of generated source.

In the exchange area, words 18 and 19 identify the half-open code window. Word 20 holds the remaining block allowance. Word 21 counts committed blocks. Words 1 and 2 count down the available ticks and instructions while word 11 accumulates elapsed ticks. The generated loop returns the initial instruction allowance minus the remainder.
