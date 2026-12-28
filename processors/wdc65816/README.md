# W65C816

Start in [cpu.omg](cpu.omg). Supply a [bus](bus.omg) and a [register file](registers.omg). Reset reads the bank-zero reset vector. Each step polls interrupt inputs and executes one instruction or one byte of a repeatable block move. A stopped processor requires reset. The caller owns time, memory mapping, DMA and peripheral events.

[Control flow](control.omg), [stack and implied instructions](implied.omg) and [memory instructions](memory.omg) share [address generation](address.omg) and the [ALU](alu.omg). All accesses are byte transactions. An internal cycle does not invoke the memory decoder.

For a bus hold immediately after opcode fetch, a board can split an ordinary instruction into `bus.fetch` and `cpu.execute_fetched`. Save the fetched byte with the board state during the hold. The program counter already points past that byte. Complete the instruction before sampling the next interrupt. Continue using `cpu.step` for interrupt dispatch and stopped or waiting states.

Run `omega build --compare-tests processors/wdc65816/build.omg` from Silicon. The companion SuperGameCom tests/processor runner compares the [v1 instruction suite](https://github.com/SingleStepTests/65816) in both modes. See the [WDC data sheet](https://www.westerndesigncenter.com/wdc/documentation/w65c816s.pdf) for processor conventions. Cycle counts and memory transactions do not encode passive address lines, qualification pins, interrupt sampling phases or Ricoh-specific timing.
