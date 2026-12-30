# PowerPC64 interpreter

Start at [ppc64.omg](ppc64.omg). Call `step` with one [thread](registers.omg),
a static [HardwareBus64](../../core/bus.omg) and a caller-owned tick. The bus
supplies big-endian numeric values and handles address mapping, data alignment
policy and width-limited stores. Fetch requires a four-byte-aligned PC.
The data access timestamp includes fetch waits. Step reports total bus waits
separately from instruction cost. The caller owns pacing and exception delivery.

Use `step_with_profile` to select Standard or Xenon and opt into vector
memory. Standard includes the shared 32-register VMX subset. Xenon adds
VMX128 encodings and extends that bank to 128 registers. The simpler
`step` selects Standard and disables vector transfers. A future Cell PPE
board can use Standard without accepting any Xenon encodings.

## Instruction paths

[Decode](decode.omg) refines register indices with the shared PpcReg domain.
Follow the primary opcode to the corresponding execution path.

- [Integer](integer/execute.omg) handles add/subtract with carry chains,
  negation, low products, comparisons, logic, sign extension, rotate/mask
  forms and LR/CTR moves. [Shifts](integer/shift.omg) owns logical and
  arithmetic shifts, shifted-out carry and leading-zero counts.
- [Branch](branch.omg) implements b, bc, bclr and bcctr including linking,
  CR tests and count decrement. Indirect targets use the old register value.
- [Memory](memory.omg) handles immediate and indexed integer and floating
  loads and stores, update forms, signed halfwords and words, and stfiwx.
- [Floating point](floating/execute.omg) handles single and double arithmetic,
  sqrt, fused multiply-add variants, compares, sign operations, select,
  round-to-single and [integer conversions](floating/convert.omg). FPRs
  store raw binary64 bits. [Fused rounding](floating/fused.omg) keeps the
  product and addend together until the final precision is known.
- [Vectors](vector/execute.omg) reads all operands before writing the result.
  [Standard VMX](vector/decode.omg) and [Xenon](vector/xenon.omg) decode
  into the same lane operations. These include floating arithmetic, fused
  operations, logical operations, compares with CR6 recording, word shifts,
  merges, splats, byte permutation and select. Xenon also has three- and
  four-component dot products and immediate word permutation.
- [Vector transfers](vector/transfer.omg) align lvx/stvx and their cache-hint
  and extended forms down to 16 bytes. Supply a nonzero `vector_ram_bytes`
  only for contiguous RAM starting at zero where both doubleword beats are
  guaranteed to succeed. The CPU checks the entire range and the bus's
  `allows_atomic16` veto first. The high doubleword holds lanes 0 and 1.

## Stops and limits

Only Retired advances control flow. SystemCall reports the ordinary sc encoding.
Unsupported stops cover unknown or unimplemented encodings. AccessFault
preserves the bus fault and address. Failed transfers leave the CPU registers
unchanged. A board must reject failed stores before committing bytes.

This subset assumes 64-bit computation and user accesses. It lacks mode
switches, an MMU, reservations, interrupts and overflow-enabled arithmetic.
Scalar arithmetic supports the default nearest-even environment. FPSCR
models result classification, selected invalid and divide-by-zero flags,
integer conversion rounding and CR1 recording. General inexact, overflow,
underflow and enabled traps remain incomplete. Ordinary single arithmetic
narrows a binary64 result. VMX uses deterministic quiet NaNs and pairwise
binary32 dot products. VSCR, hardware denormal modes and bit-exact Xenon
rounding are outside this model. The [750 package](../ppc/README.md)
remains the entry point for Gekko and Broadway.

Run `omega build --offline --compare-tests processors/ppc64/build.omg`
from Silicon. [Tests](tests/interpreter.omg) use independent instruction
words and a probe bus that records access order and wait time.

## Encoding references

Compare standard forms with [Power ISA 2.03, Book I](https://powerpc.dev/general/PowerISA_203_Final_Public.pdf).
For Xenon, cross-check [fields](https://github.com/xenia-project/xenia/blob/master/src/xenia/cpu/ppc/ppc_instr.h),
[opcode values](https://github.com/xenia-project/xenia/blob/master/src/xenia/cpu/ppc/ppc_opcode_table_gen.cc)
and [operand order](https://github.com/xenia-project/xenia/blob/master/src/xenia/cpu/ppc/ppc_emit_altivec.cc).
