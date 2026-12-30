# PowerPC64 scalar interpreter

Start at [ppc64.omg](ppc64.omg). Call `step` with one [thread](registers.omg),
a static [HardwareBus64](../../core/bus.omg) and a caller-owned tick. The bus
supplies big-endian numeric values and handles address mapping, data alignment
policy and width-limited stores. Fetch requires a four-byte-aligned PC.
The data access timestamp includes fetch waits. Step reports total bus waits
separately from instruction cost. The caller owns pacing and exception delivery.

[Decode](decode.omg) refines register indices with the shared PpcReg domain.
Follow the primary opcode to the corresponding execution path.

- [Integer](integer.omg) implements addi/addis, add/subf/mulld without OE,
  immediate logic, and/or/xor/nor, extsw, word and doubleword compares,
  rlwinm, rldicl/rldicr and moves to and from LR and CTR.
- [Branch](branch.omg) implements b, bc, bclr and bcctr including linking,
  CR tests and count decrement. Indirect targets use the old register value.
- [Memory](memory.omg) handles D-form byte, halfword and word loads/stores,
  signed halfword loads, DS-form ld/std/lwa and valid update forms.

Only Retired advances control flow. SystemCall reports the ordinary sc encoding.
Unsupported stops cover unknown or unimplemented encodings. AccessFault
preserves the bus fault and address. Failed transfers leave the CPU registers
unchanged. A board must reject failed stores before committing bytes.

This subset assumes 64-bit scalar computation and user accesses. It does
not implement mode switches, an MMU, floating point, vectors, reservations,
interrupts or a specific console. Keep processor-specific vector encodings
and memory policy separate from shared scalar behavior. The [750 package](../ppc/README.md)
remains the entry point for Gekko and Broadway.

Run `omega build --offline --compare-tests processors/ppc64/build.omg`
from Silicon. [Tests](tests/interpreter.omg) use independent instruction
words and a probe bus that records access order and wait time.
