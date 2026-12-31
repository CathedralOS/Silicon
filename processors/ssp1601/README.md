# Samsung SSP1601

[Step one instruction](cpu.omg) with a [Cpu](registers.omg) and a
caller-supplied [Bus](bus.omg). Zero the state and supply the initial PC
in **words**. The caller owns the program map, external registers, reset
policy, clock and any contention. Internal RAM is two banks of 256 words.

* [Decode](decode.omg) distinguishes the load, multiply, branch and ALU
  groups. Unsupported groups, modifiers and conditions return zero
  clocks with PC at the opcode. The bus has seen the opcode fetch.
  Reserved bits within a supported form are not fully checked.
* [Register transfers](bus.omg) access the upper accumulator word or
  the low word via EXT7. The bus observes EXT7 strobes, including blind
  operations using the constant register. Program indirection advances
  the RAM word containing the address.
* [Arithmetic](alu.omg) uses both halves of the accumulator and the
  signed double product. Multiply-accumulate consumes the old factors
  before loading both new operands. The circular six-word stack wraps.
  Loop addressing applies to pointer reads. Stores advance linearly.

Clock costs are estimates. Ordinary operations cost one, extension
words and PC loads add one each, branches cost two, and indirect
program reads through RAM cost three. Apply effects at issue and carry
unused instruction time to the next slice. Only N and Z conditions and
unconditional execution are modeled. External interrupts, saturation,
overflow, carry and undocumented control bits need hardware tests.

The instruction formats and external strobes follow
[Grazvydas Ignotas (notaz), SVP documentation](https://notaz.gp2x.de/docs/svpdoc.txt)
and the pioneering work of Tasco Deluxe. The distinction between
pointer reads and writes follows the [ares memory operations](https://github.com/ares-emulator/ares/blob/master/ares/component/processor/ssp1601/memory.cpp).
The [tests](tests.omg) use synthetic instructions with a 16-word bus.
Run `omega build --offline --compare-tests processors/ssp1601/build.omg`
from the Silicon root.
