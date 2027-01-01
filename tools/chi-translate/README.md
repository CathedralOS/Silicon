# Register expressions in Chi

[projection.omg](projection.omg) converts a straight-line guest block to
integer expressions in Omega's public `ChiBuilder`. Use this optional
package when a consumer needs IR for selected register results. Neither
emulator imports it during normal execution.

## Building

Use a compiler with the matching `{omega}/compiler/chi.omg` library.
Tested with Omega `ceac1c1f222` on Linux x86-64. From the Silicon root,
run the following with the compiler and library from that checkout.

```sh
omega build --offline --compare-tests --build-dir build/chi-check tools/chi-translate/build.omg
```

The older compiler `67a11e155d7` used for emulator timings predates this
public import. It can still build both processor packages independently.

## Contract

1. Provide a builder with caller-owned storage and a valid existing
   string ID as the origin tag. Pass the starting guest PC and either
   x86 bytes to `x86` or decoded-endian instruction words to `vr4300`.
2. Map input GPR number `i` to parameter `i` of type public wrapping
   `u64`. VR4300 register zero reads as a literal zero. Each call starts
   with a fresh register map, even when appending to a populated builder.
3. On `Ok`, use `written` to select outputs. Bit `i` names the final
   expression ID in `values[i]`. Other entries can denote inputs or be
   absent. Aliases can share an ID. The map contains no PC, flag, clock,
   or memory updates. Origins describe expression creation, so a pure
   register alias need not allocate a new expression.
4. On `Full` or `Unsupported`, the expression count returns to its
   initial value. The existing prefix stays valid. Ignore scratch rows
   beyond the count. Use the ordinary execution path for the whole block.

| ISA | Accepted operations | Caller obligations |
| --- | --- | --- |
| x86-64 | Up to 16 instructions within 64 bytes accepted by [the scanner](../../processors/x86-translate/admit.omg). Register MOV and wide ADD, SUB, OR, AND, XOR including supported group-1 immediates. Dword writes clear high bits. | Prove all outgoing arithmetic flags dead before using the projection. |
| VR4300 | Up to 32 aligned instructions. DADDU, DADDIU, DSUBU, AND, OR, XOR, ANDI, ORI, XORI. | Check execution mode and instruction eligibility. Keep exception and delay-slot boundaries outside the block. |

Expressions alone confer no execution authority. A consumer still has
to construct and admit a machine, validate live code and architectural
preconditions, reserve time, and install a provider before execution.
The tests evaluate the emitted rows in construction order under Psi
and native Omega. They do not compile the Chi rows to host code.

At the tested revision, calling the library's `intern_string` from a
native test fails on nonterminal recursion in `copy_bytes_into`. The
fixture supplies a preexisting tag in the public builder tables. It
does not patch or copy Omega's library.
