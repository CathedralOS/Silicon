# NEC µPD96050

[**cpu.omg**](cpu.omg) runs a given number of instruction clocks. Start with a zeroed [Chip](state.omg), an immutable 53,248-byte image (16,384 little-endian 24-bit instructions followed by 2,048 little-endian 16-bit constants) and 4,096 bytes of read/write memory. The caller supplies the clock, storage and external events. Short RAM or a wrong image length leaves the chip unchanged.

* [transfer.omg](transfer.omg) reads the internal bus before the [ALU](alu.omg) runs. The parallel move then writes the sampled value, followed by pointer updates and an optional return. K and L hold the inputs to the current signed product, so simultaneous loads affect the next instruction.
* [branch.omg](branch.omg) handles conditional transfers, indirect jumps through SO and calls across program banks. Saved return addresses wrap in a 16-entry stack.
* [ports.omg](ports.omg) supplies the external data handshake. Read the high byte of `status` to observe the request and transfer phase without advancing either. Stop `run` before each external access, including shared RAM changes.

For long intervals the driver checks for short repeated instruction sequences. A potential RAM store or stack push disqualifies the sequence. Other registers that can change must return to the same values at the same PC. Only whole periods are elided. Calls of up to 2,048 clocks always step each instruction.

## Verification and limits

Run `omega build --compare-tests processors/upd96050/build.omg` from the Silicon root. The [synthetic vectors](tests.omg) cover signed products, cross-accumulator carry, overflow cancellation, shifts, pointer updates, high-bank calls, stack wrap and external transfers. No firmware ships here.

Instruction behavior follows the [ares processor](https://github.com/ares-emulator/ares/tree/master/ares/component/processor/upd96050) and [MAME NEC core](https://github.com/mamedev/mame/blob/master/src/devices/cpu/upd7725/upd7725.cpp). In particular a low-nibble DP modification preserves bits 4–7 and clears bits 8–10. This behavior and the extended overflow rules need independent silicon traces. Serial pins are static inputs, with no timed shifting, DMA controller or external interrupt sequencing.
