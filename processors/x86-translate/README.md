# Bounded x86-64 translation to Omega

`silicon_x86_translate` emits straight-line Omega machines from runtime
instruction bytes. It delegates decoding and flags to `silicon_x86` and
writes source with `silicon_execution`. See the
[emitter and native verifier](../../tools/x86-translate/) for a runnable
example.

## Admission

`admit.omg::scan` consumes a complete byte slice with the incremental
long-mode decoder. The supported subset uses 32-bit or 64-bit register
operands, including the extended registers. Each instruction may have
one REX prefix.

* ADD, OR, ADC, SBB, AND, SUB, XOR and CMP in either ModRM direction
* TEST with two registers
* INC, DEC, NOT and NEG
* ROL, ROR, RCL, RCR, SHL, SHR and SAR with an immediate count

A block contains 1–16 instructions, each at most four bytes. Empty input,
over-limit blocks, partial instructions, memory operands, control flow,
legacy prefixes, escaped opcodes and every other form decline translation.
The report identifies the first refused instruction by byte offset and
the number of preceding complete operations. An overlong byte slice
fails before decoding. Use only a successful decode.

## Emission and dispatch

Start with a zeroed `emit.omg::Module`. Call `append` with a unique numeric
ID and the exact instruction bytes. A failed append preserves the previous
published prefix. The underlying scratch beyond `used` is unspecified.
Compile only the first `used` bytes and only after all appends succeed.
The templates insert decimal literals from validated fields, without
copying guest text or machine code into executable storage.

Each `block_ID` takes a mutable `silicon_x86` CPU, the current instruction
byte slice and an instruction budget. The caller must fetch the bytes
for the current RIP from side-effect-free executable storage, keep them
stable during execution, and limit the budget by the next event. The
function compares the full slice before touching state. RIP-relative
relocation is safe here because no accepted operation reads RIP.

The initial guard supports only the flat long-mode core on a single page.
Paging, compatibility mode, debug events, active breakpoints, single-step,
interrupt shadows, unfinished I/O, REP progress and insufficient budget
all cause a false return with no state changes. The caller retains its
ordinary interpreter fallback. On success the caller must account for
the retired interval in its own clock before dispatching again.

The generated function directly addresses GPRs with literal indices and
uses Silicon's flag functions. A 32-bit write zero-extends. CMP and TEST
only update flags. Each operation can consume flags left by its predecessor.
Retirement is combined because these admitted register operations cannot
fault, redirect control, inspect RF or expose an intermediate exit. The
ordinary CPU retirement path clears RF and applies the final RIP change.
No code-cache or checkpoint format changes are needed.

## Fused conditional back edge

Each emission also provides a compact `run_ID` entry point taking
`loop.omg::Registers`, a branch opcode and an instruction budget. This
entry point has no CPU or byte view. The board must first apply
`guard.omg::ready`, verify all live body bytes, and keep the code stable
until return. It must bound the grant by the next observable event.
Pass branch zero to run the body once. To include a branch, read the two
immediately following bytes from executable storage on the same page
and pass the result of `loop.omg::edge`. This admits only a short Jcc
targeting the first byte of this body. Use zero when either byte cannot
be read safely.

The kernel executes whole trips until the back edge falls through or
the next trip would exceed the grant. Its return value counts retired
instructions including executed branches. Invalid opcodes or insufficient
budget return zero without changing the projection. After a nonzero
return, commit all GPRs and RFLAGS, calculate RIP with `loop.omg::next`
using the final flags, and charge the returned instruction count exactly
once. No change to the underlying CPU state layout is needed.

## Several blocks in one translation unit

`catalog.omg::Table` stores up to eight complete intervals, their starting
RIPs, byte identities, instruction counts and promotion steps.
`insert` declines an entry that crosses the code page or starts inside
a previously admitted block. The board may use `covered` to skip
repeated decoding of interior instructions while profiling.

Use consecutive row indices starting at zero as the IDs for `append`.
After the final append, call `emit.omg::dispatch` with the row count.
It adds a guarded `execute` and a register-only `run`. An unknown row
returns false or zero respectively, preserving all input state. Discard
the module on any failure. Keep the catalog immutable until all calls
through the corresponding library have finished.

`find` returns the row for a RIP or `CAPACITY` on a miss. The caller
must still check the promotion step, live bytes and grant before using
the projected entry. Entry identity and compilation state are host
metadata. Neither belongs in a guest checkpoint.

## Limits of the proof

This package emits source. The verification workflow compiles the emitted
module with Omega in a separate build step and links the generated
functions directly. There is no executable-memory allocator, runtime loader,
background compiler, platform scheduler or machine integration here.
Generated code shares flag semantics with the reference interpreter.
The differential test checks lowering and dispatch, while architectural
flag conformance still needs independent tests.
