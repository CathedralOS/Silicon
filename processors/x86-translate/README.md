# Bounded x86-64 translation

`silicon_x86_translate` emits straight-line Omega machines from runtime
instruction bytes. It delegates decoding and flags to `silicon_x86` and
writes source with `silicon_execution`. See the
[emitter and native verifier](../../tools/x86-translate/) for a runnable
example. The [direct native emitter](#direct-native-emission) produces
a register projection for a trusted System V x86-64 host.

## Installing a register block

Use [dispatch.omg](dispatch.omg) with a single-row module from the
[hex emitter](../../tools/x86-translate/). Pair its `matches` and `run`
exports in one immutable provider. Follow the shared
[slot lifetime rules](../../execution/README.md#installed-blocks).
Pass the exact body bytes to the emitter. At installation and dispatch
the board supplies the full live interval from side-effect-free executable
RAM. This interval can include a short Jcc back to the first byte.
The adapter decodes the body at install time and guards the branch too.

Paging requires a current execute TLB hit at the supplied physical
address. Keep page walks, faults, memory operands, debug stops and
incomplete trips on the ordinary CPU path. The adapter commits registers,
RIP and retirement only for whole trips within the grant. Each retired
instruction, including a fused branch, advances the TSC by one tick.
Use the report to synchronize the board. A tight loop can pay for a
single guard across many trips if the next event permits it.

For scalar Chi operations, use the opt-in
[retirement adapter](../../tools/chi-provider/README.md#retiring-a-straight-block-on-x86-64).
It shares the execution key and permission checks with this package.

## Admission

`admit.omg::scan` consumes a complete byte slice with the incremental
long-mode decoder. The supported subset uses 32-bit or 64-bit register
operands, including the extended registers. Each instruction may have
one REX prefix.

* ADD, OR, ADC, SBB, AND, SUB, XOR and CMP in either ModRM direction
* Group 1 arithmetic and comparisons with a sign-extended byte (opcode 83)
* MOV in either register direction (89 and 8B), including dword self-copies
* MOVZX from a low byte or word (0F B6 and 0F B7), including SPL through
  DIL with a REX prefix. Legacy AH through BH sources decline translation.
* LEA with a register base, optional scaled index and signed displacement
* TEST with two registers
* INC, DEC, NOT and NEG
* Two- and three-operand IMUL with register sources, including
  sign-extended imm8 and imm32. The final product uses the same
  high-half overflow test and undefined-flag policy as the CPU.
  A counted prefix with dead flags computes only the low half.
* ROL, ROR, RCL, RCR, SHL, SHR and SAR with an immediate count

A block contains 1–16 instructions in at most 64 bytes. LEA may take
up to eight bytes. IMUL takes up to seven bytes. Other admitted
instructions take at most four.
LEA never dereferences the result. Its additions wrap at 64 bits and
a dword write clears the high half. An index of R12 is distinct from
an absent index. The relocatable register scanner declines RIP-relative
and baseless forms. The [Chi projector](../../tools/chi-translate/README.md)
uses the value scanners, which also accept RIP-relative LEA. Supply
the original PC and use the end of each LEA as its base.
Empty input, over-limit blocks, partial instructions, memory accesses, control flow,
legacy prefixes, other escaped opcodes and every other form decline translation.
The report identifies the first refused instruction by byte offset and
the number of preceding complete operations. An overlong byte slice
fails before decoding. Use only a successful decode.

## Optional leading RAM load

`scan_load`, `insert_load` and `append_load` opt into a separate block
shape. The first instruction must be MOV r32 or r64 from memory (8B).
Its address uses one base register plus a signed displacement. SIB is
accepted only without an index. RIP-relative and displacement-only
addresses, segment and address overrides, writes and further memory
operations are refused. The remaining operations use ordinary admission.
Register-only rows have `load_width` zero. Load rows record width in
bytes, the base GPR index and the sign-extended offset. A load row
sets `load_invariant` only if no instruction writes its base GPR.
This includes the first MOV and any low 32-bit alias. CMP and TEST can
read the base without invalidating the address.

`scan_sample` uses a separate input contract. It accepts an initial
MOV or MOVZX with an optional scaled index in addition to the base and
displacement. REX.X can select R12 as the index. Read
one byte for 0F B6 or two for 0F B7, even with REX.W. The decoded width
still describes the destination. Keep using `scan_load` for generated
load rows, which require equal read and destination widths.

The [Chi projection](../../tools/chi-translate/README.md#one-guarded-ram-input)
uses `scan_guarded` to allow register operations before that single
sample. No earlier instruction may write its base or index, even
through a 32-bit alias. The load can overwrite either register. If the
read fails, replay from the start of the block. An interval without a
sample still requires the register-only scanner.

The guarded sample may also supply a dword or qword for a register
ADD, OR, AND, SUB or XOR, or for CMP and TEST. Reject read-modify-write
forms, carry inputs and segment overrides. An indexed CMP with a long
displacement and immediate can exceed eight bytes. Only the guarded
scanners allow these longer reads, up to the 15-byte instruction limit.
The source profile scanner still enforces its eight-byte bound.

In a guarded series `span_decode::scan_exits` also accepts a final
[direct near CALL](../../tools/chi-translate/README.md#direct-near-call-on-x86-64).
It occupies its own operation and requires the deferred store contract.
The source scanner and `sampled_jump` still exclude calls.

`scan_fields` separately accepts multiple byte or word MOVZX loads
that exactly cover a single two-, four- or eight-byte RAM operand.
Every read must use the same incoming base and no index. Offsets
may arrive out of order. Reject holes, overlap and any earlier
change to the base before a read. Only use this plan with a board
that can validate the entire range as ordinary, stable RAM.

`scan_copy` requires an additional MOV store immediately after the
sampled read. The source must be the loaded register and the store
width must equal the read width. High-byte register encodings are
excluded. Only register operations can follow. Use the
[deferred copy contract](../../tools/chi-translate/README.md#one-deferred-copy)
to validate and perform the store.

`scan_write` accepts exactly one register-sourced MOV and no reads.
The register prefix may compute the address, value or both. Use
the [computed store contract](../../tools/chi-translate/README.md#one-computed-store)
to capture those operands before any later register operations.
This scanner is separate from `scan_store`, which requires a reload.

1. Verify the live executable mapping and fetch the whole code interval
   from side-effect-free RAM. Keep the catalog immutable. Bound the
   instruction grant by the next event.
2. Call `guard::load` with the pre-instruction CPU, selected row, live
   bytes and grant. A TLB miss, context mismatch, split, noncanonical
   address or alignment fault returns `tlb::MISS`. No walk or read
   occurs. Paged execution requires both a matching instruction and a
   matching data-read TLB entry. The data lookup also accepts a cached
   2 MiB slice. Each operand must still fit inside one 4 KiB page.
3. Before reading, independently validate the entire physical operand
   on the board as ordinary RAM with no side effects or wait states.
   Exclude MMIO, overlays and intervening observers. On any refusal,
   leave the CPU unchanged and let the interpreter execute the MOV.
4. Supply that exact little-endian value in `Registers.loaded`. Use
   branch zero for a single execution. The result counts the MOV and
   its register tail. A dword load clears the destination's upper half.
   Never reuse the value across calls. The checkpoint-only `execute`
   entry always refuses load rows since no board operand is available.

### Repeated reads from one address

`append_load` always refuses a nonzero branch. To compile a loop, select
`append_invariant` on a load-only row with `load_invariant` set. It rescans the
bytes with `scan_invariant` and rejects the first write to the base
without publishing any source. A valid moving-base load can still use
`append_load` with its own fresh operand on each call.

For an invariant row, apply every guard above and validate the live
short back edge as described below. Pass a nonzero branch only when
the host guarantees stable RAM, mappings and code throughout the
entire grant. This excludes concurrent writers, DMA and device events.
The generated body reads `Registers.loaded` anew on every trip, so the
tail can modify the destination. Each MOV and branch still consumes a
guest instruction. Loading into the loop counter disables the counted
prefix. Such a row can still evaluate the branch after each trip.

## Forwarding a store into a reload

`scan_store`, `insert_store` and `append_store` accept a leading MOV
from a register to memory (89) immediately followed by MOV back to
a register (8B). Both operands must have the same base, displacement
and width under the load rules above. The entire register tail,
including the reload, must preserve the base. The catalog marks
these rows with `store` and `load_invariant`. Only the address is
invariant. The source may change on every trip.

1. Verify the executable bytes, physical RAM and event grant as for
   a repeated load. Call `guard::store` with the body bytes, excluding
   the branch. It requires paged execution, RF clear and separate
   matching read and write TLB entries for the current privilege and
   page-table root. Both must resolve to the same physical page,
   distinct from the executable page. A miss goes to the interpreter
   so faults and page-table accessed and dirty bits remain observable.
2. Check the returned physical interval on the board. It must be
   writable ordinary RAM with no wait states or intermediate observers,
   including other CPUs and DMA. Keep the mapping stable and validate
   any live branch separately. Neither `guard::load` nor the CPU-only
   entry point can authorize this operation.
3. Call the projected entry. It forwards the current store source
   directly into the reload each trip. A successful call returns the
   **last** stored value in `Registers.loaded`, captured before that
   trip's reload and register updates. The input value is ignored.
   Both MOV instructions count toward retirement.
4. Validate the returned step count before committing anything. On
   success commit exactly one little-endian write of `load_width`
   bytes together with the CPU and clock updates. On refusal discard
   the projection and leave memory unchanged. Recheck all permissions
   at each call.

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

The original `ready` guard supports only unpaged long mode on a single page.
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
`guard.omg::ready` or the paged and memory guards above, verify all
live body bytes and keep the code stable until return. It must bound
the grant by the next observable event.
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

### Counted JNZ prefixes

For a repeatable body ending in INC or DEC, the emitter checks that no
earlier instruction writes the counter. Reads are allowed, including
CMP, TEST and LEA address inputs. An alias through the low 32 bits
counts as a write. ADC,
SBB, shifts and rotates through carry keep the normal loop. Plain ROL
and ROR with immediate counts are safe.

Only a live JNZ back edge can run the fast prefix. The initial counter
and operand width determine how many complete trips can run before
fallthrough. A zero distance uses the ordinary path. Clip the trip count
to the grant and reserve one complete trip for ordinary execution. All
prefix branches are therefore taken. The prefix writes register values
in instruction order, including zero extension on every 32-bit write.
It charges CMP and TEST without evaluating their dead results.

No prefix operation reads flags to compute a register value. The final
INC or DEC overwrites every arithmetic status flag except CF. For each
permitted instruction the carry output either preserves CF or depends
only on register values and an immediate. A zero-count rotate preserves
CF on every trip. Executing the last trip with the ordinary flag helpers
therefore recovers the exact final status, including when only INC, DEC
and NOT ran. Ordinary retirement still clears RF. Clock boundaries,
branch selection, byte identity and dispatch use the same host checks.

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

### Optional identity for a trusted prebuilt module

After dispatch, `emit::identity` appends a pure `matches` entry.
Pass `emit::identity_key` of the independently admitted live row and
its 64-byte buffer. The key packs byte length, instruction count,
operand width, store mode and address invariance at bit offsets 0, 8,
16, 24 and 25. The entry compares every used code byte and ignores
padding, RIP and promotion time. A module with zero or multiple rows
always declines. An exhausted emitter restores its previous `used`.

This is a compatibility check for a module the caller already trusts.
It cannot authenticate a library, authorize a memory access or replace
live code, branch and event checks.

## Direct native emission

`jit.omg::emit(code, output)` consumes a complete register block through
`admit::scan`. It returns the number of bytes written (at most 1,024).
Zero indicates refusal and leaves the output unchanged. The output
contains one x86-64 System V leaf function with the signature
`u64 (u64 iterations, u64 gpr[16], u64 flags[2])`. Provide disjoint,
aligned, writable arrays in architectural register order with RFLAGS in
`flags[0]`. The function executes 1–65,536 trips and returns that count.
Other counts return zero before accessing either array. The second
flags word is untouched.

The emitter assigns up to five distinct guest registers to RAX, RCX,
R8, R9 and R10. Even a guest RSP stays in this set. MOV, MOVZX, IMUL,
ADD, SUB, OR, AND, XOR, CMP, TEST, INC, DEC, NOT, NEG, ROL, ROR, SHL,
SHR and SAR are eligible in the forms listed under [admission](#admission).
These operations compute their data results without consuming flags.
For every status bit, the last trip either sets the bit or preserves
it throughout the entire block. Execute earlier trips without saving
flags. On the final trip, mask the host status bits after each operation
and merge them into the guest flags word following the interpreter's
undefined-flag rules. Guest flags never load into host RFLAGS.

`jit.omg::counter(code)` checks the same admission and register limit,
then requires `admit::independent` and a final DEC. It returns 0–15 for
a 64-bit counter, 16–31 for a 32-bit counter (subtract 16 for its
index), or 32 on refusal. Verify the live JNZ and its destination
separately. Limit the request to the first decrement to zero at that
width. An initially zero counter wraps before reaching zero again.

The host owns executable storage. Publish only a successful emission
through a write-then-execute mapping with no writable aliases and keep
it live through every call. Before dispatch, check the current execution
mode, fetch permissions and all live bytes, reserve the event-free
interval and exclude observers. On return, validate the count before
committing the projected state, RIP, retirement and elapsed clocks.
Use the interpreter when these conditions cannot be established.

### One or two reads with a conditional exit

`read_jit.omg::emit(code, output, plan)` accepts an entire loop through
`read_decode::admit` and uses the CPU's folded read plan. A successful
emission writes up to 1,024 bytes and a matching `Plan`. A zero result
leaves both outputs untouched. Keep the plan and code together. The
header compares or tests a 32-bit or 64-bit register against a
register or immediate and branches out on JZ or JNZ. The tail
jumps directly to the header. The body may
use up to eight distinct registers including the header operands. It
must read one or two memory operands using ADD, SUB, OR, AND or XOR
into registers. Only copies and exchanges may follow the last read.
Widths are 1, 4 or 8 bytes. Carry consumers, stores, high-byte reads
and complex operations fall back.

For each call, the host must check all live code bytes and the current
execution state and authorize a quiet interval as above. Require
alignment checking to be disabled. Compute the first linear address
with `first(plan, gpr)`, translate it through a positive read TLB hit
and authorize the complete aligned page as side-effect-free RAM. Copy
that page to the first 4,096 bytes of the snapshot. If `plan.widths[1]`
is zero, set the unused second linear base to zero and skip the second
translation. Otherwise read the little-endian
operand of `plan.widths[0]` bytes there. Pass that value and the original
registers to `second(plan, gpr, first_value)` for the second linear
address. Repeat the checks using `plan.widths[1]` and the second 4,096
bytes. Require every linear address to be canonical and each read
to fit its page. The two pages may coincide. Exclude observers and
writers including DMA for the complete interval.

Call the System V entry with
`u64 (u64 trips, u64 projection[20], const u8 pages[8192])`.
Use 16 guest GPRs, RFLAGS, two page-aligned **linear** bases in read
order and one reserved word. Limit trips to 1–16,384 and the available
clocks divided by `plan.count`. The count includes both branches and
all guest operations that folded together.

The function returns the number of complete trips. Invalid requests,
misaligned bases, an immediate conditional exit or a read outside its
page on the first trip return zero without modifying the projection.
Each later trip checks the header and each full access range again.
Only completed trips publish changed GPRs. The last memory operation
defines all status flags, which the function saves across a subsequent
failed trip. The final merge reproduces the CPU's undefined flag policy.
After validating the return count, commit the GPRs and flags, leave RIP
at the header, and charge exactly the completed trips. A short result
leaves the next comparison, exit or fault for ordinary execution.

## Limits of the proof

The source verification workflow compiles the emitted
module with Omega in a separate build step and links the generated
functions directly. There is no executable-memory allocator, runtime loader,
background compiler, platform scheduler or machine integration here.
Generated Omega shares flag semantics with the reference interpreter.
The differential test checks lowering and dispatch, while architectural
flag conformance still needs independent tests. The direct emitter's
package tests check byte templates, admission, bounds and counter
selection. Executing those templates requires separate host tests.

## Paged register dispatch

`guard.omg::executable(state)` returns the current physical instruction
address or `tlb::MISS`. It uses the same positive instruction-fetch
entry, CR3, privilege, write-protect and NXE tag as the interpreter.
A data translation cannot stand in for an executable one. Misses,
including after invalidation, must go through the normal CPU path
to preserve page-walk side effects and faults.

Before a call to the projected `run` entry, validate that the physical
page belongs to side-effect-free RAM. Pass the address, current bytes,
expected bytes, budget and count to `guard.omg::mapped`. This guard
checks the same instruction context as `ready` except that it requires
a matching paged fetch. Both the body and any fused edge must fit the
same linear and physical page. A board must also enforce its own event
boundaries and guarantee stable code for the duration of the call.

## Compiling a profiled read loop

`read_decode::generate` accepts a bounded x86-64 byte sequence from a
profile and a fresh `emit::Module`. The sequence must contain the full
guard and backward jump. It uses the regular decoder and
`read_loop::lower` with a local cache bank. A successful generation
writes Omega source for a replacement `processors/x86/read_profile.omg`.
Build in an isolated source tree and run the x86 suite there.

For sampled windows, `read_decode::prefix` uses the same decoder and
lowering to find a complete loop ending at its backward jump. It
returns zero for incomplete or unsupported loops. Pass the selected
prefix to `generate`, which rejects any extra bytes.

`read_emit::generate` also accepts an already lowered plan, header and
branch sense. Every emitted operand comes from a checked field or a
fixed template. The generated loop carries written registers in scalar
parameters. It checks the plan and header before dispatch, then reads
through the caller's current translation on every access. The runtime
supplies the retirement cost of one trip because different instruction
sequences can lower to the same plan. Partial trips, unsupported plans,
failed reads and clock refusal stay under the ordinary CPU's control.
There is no dynamic library or host service in this path.

## Selecting spans by page

Use a fresh `span_emit::Locations` and `emit::Module` for one
[page profile](../x86/page_spans.omg). Pass the exact code, linear PC
and CR3 to `span_emit::locate` in priority order. A profile can hold
sixteen entries. Repeated PC and CR3 pairs, instructions crossing a page,
unsupported code and full buffers leave the published prefix unchanged.
Call `finish_locations` and use the output only on success. Keep the module
in a private build. Its constants include instruction bytes and addresses.

The generated `contains` checks the 4 KiB page and CR3 once at window
entry and on each page crossing. On a selected page, `run` checks the
exact RIP and CR3, then the selected span checks all its live bytes.
An empty secondary decode bank is sufficient for a matching span. A
short budget, stale bytes or refused operand can still use an ordinary
cached instruction at the same RIP. A miss in both paths returns the
retired prefix to the board. All stores have the same deferred commit
rules as other generated spans.

Page selection is available only in [reserved RAM intervals](../x86/README.md#reserved-ram-intervals).
Use the default empty module for ordinary builds. The separate
`span_profile.omg` mechanism remains available for clocked CPU windows
and unselected pages. Keep its default stub when isolating this mode.

## Linking sampled spans

For offline generation, rank the admitted prefixes by observed work.
For each of the top eight, call `span_emit::promote` on a fresh module
and its matching zeroed `Profile`, passing the exact bytes, PC, CR3 and
nonzero score. Keep the same module and profile throughout the build.
Call `finish_profile` with the minimum score for both endpoints of a
link. The ordinary `append` and `finish` path is unchanged.

The generator decodes both possible exits of a conditional branch. It
links a target or fallthrough only to a different promoted PC in the
same address space and 4 KiB page. A sampled PC and CR3 select a root.
For adjacent fallthroughs of at most 96 bytes combined, the generator
emits a two-block region. One live comparison covers both intervals.
Forwarded registers, flags and RIP-relative offsets carry into the
successor. Loads use a fresh probe group after the branch. A taken
branch can commit just the head. On fallthrough, a single clock grant
covers both blocks before any register or retirement changes.

The first instruction is prepaid only on initial entry. A region reached
via a link reserves its entire cost. A failed guard or denied reservation
retries the ordinary head so a stale successor or a short deadline cannot
erase valid progress. The next link starts at the last block committed.
Nonadjacent links keep independent checks. If the generated regions and
dispatcher exceed the module capacity, publication retries without pairs.

For the `test_profiled_successor_deadlines` fixture in the x86 suite,
generate `span_profile.omg` in a private Silicon checkout with OsEmu's
`read_profile --train-chain` and these two input lines.

```text
00000000000000011074c08548c889480000000000000000000000000000000a
0000000000000009f075d28548c2894800000000000000000000000000000007
```

Run `omega build --offline --compare-tests processors/x86/build.omg`.
The generated loop should retire twelve instructions in two grants of
five and six clocks. The test also covers a taken head, a changed suffix
and deadlines that split the pair. With the same generated profile,
`try_quiet_window` can retire the pair under an existing reservation.
It must match the interpreter at the returned prefix without requesting
any additional clocks. Regenerate private profiles when updating the
CPU so the emitter and dispatcher agree on the `RESERVED` mode bit.

## Measured pairs

After discovery with `promote`, retain the same ordered rows for each
build. Use `adjacent` to enumerate candidates. Call `finish_trial` with
source index 8 and observation off for a linked baseline. A valid source
index 0 through 7 emits only that fusion. Use observation on for counters
and off for timing. Invalid candidates fail before publishing a dispatcher.

The observation build writes `cpu.register_cache.region`. A taken head
records its steps, with no continuation. A failed byte, load, budget,
canonical address or clock check records one guard before the independent
head retry. Steps from the retry are excluded. Preserve the PC, CR3 and
pair signature with the counters and set the two replay times as described
in [the scoring protocol](../../execution/ranking.md).

`measured_mask` accepts up to 128 trial records and selects the highest
positive scores up to the requested pair capacity. Ties retain source
order. `finish_measured` emits those pairs without instrumentation.
Unmatched or unprofitable pairs retain their independent span checks and
normal links. Discard the module if generation fails, including if the
selected code cannot fit.

## Compiling straight-line spans

Start at [span emission](span_emit.omg) for prefix selection, pairs and
source output. The [span decoder](span_decode.omg) checks admissible
instructions and records the last legal exit. Both paths share the same
operation limit and instruction offsets.

Call `span_emit::append` on a fresh `emit::Module` with consecutive
indices starting at zero. Pass the row count to `span_emit::finish`
and discard the module on any failure. Install the output as
`processors/x86/span_profile.omg` in a private build. Up to eight
rows can share one module. Rows with the same first eight bytes are
tried in order. Put the longest first to allow a shorter fallback.

For up to sixteen distinct first words use `append_keyed` and
`finish_keyed` instead. Rank the rows first and retain only one
per first word. The generated dispatch selects the first matching
key and returns immediately, including on refusal. It still verifies
the whole span before retirement. This mode has no fallback row for
the same key. A different suffix returns to CPU dispatch. The 64 KiB
source limit applies to both modes.

Regenerate private span modules when updating the CPU. The generated
`nominate` entry point screens new secondary decodes. It compares the
entire row on the current executable page before the instruction runs.
If only the first word matches, the CPU skips the repeated probes
until another decode is published. This can miss an optimization if
the suffix later changes back. Dispatch still checks every live byte
before running a nominated span. When several rows have the same
first word, any complete match is sufficient. Linked profiles also
require a matching PC and address space.

For a sampled window of 8–96 bytes, `span_emit::prefix` returns the
byte length of its longest admissible prefix, or zero when none
qualifies or the window is outside those bounds. A truncated final
instruction ends the search. A supported final conditional jump
is included and ends the search. Pass exactly the selected
bytes to `append`, which validates the whole row independently.

For a sampled instruction start, `span_decode::sampled_jump(pc, word)`
looks for an unprefixed short or near Jcc or relative JMP. Pack the
first instruction byte into the low byte of `word`. A valid edge
reports the possible destination including the length and signed
displacement. It does not establish that the branch ran or that the
destination is executable. A trainer can use the target to keep a
second entry into an otherwise redundant suffix. Match address spaces
when pairing samples and guard the full destination code at dispatch.

A row contains 2–24 instructions in 8–96 bytes. Each must fit the
decoder's eight-byte window. The supported subset includes 32- and
64-bit register ALU operations without carry inputs, copies, LEA,
logical shifts, ROL, ROR, INC, DEC, NOT, NEG, two- and three-operand register
IMUL and base-relative MOV and MOVZX loads with an optional scaled
index. MOV also accepts a four-byte immediate to a dword register
(B8+r or C7 /0) or a qword register (REX.W C7 /0, sign extended).
TEST may use a low byte and an immediate mask or two low bytes.
The decoder rejects legacy high-byte inputs for this path.

ADD, OR, AND, SUB and XOR can also read a dword or qword into a
register operation. CMP accepts RAM on either side and TEST accepts
a register mask. Both also accept supported immediates. Each operand
uses the current base, index and scale or the next RIP plus signed
disp32. MOV and MOVZX can also read relative to RIP. The generated
span computes RIP from the live entry and the end offset of that
instruction, including any immediate. The board must approve each
qword probe, even for CMP or TEST when a later operation replaces its
flags. A failed probe leaves all registers, RAM and clocks untouched.

A row made entirely of moves, LEA and admitted RAM transfers preserves
incoming RFLAGS. Otherwise the scanner records the last operation that
supplies a complete set of arithmetic flags in `flag_writer` (one-based).
Transfers can follow it. Shifts, rotates, multiplies and unary operations
require a later complete writer. No data operation consumes flags. When
two rows run together the last writer in either row supplies the exit
flags. If neither writes flags, the pair leaves RFLAGS untouched.
The emitter tracks register versions through aliases and combines adjacent
loads only while their base is unchanged and one RAM word covers all
requested bytes. The emitted Omega contains fixed templates and
numeric literals. No guest bytes are executed as host code.

The row may also contain one MOV to memory of 2, 4 or 8 bytes.
Capture its address and value at that instruction. MOV from a register
uses the current base, index and source registers. C7 /0 uses an
immediate, sign-extended for a qword. Its destination can also use
the RIP following the entire instruction, including the immediate. Only
register work and a final branch may follow the store. A second store
or a later load would require forwarding or rollback. Keep rows with
a store separate when chaining adjacent spans.

The write requires an existing writable TLB translation, a canonical
address and an eight-byte window in ordinary RAM outside the physical
code page. Once all other guards pass, `Clock::store_block` grants
time and writes exactly the operand width, or declines both. Under a
quiet reservation, `Code::poke` performs the write without a second
clock charge. Refusal leaves the entire row available to the CPU.

To compare a generated byte TEST and both MOV widths with single
stepping, run `test_byte_flags_in_clocked_span` with the default
profile and again after generating this profile in a private copy.
It covers both JS outcomes, shorter grants after each instruction
and a changed branch displacement after cache publication.

```sh
read_profile --spans bfffffffff49c7c0ffffffff4084c77805 84c141f6c01074f8 >span.omg
mv span.omg processors/x86/span_profile.omg
omega build --offline --compare-tests processors/x86/build.omg
```

To exercise keyed nomination with the same MOV and JS sequence, use
these three samples in place of the `--spans` command and rerun the
build after replacing the profile.

```sh
read_profile --train-wide >span.omg <<'EOF'
0000000000000000c0c749ffffffffbf00000000000000000000000000000004
000000000000000540ffffffffc0c74900000000000000000000000000000005
000000000000000ccccccc0578c7844000000000000000000000000000000006
EOF
```

To run `test_arithmetic_ram_span` with generated code, use
`read_profile --spans 833aff33048e4883c101390e77f2 480302483b448bf0`
in a private build. The first row includes three reads. Changing only
the address of the first CMP to an unmapped page must stop the whole
row, even though the last CMP supplies the branch flags.

For `test_compare_before_move_span`, generate a private module with
`read_profile --spans 4839c84889d07502`. CMP reads the old RAX,
MOV replaces it and JNE observes the original comparison. The test
checks both outcomes, a changed displacement and short clock grants
against the interpreter.

To exercise both paths in `test_indexed_copy_span`, generate the
following private profile and run the x86 comparison tests. The loop
reads a word with MOVZX, copies its low 16 bits, increments the index,
compares and branches.

```sh
read_profile --spans 410fb73c4e6641893c4b4883c1014c39c175ed >span.omg
mv span.omg processors/x86/span_profile.omg
omega build --offline --compare-tests processors/x86/build.omg
```

To exercise `test_transfer_pairs` with generated code, use
`span_emit::promote` on each eight-byte slice of the fixture after the
initial NOP. Use PCs 1, 9, 17 and 25, address space zero and scores 8,
7, 6 and 5. Call `finish_profile` with a chain limit of two and install
the generated module in the private copy. The test compares both rows
and a shorter grant with single stepping.

For `test_single_writer_branch_spans`, generate a pair with
`read_profile --train-chain` from these observations in address space
zero. The first row tests EAX, the second compares ECX with one.

```text
0000000000000000fffffff8840fc08500000000000000000000000000000064
0000000000000008f87500000001f98100000000000000000000000000000064
```

Check both branch outcomes against single stepping. Each row
requires two instructions. The combined path consumes four unless
the head branch is taken. Shorter clock grants must still stop on
the right instruction.

Use these four observations with `read_profile --train-chain` to run
`test_transfer_branch_flags` in a private generated build.

```text
0000000000000001fffffff8840fc28900000000000000000000000000000064
0000000000000009fffffff8850fd38900000000000000000000000000000063
0000000000000011fffffff8840fc98500000000000000000000000000000062
0000000000000019fffffff8850fc78900000000000000000000000000000061
```

The first two rows use the incoming ZF for both decisions. The third
row supplies a fresh ZF that the fourth row can consume. The test also
enters the fourth row directly with each value of ZF and compares with
single stepping.

After one or more data operations the row can include an unprefixed
short or near Jcc. A transfer-only row reads incoming RFLAGS or the
flags supplied by a fused predecessor. The guarded Chi series still
requires a writer inside the row for a conditional exit. Check
the full displacement against live code and require a canonical
destination when taken. Refuse before charging the clock if a guard
fails. This leaves faults and partial grants to the ordinary CPU.
The jump counts toward the 24 instructions and the deadline.

For IMUL the emitter sign extends the encoded immediate, multiplies
modulo the destination width and retains only the low product.
The one-operand forms and memory multipliers remain outside this
path. INC and DEC preserve carry on the interpreter. A compiled
row can discard that dependency because it overwrites carry before
any branch can observe it. A deadline
before that write must decline the entire row. Plain rotates use
the interpreter's count masking and discard intermediate flags.
The emitter truncates the result even when the masked count is zero
so a 32-bit destination clears its upper half. RCL and RCR consume
carry and are excluded.

To exercise these paths, generate a module with the OsEmu
`read_profile` tool in a private checkout.

```sh
read_profile --spans 486bcb80480fafca48ffc1ffc848f7d2f7db4869f1000000804801ce \
  c1c02048d3ca48d1c24801d0 >span.omg
mv span.omg processors/x86/span_profile.omg
omega build --compare-tests processors/x86/build.omg
```

The test `test_products_in_clocked_span` primes the decode cache,
then compares a complete eight-instruction window, a four-instruction
deadline and a changed final ADD with the ordinary interpreter.
The second row exercises `test_rotates_in_clocked_span`. It checks
immediate, CL and implicit counts against the interpreter, including
clock cuts after each rotate.

Repeat with `read_profile --spans 4889c84885c00f84f4ffffff 4889c84885c07c84`
for the near and short forms. The first row exercises
`test_clocked_conditional_exit` with taken and untaken branches,
two shorter deadlines and a displacement changed after warm-up.

### Checking RIP-relative reads

In a private build, generate a span with
`read_profile --spans 8b05fa0f000048833df20f0000ff75f0` and run the
x86 tests with and without that profile. In `test_rip_sample_span`,
MOV EAX reads a dword at RIP + 6 + 4090 and CMP reads a qword at
RIP + 14 + 4082. The second offset includes the sign-extended
immediate byte. Changing RAM after warm-up must change the result
and the JNE direction under both clocked and prepaid grants.

### Checking immediate stores

Generate a private row with
`read_profile --spans 85c048c705f30f0000feffffff74f1`. In
`test_rip_store_span`, TEST EAX,EAX precedes a qword store at
RIP + 13 + 4083 and JZ back to the start. The test first takes
the back edge to warm the writable mapping. With EAX changed to
seven, the clocked row must write −2, preserve the flags from TEST
and fall through. The prepaid path must leave the destination
untouched if the board refuses the write.

### Checking alignment NOPs

Use `read_profile --spans 85c00f1f8424010203049074f3` in a private
build and run `test_alignment_nops_in_clocked_span`. The block tests
EAX, skips two padding instructions and branches back on zero. The
SIB and displacement in the first NOP consume bytes even with a
noncanonical RSP. Its execution must never read the stack.

The full row needs four steps. A three-step grant must decline it
and leave the cached instruction available for ordinary execution.
The [Chi projection](../../tools/chi-translate/README.md#alignment-nops-on-x86-64)
uses the same admission check.
