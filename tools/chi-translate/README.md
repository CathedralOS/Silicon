# Register expressions in Chi

[projection.omg](projection.omg) converts a register block to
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
   x86 bytes to `x86` or `x86_with_flags`, or instruction words in host
   integer order to `vr4300`.
2. Map input GPR number `i` to parameter `i` of type public wrapping
   `u64`. VR4300 register zero reads as a literal zero. Each call starts
   with a fresh register map, even when appending to a populated builder.
3. On `Ok`, use `written` to select outputs. Bit `i` names the final
   expression ID in `values[i]`. Other entries can denote inputs or be
   absent. Aliases can share an ID. The map contains no clock
   or memory updates. Origins describe expression creation, so a pure
   register alias need not allocate a new expression.
4. On `Full` or `Unsupported`, the expression count returns to its
   initial value. The existing prefix stays valid. Ignore scratch rows
   beyond the count. Use the ordinary execution path for the whole block.

| ISA | Accepted operations | Caller obligations |
| --- | --- | --- |
| x86-64 | Up to 16 instructions within 64 bytes accepted by [the scanner](../../processors/x86-translate/admit.omg). Register MOV, base-relative LEA (including a scaled index), and wide ADD, SUB, OR, AND, XOR including supported group-1 immediates. Dword writes clear high bits. | Use `x86_with_flags` for live arithmetic flags and register CMP or TEST. Use `x86` only when the arithmetic flags are dead. |
| VR4300 | Up to 32 aligned instructions. NOP, ADDU, ADDIU, SUBU, LUI (all four sign-extend the low word), DADDU, DADDIU, DSUBU, AND, OR, XOR, ANDI, ORI, XORI. | Check execution mode and instruction eligibility. Keep exception and delay-slot boundaries outside the block. |

With `x86_with_flags`, a nonzero `arithmetic_flags.index` identifies the
[status expression](status.omg) for the last flag writer. Replace only
RFLAGS bits `0x8d5` (CF, PF, AF, ZF, SF, OF) with its value. A zero ID
means preserve the arithmetic flags for a copy-only block. The ordinary
`x86` and `vr4300` calls never allocate this expression. CMP and TEST
produce flags without marking a GPR as written. A carry consumer such
as ADC still refuses the entire block. The caller handles retirement,
including RF and any interrupt shadow.

### One guarded RAM input

`x86_load(builder, tag, start, body, tail)` requires a base-relative
MOV from memory followed by supported register operations. It uses
[scan_load](../../processors/x86-translate/README.md#optional-leading-ram-load).
Pass an empty tail for a straight block or a final Jcc after a flag
writer. `vr4300_load(builder, tag, start, words)` accepts LB, LBU, LH,
LHU, LW, LWU or LD and an optional straight register tail. Neither
entry point admits another read, a store or a merge load.

On success, `load_address` names the wrapping virtual address expression
computed from the **input** register map. The destination may overwrite
the base later. `load_width` is the operand size in bytes. Zero means
the projection requires no read. To execute a load projection the
caller must

1. Validate code and CPU context, reserve time and check address,
   translation, alignment, read permissions and watchpoints.
2. Obtain the complete operand from side-effect-free ordinary RAM in
   guest byte order. A miss, possible exception, split access, MMIO,
   required cache update or unaccounted wait must return to ordinary
   execution before committing the block.
3. Bind the sample as a wrapping u64 parameter at index 16 on x86-64
   or 32 on VR4300. The projection masks narrow inputs and applies
   guest sign or zero extension. A VR4300 load targeting register
   zero still requires the read and its checks.
4. Commit outputs only for the validated execution. Never carry the
   sample to the next call.

The expression table contains no host pointer or bus operation. These
are value projections. The ordinary register-only calls continue to
refuse memory instructions.

### Conditional exits

A nonzero `successor.index` names a wrapping `u64` expression for the
next guest PC. The [branch builder](branches.omg) uses a predicate
and a Chi `Select` between two constants. Each branch expression has
the guest PC and instruction index of the branch as its origin.

* `x86_branch` takes the register body and a separate final Jcc byte
  slice. The body must generate arithmetic flags. Short and near
  unprefixed Jcc encodings are accepted for all 16 conditions. The branch
  PC, fall-through and target must all be canonical. Test both outcomes
  against the live code and mapping contract before chaining.
* `vr4300_branch` takes 2–32 words including the final BEQ or BNE and a
  delay slot containing a supported register operation or NOP. It
  compares the register expressions after the prefix and before the
  slot. Both outcomes publish the slot’s writes, even if the slot
  replaces a branch operand. The chosen successor applies **after**
  the delay slot. The caller must enter outside a pending branch and
  guarantee uninterrupted execution through both instructions.
  Branch-likely, memory operations and trapping instructions require
  normal execution.

The straight-line entry points leave the successor ID zero. On refusal,
discard the whole block, including the prefix. There is no implicit
control transfer inside a Chi expression.

### Execution requirements

Expressions alone confer no execution authority. A consumer still has
to construct and admit a machine, validate live code and architectural
preconditions, reserve time, and install a provider before execution.
The tests evaluate the emitted rows in construction order under Psi
and native Omega. They do not compile the Chi rows to host code.

At the tested revision, calling the library's `intern_string` from a
native test fails on nonterminal recursion in `copy_bytes_into`. The
fixture supplies a preexisting tag in the public builder tables. It
does not patch or copy Omega's library.
