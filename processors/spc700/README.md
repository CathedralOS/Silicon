# SPC700

Start in [cpu.omg](cpu.omg). The caller supplies a [bus and registers](bus.omg). Each step executes one instruction, or a read and an idle cycle while sleeping or stopped. [Memory](memory.omg), [control flow](control.omg) and [implied instructions](implied.omg) share [arithmetic](alu.omg). The SNES memory map, boot overlay, timers and DSP belong to SuperGameCom.

Run `omega build --compare-tests processors/spc700/build.omg` from Silicon. SuperGameCom's tests/processor runner also checks [SingleStepTests/spc700](https://github.com/SingleStepTests/spc700) v1 register state, memory and ordered bus cycles. Unspecified dummy-read data is ignored. See the [instruction reference](https://snes.nesdev.org/wiki/SPC-700_instruction_set).
