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

## Selecting a native signature

Use [guest::select_native](guest.omg) for one complete interval when
the caller can handle either native signature. Keep the returned
`Native` value, the module's input mask and layout, and the source
interval with the compiled image. Bind only the matching adapter.

| Result | Native call | Effect |
| --- | --- | --- |
| `Branch` | Three integers | Next PC and any x86 arithmetic flags |
| `Word` | Three integers | Branch result and one word in the returned destination |
| `Packed` | Three integers | [Two words](../chi-provider/README.md#running-a-standalone-native-word-pair) holding a register and flags on x86 or two registers on VR4300 |
| `Register` | Three integers | One full-width GPR at `index`, optionally using one [RAM sample](../chi-provider/README.md#running-a-standalone-native-register-write) |
| `Frame` | Mutable bytes and a ticket | All effects in the [frame layout](#standalone-native-frames) |
| `Refused` | None | Continue in the existing execution tier |

A fourth input, a second write, or a branch with a wide result can
require a frame. The fallback starts with an empty builder. An attempt
to pack a result cannot leave extra expressions in a later frame.
A refused interval clears the size, input mask and layout. The selector
does not shorten the interval or grant permission to execute it.
Callers restricted to a single signature can use the explicit encoders.

Use [guest::plan_native](guest.omg) when the caller also needs the
guest instruction count or a branch destination. The plan carries the
same signature, the complete interval's `steps` (including a VR4300
delay slot), and an `exit`. A `Sequential` exit advances by the byte
length. A `Direct` exit records the taken target even when it equals
fallthrough. A `StackReturn` needs a separately guarded prediction.
Never treat the return as a direct edge. On refusal the count is zero
and the exit is empty (`Sequential`). Check the signature first.

### Selecting a native prefix

Use [prefix::longest](prefix.omg) on a window the board can already
read safely. Pass the maximum number of guest instructions, including
any VR4300 delay slot. The selector clips at a 4 KiB boundary, then
tries complete endpoints in descending order. The x86 limit is 64
bytes and 16 instructions. VR4300 accepts up to 32 aligned words.
A successful result supplies a `plan_jit` plan and the byte `length`
to bind. Zero length means refusal and clears the module output.

An early refusal need not end the search. For example, a rotate
preserves some incoming flags. A following ADD replaces those flags,
so the complete pair can use the same lowering as an exact interval.
The installed runtime offers [prepare_prefix](../chi-runtime/README.md)
for this case. Keep exact interval selection when the endpoint is known.

On the captures below, compare stopping at the first refused x86
instruction with selecting the longest admitted prefix. Both stop at
a control transfer. With Omega `b1ab54eb47a`, a forward scan trying
each complete endpoint independently agreed with every selection.

| Capture | Steps before first refusal | Steps in longest prefixes | Longer selections | Previously empty |
| --- | ---: | ---: | ---: | ---: |
| Alpine boot | 200,645 | 334,277 | 17,101 | 5,376 |
| Alpine file | 6,222 | 6,765 | 173 | 163 |

These are sums over overlapping samples. They do not estimate runtime
speed or the fraction of a boot executed natively. All 12,288 VR4300
samples matched the existing descending search with an eight-word
budget. The selected wire bytes matched exact lowering on both ISAs.

### Signature selection on captured code

Using Omega `b1ab54eb47a`, decode up to 16 complete x86 instructions
within the first 64 captured bytes on the same page. Extend through
accepted straight prefixes and stop on refusal or a branch. For the
[post-boot VR4300 samples](../../processors/mips/vr4300/README.md),
try up to eight words, shortening by one word until accepted. Compare
each selection against the explicit encoder with the same signature.
The table counts the final choice per sample. Sizes sum Chi bytes only
for the compact forms, compared with native frames for the same inputs.
The Register and Load columns split `Native::Register` by whether it
needs a RAM sample. Samples can overlap and include single instructions.

| Capture | Refused | Branch | Word | Register | Load | Packed | Frame | Frame bytes for compact cases | Compact bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Alpine boot | 15,368 | 8,362 | 1,709 | 4,432 | 4,057 | 4,340 | 67,939 | 77,208,629 | 26,868,271 |
| Alpine file | 762 | 315 | 30 | 142 | 118 | 182 | 2,571 | 2,589,258 | 919,252 |
| LZ77 | 0 | 0 | 774 | 299 | 0 | 222 | 2,801 | 4,115,276 | 1,063,563 |
| N64NICCC | 482 | 314 | 106 | 282 | 202 | 31 | 2,679 | 2,274,612 | 427,356 |
| Cube | 3,241 | 111 | 0 | 196 | 4 | 0 | 544 | 551,007 | 113,532 |

Each selected module matched the explicit encoder byte for byte,
including its input mask. No accepted native frame lost coverage.
This measures admission and wire size. It excludes compilation,
execution and the cost of finding a prefix.

## Standalone native branch example

Use Omega `b1ab54eb47a` with its matching library on Linux x86-64.
The [example](native/main.omg) emits twenty-seven Chi modules and compiles
them in memory through one `CompilerInvocation` session. Each call
to [prepare](../chi-provider/compile.omg) returns an image and its
description together. The host uses the system
[installer and call interface](native/installed.omg) to execute the
examples and retire each placement. It exercises an x86 SUB and JNZ
and a VR4300 BEQ whose ADDIU delay slot overwrites a branch input.
It also runs an x86 CMP and JNZ and a VR4300 BEQ with a NOP delay
slot. All four use the [native branch adapter](../chi-provider/README.md#running-a-standalone-native-branch).
The example checks short clock grants, stale tickets, changed code and
that a modified description fails the realization digest check.

Build the compiler and `libomega_compiler.so` from the same trusted
checkout. The dynamic loader must find this library when the application
starts. The image digest cannot authenticate the compiler or establish
an export signature. From Silicon's root with `OMEGA_ROOT` pointing
to the checkout, run the following.

```sh
(cd "$OMEGA_ROOT" && cargo build --release -p omega -p omega-compiler-cabi)
export OMEGA_LIBRARY_ROOT="$OMEGA_ROOT/source/library"
export PATH="$OMEGA_ROOT/target/release:$PATH"
export LD_LIBRARY_PATH="$OMEGA_ROOT/target/release${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
ulimit -s 131072
omega build --offline --build-dir build/native-branches tools/chi-translate/native/build.omg
build/native-branches/native_branches
```

Exit zero means all twenty-seven checks passed. Exit 1 means the compiler
session did not open. Exits 2 through 5 identify failures in
SUB, ADDIU, CMP and NOP order. Exits 6 through 8 identify the first three
[frame checks](#standalone-native-frames) below in table order. Exit 9 identifies the
[table loop](#a-native-table-loop). Exits 10 through 12 identify the
copy, store and overflow examples. Exit 13 checks a predicted near
return and refusal on an unexpected successor. Exits 14 through 17
cover x86 LEA then NOT, x86 MOV from RAM then NOT, VR4300 LW and
VR4300 DADDIU. Both loads overwrite the base register. Exits 18 and
19 check x86 ADD then XOR and VR4300 ADDIU then SUBU. Exits 20 through
26 repeat checks 6 through 8 and 10 through 13 with the
[fixed word frame](../chi-provider/README.md#installing-a-fixed-word-frame).
Exits 27 and 28 repeat the word checks with a group of three x86
entries and a group of eight VR4300 entries. Requesting a missing
fourth x86 export must fail without publishing any offsets.
Exits 29 through 31 check [series](native/series_check.omg) with an
x86 forward guard, dependent VR4300 word loads and a deferred x86
CALL. Each example also declines one run before publication.
The application grants only compiler invocation, page memory and process exit. Both emulators keep
their existing execution paths.

For separate compilation, select `native` or `nativeXX` in
[emit_guest](block/main.omg), with two hexadecimal digits for the
destination register. Both use exactly three public `u64` arguments
and one `u64` result for `native_call::invoke_u64_3`. Supply the GPRs
in ascending order of the set bits in `Module.input_mask`, followed
by zeros. More than three inputs decline. The existing six-argument
exports remain separate.

- `guest::encode_native_branch(out, isa, pc, code, false, 0)` has the
  same result as `branch` and requires no register write.
- With `true, destination`, use the [word branch result](#conditional-branches-with-one-word-write).
  A VR4300 comparison selecting one or zero already fits the signed
  word representation. A general 64-bit write still declines.

```bash
printf '\x83\xe8\x01\x75\xfb' | build/guest/emit_guest x86 1000 native00 > sub.chi
omega build --offline --build-dir build/compile tools/chi-translate/compile/build.omg
build/compile/compile_chi native < sub.chi > sub.elf
```

### Compiling several word frames together

Use [group::encode](group.omg) when two to eight independently guarded
blocks of the same ISA are ready at once. For each range, pass the
start PC and the half-open byte interval within a shared capture.
The ranges need not be contiguous. They retain the same admission
rules as [guest::encode](guest.omg), including page and delay-slot
checks. If any interval fails or the combined wire exceeds 64 KiB,
both the returned count and the output size are zero.

Compile the occupied bytes once. Keep the returned layout for each
range in order. The combined module has no single register layout.
The first export is `main`. The remaining names run from `aux1`
to `aux7` in order. All entries share the frame type, index
constants and input expressions. Each has its own body and locals.
The [group example](native/group_check.omg) shows how to install the
image and use the [word adapter](../chi-provider/README.md#installing-a-fixed-word-frame).
A group saves installations. It still needs a separate validation,
call and retirement decision at each entry.

### Installing a series in one image

Use [group::series](group.omg) for two to eight frames sharing a
single grant and retirement decision. Supply the exact guest bytes,
including any gap skipped by a forward branch. Select `Read` or
`Store` for a straight sequence. The x86 `Fallthrough` and `Forward`
paths require the corresponding first branch outcome. A prefix
selected during training must be clipped to its final end offset
before calling this encoder. A single frame, trailing bytes, invalid
cut or oversized module returns an empty plan and no image bytes.

The result is a [series plan](../../execution/chi_series.omg) with
layouts in export order. Keep it with the module from that call.
Bind a plan ending in a copy or store with `install_store` and all
other plans with `install`. A guarded path can end in either kind.
Run the [installed examples](native/series_check.omg) to check
both publication and refusal. The complete byte range, including
skipped bytes, must still match at publication.

### Installing a VR4300 cluster

Use the same Linux x86-64 compiler, library and stack limit as the
[branch example](#standalone-native-branch-example). From Silicon run

```bash
omega build --offline --build-dir build/native-cluster tools/chi-translate/cluster/build.omg
build/native-cluster/native_cluster
```

The [cluster example](cluster/main.omg) compiles four blocks together.
The [adapter](../chi-provider/native/cluster.omg) borrows a word slice
for processor and cache state and a separate byte slice for RDRAM.
The [build plan](cluster/build.omg) selects the installed entry through
Omega's verified function field. Only the two slice descriptors and
one integer reach the provider. Keep the placement live until the last
call finishes. A verified image still needs a trusted compiler and the
matching export signature.

The program checks short buffers, an invalid slot, a masked block and
short and oversized budgets. A register loop retires four trips in one
call. A second loop stores in its branch delay slot, returns to the
board with a dirty page and leaves nine steps unused. A load followed
by JR checks the loaded value and the delay-slot result. An unaligned
store checks that the branch retires, the delay slot remains pending
and the original target survives.

The [cached loop](../../processors/mips/tiers/README.md#repeating-a-cached-byte-loop)
checks a partial copy across a cache line, resumption and dirty writeback
on a load. Exits 41 through 45 identify the miss, resume, eviction, budget
and read watch checks respectively.
The counted copy checks resumption after a short grant with forward
overlap (exits 46 and 47). It also compares 4,096 combinations of
source offset, destination offset and completed trips with a loop
that copies one byte at a time. Exits 48 through 51 identify retirement, registers,
dirty bits and cache contents.
Exits 52 and 53 check two victims that set the same bit in different
bitmap words. An eviction to the code page must stop the loop after
one trip. An eviction to page 64 leaves the code on page zero intact
and allows the remaining five trips. Both must report the writeback.

Exit zero means all checks passed. Exits 1 through 5 identify generation,
compilation, installation, entry resolution and retirement failures.
Exits 10 through 15 identify the guards, store, load, register loop,
partial retirement and delay-slot state respectively.
The host also runs the first three blocks separately. Exit 16 means a
single-block result disagreed with the expected PC, work count,
register value or memory effect.
Exit 17 checks a branch-likely instruction with an annulled slot and
a taken branch with a completed slot.
A final module copies a byte, halfword and doubleword with a JR and
a store in its delay slot. Exit 18 checks uncached RDRAM. Exit 19
checks refill, cached writes and dirty tracking.

For a pool, keep one verified [Member](../chi-provider/native/cluster.omg)
per live placement, in board registration order. Pass the entire slice
to `invoke_pool` with the shared state buffer, RDRAM and packed grant.
Bits 8 and 9 select the image. Bits 0 through 5 select a local block.
The budget remains in bits 16 through 47. All other bits must be zero.
Use the selected image's block validity mask and the board's ordinary
preparation and commit calls, including commit on a zero-step bailout.
Finish all calls and flush pending state before releasing any placement.
The single-image adapter still accepts only local grants.

The example keeps two images live. Slot zero of one image stores,
then slot zero of the other loads the same word. Exit 30 means a
malformed request changed state or returned work. Exit 31 checks the
two-image transfer and exit 32 selects the fourth member of a test
slice that reuses those two verified entries.

### Continuing across installed VR4300 blocks

Use [continuation::invoke](../chi-provider/native/continuation.omg)
when the board owns an exclusive interval across multiple calls.
The initial grant must already stop before the next event or timer
interrupt. The state buffer, execution mode and translations must
stay under that board's control throughout the interval. Use
ordinary pool dispatch if the board must poll after every block.

Implement `Routes` on the board's validated table. Compare the full
successor PC and return a zero minimum on a miss. On a hit supply
the exact image, slot, current validity mask and the minimum
instruction count for this block. Exclude retired slots. The
`selected` callback records the accepted transition before the call.
It may update dispatch counters and slot selection only.

The adapter subtracts retired work from the original grant. It stops
on a dirty RDRAM page, bailout, miss, invalid slot, insufficient
remaining budget or zero progress. Commit once with the returned
total, even on a bailout. The last delay-slot position is relative
to the full interval. A successor that retires no delay slot keeps
the earlier position. The board still processes dirty pages and
exception state before another grant.

The [installed test](cluster/chain_check.omg) crosses from a load
image to a store image. Exits 33 and 34 check budget and mask refusal
and stopping after an uncached write. Exit 35 checks a fault before
the next instruction retires. Exits 36 and 37 check a fault in the
next delay slot, including the saved target and earlier completed slot.

### Cost of compiling a cluster

Compile only the helpers that the decoded blocks can call. The table
shows one Linux x86-64 run on Omega `b1ab54eb47a`. Each cell for time
is the median of six fresh compiler processes on one CPU including
startup, excluding installation and execution. Each process consumed
a previously emitted Chi module.

| Synthetic input | All helpers, bytes | Selected, bytes | All helpers, ms | Selected, ms |
| --- | ---: | ---: | ---: | ---: |
| Register loop | 16,114 | 2,061 | 1,478 | 73.5 |
| Two register blocks | 17,519 | 3,466 | 1,579.5 | 95 |
| Store on exit | 16,724 | 13,263 | 1,594 | 1,378 |
| Load on exit | 16,876 | 11,482 | 1,604 | 682.5 |

The register loop contains ADDIU, BNE and NOP. Use a fixed set of
entries for each comparison. Changing the number of blocks or
introducing a memory operation can dominate compilation time. Measure
whole launches separately, including selection, installation and the
time spent outside translated code.

#### Specializing the access widths

Compare the selected helpers at `3a777fb` with the same helpers after
limiting each to the widths used in the cluster. Use the shared
release compiler from Omega `b1ab54eb47a`. Time six fresh processes per
input and version on CPU 4 in balanced order. Compare the emitted
image to the same version's reference after each run. The host also
ran compiler builds. The cgroup recorded no throttled periods. Times
are median wall milliseconds for compilation, including startup.

| Input | Earlier bytes | Specialized bytes | Earlier ms | Specialized ms |
| --- | ---: | ---: | ---: | ---: |
| SW | 13,354 | 11,294 | 1,534 | 1,026.5 |
| LW | 11,573 | 10,155 | 780.5 | 689 |
| LBU and SB | 17,076 | 13,004 | 1,929.5 | 1,158 |
| LHU and LW | 11,789 | 10,913 | 750.5 | 734 |
| LD and SD | 17,044 | 14,041 | 1,902.5 | 1,037 |

In each input the middle instruction is BNE to a target outside
the cluster. Put the last operation in the delay slot. Use ADDIU
first in the two single-access cases. Register-only code emitted the
same 2,152 bytes. The small difference for LHU and LW needs more
samples to establish a speedup.

In a private LZ77 replay, select four blocks after boot and compile
one cluster. Alternate the two builds for 12 launches each. Median
selection, compilation and installation time fell from 2,129 to 1,437 ms. The
active interval after installation took 12.75 and 12.19 ms respectively.
All recorded bytes outside the timestamps matched. Compiling these
blocks synchronously still costs more than the work in this interval.

### Standalone native frames

Select `nativeframe` in [emit_guest](block/main.omg), or call
`guest::encode_native_frame` to retain the layout alongside the image.
This form returns several full-width results from one invocation.
Use Omega's `native_call::invoke_mut_bytes_u64` with private mutable
scratch and a nonzero `u64` token. The first argument uses the same
536-byte little-endian representation as the
[hosted byte frame](../chi-provider/README.md#installing-a-byte-frame).
The second argument is returned on success. A short buffer returns
zero before reading or changing any guest data. The token is only a
return value. The owner must separately verify the current binding,
code bytes, permissions, grant and any memory sample before execution.

[frames.omg](native/frames.omg) checks the following fixed cases in
the standalone runner. The first three check a 535-byte view against
all 536 original bytes and then exercise the full grant. All seven use
the [native frame adapter](../chi-provider/README.md#running-a-standalone-native-frame).
A refused board write or checked overflow must leave guest state unchanged.

| Case | Guest effects |
| --- | --- |
| `wide` | x86-64 ADD, CMP and JNE update RCX, arithmetic flags and RIP |
| `pair` | VR4300 DADDIU, BEQ and DADDIU update v0 and v1, testing v1 before the delay slot |
| `load` | VR4300 LD and DADDIU use a staged doubleword and replace the address register |
| `copy` | x86-64 MOV from RAM and MOV to RAM copy a doubleword through EAX |
| `store` | VR4300 SH writes the value before BNE and a delay slot that replaces the source |
| `checked` | VR4300 ADDI declines on overflow or feeds a following DADDIU |
| `ret` | x86-64 RET accepts a stack sample only at the predicted guest target |

### Compiling frames at runtime

[guest::plan_jit](guest.omg) has the same plan and adapter contract as
`plan_native`. It keeps the compact signatures unchanged. For a frame,
the entry calls two private Chi machines to read and write little-endian
words. Both check the full slice length and offset before accessing
the eight bytes. The entry still refuses a short buffer before any call.
No helper is imported or installed separately.

Use `plan_native` to inline the byte accesses for ahead-of-time builds.
On the seven examples above, the shared code saved compilation time
but could cost a few nanoseconds per invocation. The standalone runner
uses `plan_jit`. To compare both paths, change only the planner in
[native/main.omg](native/main.omg). Time `backend::prepare` separately
from image installation and execution. These are medians from three
processes per path on one Linux x86-64 CPU with an optimized Omega
`b1ab54eb47a` compiler and one session per process.

| Example | Inline compile (ms) | Shared compile (ms) |
| --- | ---: | ---: |
| wide | 3,489 | 118 |
| pair | 1,575 | 68 |
| load | 534 | 61 |
| copy | 432 | 67 |
| store | 1,694 | 67 |
| checked | 1,702 | 62 |
| ret | 394 | 63 |

Repeating the [capture scan](#signature-selection-on-captured-code)
with both planners preserved accepted lengths, signatures and layouts.
The 76,534 frames took 353,246,945 Chi bytes inline and 242,045,181
with shared helpers. These totals include repeated guest intervals.

For a smaller compilation check, split each capture into eighths and
take the first frame at or after each boundary. All 40 compiled and
installed with shared helpers. Omega rejected one nine-instruction
inline Alpine boot frame while checking a byte conversion. On the
39 paired blocks, the compiler took 62.99 s total inline and 4.11 s
with helpers in one pass. The 536-byte results matched for 16 input
patterns per pair. For the remaining block, independent register
arithmetic and CMP flag calculations matched all 16 results. The
comparison excludes board dispatch, memory validation and clock costs.

### A native table loop

The eighth example emits [a complete loop](lookup.omg) from the recurrence
in [read_loop::fold_table](../../processors/x86/read_loop.omg). The public
Chi machine takes two read-only byte slices followed by one `u64`. Use
`native_call::invoke_bytes_bytes_u64` with the exact input range, a table
of 256 little-endian words and the initial accumulator. The private
machine carries its byte index through tail transitions. Its precondition
is `index <= data.length` and its decreasing measure is `data.length - index`.

For nonempty input the low 32 bits of the result hold the accumulator
and bits 32 through 39 hold the final table key. All higher bits are zero.
A short table with nonempty input returns all ones. Empty input always
returns the initial value unchanged. Check the input length first.

The [standalone test](native/table_check.omg) compares 131,072 calls
with the x86 worker. It covers every length from 1 to 4,096, two data
and table seeds, varied starting accumulators and both 1,024- and
1,028-byte tables. It also checks empty input and a 1,023-byte table.

This module implements one operation selected by the existing
[guarded read loop](../../processors/x86/windows/guarded.omg).
A caller remains responsible for recognition, live code checks, RAM
translation and clock reservation. Pass only the bytes covered by
complete trips, excluding any qword padding in the board view.
Keep the last partial trip and architectural flags in the exact walker.

### Reusing expressions during native compilation

Three-argument exports bind reused wrapping integers to Chi locals.
This keeps the compiler from expanding each use of an arithmetic
result independently when deriving x86 flags. Expression IDs still
refer to the input rows, while the emitted module assigns separate
IDs to references to the locals. The mutable frame and scalar formats
use different type IDs for wrapping integers.

With Omega `1eae9b3c090` on Linux x86-64, compile the following four
modules with and without those locals. Use the same compiler executable
for both sets. Here the compiler was built in release mode with Rust
optimization level 0 for iteration speed. The absolute compile times
depend on this choice. Measure the size of the exported `main` symbol
with `readelf --dyn-syms`.

| Input bytes | ISA | Selector | Before (bytes) | With locals (bytes) |
| --- | --- | --- | ---: | ---: |
| 83 e8 01 75 fb | x86 | native00 | 1,120 | 368 |
| 48 39 c8 75 fb | x86 | native | 720 | 304 |
| 10 22 00 03 24 21 00 01 | mips | native01 | 112 | 112 |
| 10 22 00 03 00 00 00 00 | mips | native | 48 | 48 |

Use PC `1000` for the x86 inputs and `ffffffff80000000` for VR4300.
Across six interleaved builds per variant per input on one pinned CPU,
median user CPU seconds for `omega chi compile-provider` changed from
23.938 to 0.929 for subtraction and from 16.306 to 0.549 for comparison.
The two VR4300 cases took 0.305 and 0.149 seconds before, 0.290 and
0.161 seconds after. Other compiler jobs shared the machine and the
container was CPU throttled. These figures measure compilation only.
Repeated builds matched both the ELF and description within each
variant. A separate differential run checked 1,048,576 native calls
per variant for each of the subtraction and delay-slot cases.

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
| x86-64 | Up to 16 instructions within 64 bytes accepted by [the scanner](../../processors/x86-translate/admit.omg). Register MOV, low-byte and word MOVZX, base-relative LEA (including a scaled index), RIP-relative LEA, and wide ADD, SUB, OR, AND, XOR including supported group-1 immediates. Dword writes clear high bits. | Use `x86_with_flags` for live arithmetic flags and register CMP or TEST. Use `x86` only when the arithmetic flags are dead. |
| VR4300 | Up to 32 aligned instructions. NOP, ADD, ADDI, SUB, DADD, DADDI, DSUB, ADDU, ADDIU, SUBU, LUI, SLL, SRL, SRA, DSLL, DSRL, DSRA, DSLL32, DSRL32, DSRA32, SLLV, SRLV, SRAV, DSLLV, DSRLV, DSRAV, SLT, SLTU, SLTI, SLTIU, DADDU, DADDIU, DSUBU, AND, OR, NOR, XOR, ANDI, ORI, XORI. | Check execution mode and instruction eligibility. Use the [overflow guard](#checked-vr4300-arithmetic) for checked arithmetic. |

A RIP-relative LEA uses the address immediately after that instruction.
The projector adds the sign-extended disp32 to that PC with 64-bit wrap.
A dword destination then clears the upper half. For example, at PC
0x1000 the bytes `48 8d 05 f8 ff ff ff 74 f7` set RAX to 0xfff before
testing the incoming ZF. Bind the image to its original PC. Regenerate
it after moving the block, even when the machine bytes still match.
| R3000A | Up to 32 aligned instructions (`r3000a`, `r3000a_load`, `r3000a_branch`, `r3000a_load_branch`, `r3000a_copy_branch`). 32-bit zero-extended NOP, ADDU, ADDIU, SUBU, LUI, SLL, SRL, AND, OR, NOR, XOR, ANDI, ORI, XORI; guarded LB/LBU/LH/LHU/LW with authentic 1-cycle load-delay slot (and cancellation); guarded SB/SH/SW copy; 32-bit BEQ/BNE with register delay slot. | Stage/commit via `Silicon/processors/mips/r3000/chi_frame.omg`. Keep exception and hardware-horizon boundaries outside the block. |

With `x86_with_flags`, a nonzero `arithmetic_flags.index` identifies the
[status expression](status.omg) for the last flag writer. Replace only
RFLAGS bits `0x8d5` (CF, PF, AF, ZF, SF, OF) with its value. A zero ID
means preserve the arithmetic flags for a copy-only block. The ordinary
`x86` and `vr4300` calls never allocate this expression. CMP and TEST
produce flags without marking a GPR as written. A carry consumer such
as ADC still refuses the entire block. The caller handles retirement,
including RF and any interrupt shadow.

With `x86_with_flags`, register IMUL (`0F AF`, `6B`, `69`) can precede a
later instruction that replaces all arithmetic flags, such as CMP. Chi
multiplies the source by the old destination or the sign-extended
immediate and keeps the low 32 or 64 bits. Dword results clear the
high half. The projection rejects a live IMUL flag result, a memory
source, and the one-operand form that also produces a high half.

The same later-writer rule applies to 32-bit and 64-bit register INC,
DEC and NEG. INC and DEC preserve the incoming carry, so a following
branch cannot use them as the last flag writer. NOT preserves all flags
and can still end a block.

The Chi path accepts register TEST on low bytes with either an immediate
mask (F6 /0) or a second byte register (84 /r). Both operands contribute
only their low eight bits. SF comes from bit 7. For example, `40 f6 c7 10`
tests bit 4 of DIL. Dropping REX would select BH, so the scanner rejects
that encoding. Memory TEST and the legacy high bytes remain unsupported.

Chi also accepts TEST AL,imm8 (`A8`). For example, `a8 80 74 fc`
branches back to TEST when bit 7 of AL is clear. The high 56 bits of
RAX have no effect on the flags.

For 32-bit and 64-bit register operands, the Chi scanner accepts
four-byte immediates in ADD, OR, AND, SUB, XOR, CMP and TEST. This
includes the accumulator encodings, group 1 (`81`) and TEST (`F7 /0`).
The decoder sign extends the immediate for qword operands. For
example, `49 81 e1 00 00 00 80` keeps bits 31 through 63 of R9.
The same operation on R9D clears the high half. Memory operands,
ADC and SBB still refuse the projection.

Register MOV with a four-byte immediate also works in Chi projections.
Use B8+r or C7 /0 for a dword write that clears the high half. With
REX.W, C7 /0 sign extends the same immediate to 64 bits. For example,
`bf ff ff ff ff` produces 0x00000000ffffffff in RDI and
`48 c7 c7 ff ff ff ff` produces 0xffffffffffffffff. Neither changes
flags. The ten-byte MOV with an eight-byte immediate exceeds the
per-instruction limit. A guarded read cannot sample memory ahead of
a MOV that changes its base or index. Start a new part at that read.

### Captured guest code

[guest.omg](guest.omg) accepts a complete byte slice, its guest PC
and an execution ISA. Call `guest::encode` with a fresh or reusable
`wire::Module`. A successful result supplies `bytes[..size]` and
`layout` as described below. Failure clears size, input mask and
layout. Fall back at the start PC. Only submit bytes from a single
4 KiB page. Verify boundaries, mapping, identity, register mode and
event grants independently before execution.

The [command-line tool](block/main.omg) reads one raw block through
EOF. Give the start PC as one to sixteen hexadecimal digits without
a prefix. The output contains the Chi wire bytes alone. Embedders
should use the library to retain the exact layout with their entry.

```bash
omega build --offline --build-dir build/guest tools/chi-translate/block/build.omg
printf '\x48\x39\xd8\x75\xfb' | build/guest/emit_guest x86 1000 > build/compare.chi
printf '\x15\x28\xff\xfe\0\0\0\0' | build/guest/emit_guest mips ffffffff800010bc > build/branch.chi
```

* `x86` accepts a canonical x86-64 start and fallthrough. Supply up
  to 64 bytes of body followed by an optional two- or six-byte Jcc
  or a two- or five-byte relative JMP.
  The scanner tries the whole body before interpreting a suffix as
  a branch. Live arithmetic flags are always requested.
* `mips` accepts up to 32 big-endian VR4300 instruction words at an
  aligned PC. Include the delay slot with a trailing BEQ, BNE, J or JAL.
* `taken` projects a [VR4300 taken path](#vr4300-taken-paths) with
  two branches. This mode requires a host that can discard the frame
  on a guard exit. It cannot be combined with a part number.

The applicable register, read, computed store and copy contracts below
still apply. A branch with an unsupported predicate or slot rejects
the whole block. Exit 1 indicates an output error, 2 invalid arguments
or empty, unreadable or oversized input, and 3 a refused projection.
The tool has no compiler or native loading authority.

### Single-register providers

Use `guest::encode_register(out, isa, start, code, index)` when the
host accepts scalar calls and the entire block writes just one GPR.
For example, the first command computes RAX from RAX and RCX with
LEA and NOT. The second computes VR4300 r2 from r3 with DADDIU
and XORI. The selector is `gpr` followed by two hexadecimal digits.

```bash
printf '\x48\x8d\x44\x88\xf8\x48\xf7\xd0' | build/guest/emit_guest x86 1000 gpr00 > build/address.chi
printf '\x64\x62\x00\x01\x38\x42\x12\x34' | build/guest/emit_guest mips 1000 gpr02 > build/increment.chi
```

The only export is `main`. It always takes six `u64` arguments so
that one provider slot can serve blocks with different input counts.
Pack the registers selected by `out.input_mask` in increasing register
order, using the values at entry. Pass zero in the unused trailing
slots. Use the returned `u64` for the requested register. Keep the
index and input mask with the original bytes. The frame layout stays
empty. The lower-level `wire::encode` keeps its compact signature.

The encoder rejects a second destination, a different destination,
VR4300 r0 as output, a change to arithmetic flags, a branch, any
memory operation or too many arguments. Fall back before updating
guest state. A successful export still requires admission and a
matching provider contract. The caller checks the live instruction
bytes and grant, advances the PC, and retires the block including any
x86 RF or interrupt-shadow handling. Neither emulator enables this
path by default.

On Linux x86-64 with Omega `9d2ca9d19f4`, a host check used the
component description and loader APIs from Omega's
`source-rust/application/tests/provider_wx_acceptance.rs`. Each
description must bind the admitted Psi and the exact native image.
For the two examples above, a constant MOV and a six-input VR4300
XOR chain, the loader returned the expected values on 65,536 input
vectors per block. Unused arguments were varied to check that they
had no effect. A second check used `omega run` with
`CompilerInvocation` and `ProviderLoader` to compile the first
example, call it with RAX 10 and RCX 7, replace its provider with
the second example and call it with r3 set to 10. The two results
were `0xffffffffffffffe1` and `0x123f`.

This check used host-supplied descriptions. The Omega compiler
service at that revision emits native bytes alone. It does not
return the verified description required for installation. The
loader also declines a mutable frame as a scalar operation.
Omega `5d17b5137d5` returns both outputs together. See the
[live host check](../chi-provider/README.md#running-a-live-installation)
for the complete installation and replacement sequence. The VR4300
single-register entry uses register lowering directly. The full exporter
continues to select memory and branch projections.

### Scalar providers with one RAM sample

Use `guest::encode_load(out, isa, start, code, index)` for a straight
block with one guarded read and exactly one destination GPR. The
selector is `load` followed by the destination in two hex digits.
The first example loads EAX through RAX and RCX, then inverts EAX.
The second sign-extends a VR4300 word at r2 minus four and XORs r3
into r2.

```bash
printf '\x8b\x44\x88\xf8\xf7\xd0' | build/guest/emit_guest x86 ffffffff81001000 load00 > build/indexed.chi
printf '\x8c\x42\xff\xfc\x00\x43\x10\x26' | build/guest/emit_guest mips ffffffff80000000 load02 > build/load-xor.chi
```

Keep `out.layout` from the API with the image. The CLI writes only
the Chi bytes. Bit 16 of the x86 input mask or bit 32 on VR4300
identifies the sample. It follows up to five live GPRs in the same
six-argument signature. Pad unused arguments with zero. For example,
the x86 mask is `0x10003` and the first three arguments are the
incoming RAX, RCX and sample. The VR4300 mask is `0x10000000c` and
the arguments start with the incoming r2, r3 and sample.

The [provider adapter](../chi-provider/README.md#one-ram-sample)
checks the effective address against the incoming registers. The
board owns access checks and supplies the sampled value in guest
byte order. Additional GPR writes, live flag writes, stores, branches
and more than six inputs require another execution path.

### Two word results in one scalar

Use `guest::encode_words(out, isa, start, code, low, high)` for a
straight register block whose entire output fits in two 32-bit words.
It uses the same six arguments as `encode_register`. The selector is
`words` followed by two hexadecimal digits each for low and high.

| ISA | Low 32 bits | High 32 bits |
| --- | --- | --- |
| x86-64 | Zero-extended destination register | Arithmetic flags masked by `0x8d5`. Specify high index 00. |
| VR4300 | First sign-extended destination | Second sign-extended destination |

For example, ADD EAX, ECX followed by XOR EAX, EDX writes EAX and
the arithmetic flags. ADDIU r2, r3, 1 followed by SUBU r4, r2, r5
returns r2 in the low word and r4 in the high word.

```bash
printf '\x01\xc8\x31\xd0' | build/guest/emit_guest x86 1000 words0000 > build/alu.chi
printf '\x24\x62\x00\x01\x00\x45\x20\x23' | build/guest/emit_guest mips 1000 words0204 > build/pair.chi
```

[words.omg](words.omg) checks the final expression for each output.
It recognizes an explicit low-word mask on x86 and the mask followed
by the signed word conversion on VR4300. An unrecognized expression,
extra output, memory access or branch declines the block. No register
is truncated based on its sampled value. Keep the selected indices
with the image and use [bind_words and run_words](../chi-provider/README.md#two-word-results).
When executing inside a VR4300 Tier 1 block, use the
[active block adapter](../chi-provider/README.md#retiring-a-straight-prefix-on-vr4300)
to check the lifted operations and remaining grant.

### Two full-width results

Use `guest::encode_dual` with a mutable pair of modules. One projection
produces two scalar images with identical layouts and parameter order.
Even inputs used by only one output occupy the same position in both.
Failure clears both modules' sizes, input masks and layouts.

The first result is the lowest numbered written register. The second
is the other register or the x86 arithmetic flags. Use this path for
two full-width effects that cannot be packed into one word pair.
A single guest-order RAM sample may follow the GPRs. All inputs together
must fit in six arguments. A branch, store, overflow check or third effect
declines the block.

For example, ADD RAX,RCX followed by XOR RAX,RDX produces RAX and
arithmetic flags. LD r2,0(r3) followed by DADDIU r3,r2,1 produces two
full-width registers. Select each output with the same bytes and PC.

```bash
for part in 0 1; do
  printf '\x48\x01\xc8\x48\x31\xd0' | build/guest/emit_guest x86 1000 "dual$part" > "build/alu$part.chi"
  printf '\xdc\x62\x00\x00\x64\x43\x00\x01' | build/guest/emit_guest mips 1000 "dual$part" > "build/load$part.chi"
done
```

Compile and verify both images before [binding the pair](../chi-provider/README.md#two-full-width-results).
Neither image alone represents the whole block.

### VR4300 word multiply and divide

Use `guest::encode_hilo` for one MULT, MULTU, DIV or DIVU followed
by zero or more MFHI or MFLO instructions. Keep the aligned interval
on one page and at most 32 instructions long. The
[scanner](../../processors/mips/vr4300/hilo.omg) rejects reserved
fields and any other operation. For example, multiply r3 by r2,
then copy LO and HI to r2 in that order.

```sh
printf '\x00\x62\x00\x18\x00\x00\x10\x12\x00\x00\x10\x10' | build/guest/emit_guest mips ffffffff80001000 hilo > build/hilo.chi
```

The six-argument provider returns a pair of words packed into a u64.
Inputs follow the usual increasing GPR order with r0 represented by a
literal zero.

* MULT multiplies the entire first operand by the sign-extended low
  35 bits of the second operand. MULTU uses two zero-extended low
  words. Both return the low 64 bits of the product.
* DIV and DIVU operate on the low words. The remainder occupies the
  upper half and the quotient the lower half. DIV uses unsigned
  magnitudes so the minimum signed word divided by -1 wraps safely.
  For a zero divisor the provider preserves the dividend as remainder
  and returns -1 as quotient, except that DIV returns +1 for a negative
  dividend. The actual division always uses a nonzero denominator.

The [host adapter](../chi-provider/README.md#vr4300-word-multiply-and-divide)
verifies the live code, separates the halves, sign extends both and
applies the last copy to each GPR. A repeated copy can leave the Chi
bytes unchanged. Bind the entire interval to a fresh image identity
even in this case.

### VR4300 single-precision multiply

Use `guest::encode_mul_s` with one aligned big-endian MUL.S. For
example, the following operation reads f1 and f2 and writes f1
when FR is set.

```sh
printf '\x46\x02\x08\x42' | build/guest/emit_guest mips ffffffff80001000 muls > build/muls.chi
```

The operation uses the six-scalar ABI. Pass the unsigned binary32
magnitudes of FS and FT in the first two arguments, zero extended.
Both must be normal. Pass zero for the other four. The input mask
is 3 regardless of the register numbers. The image computes the
48-bit significand product exactly with integer operations and
rounds to nearest with ties to even.

Bit 63 of the result indicates an inexact product. Check **all**
remaining bits against the inclusive range `0x00800000..0x7f7fffff`
before narrowing. A wrapped exponent must cause a retry. The
[host adapter](../chi-provider/README.md#vr4300-single-precision-multiply)
selects registers, applies the sign and handles FCR31. Bind the
original bytes even if different registers produce identical code.

### Branches on incoming x86 flags

A frame can end with Jcc after a flag-preserving body, including an
empty body. In this case `frame::reads_flags(layout)` is true. Supply
the original RFLAGS in `Control.flags` and call `frame::stage_control`.
It places the arithmetic bits in input word 17. The RAM sample still
uses word 16. The original `stage` rejects a frame that needs flags.
A series stages the current private flags, including changes made in
a preceding frame. Neither form writes back flags for a transfer-only
body. The scalar branch interface still needs a local comparison.

```sh
printf '\x89\xc8\x74\xfc' | build/guest/emit_guest x86 1000 > build/mov-jz.chi
```

This example zero extends ECX into RAX and jumps to the beginning
when the incoming ZF is set. A Linux x86-64 check with Omega
`9d2ca9d19f4` ran this frame, a load before JGE, a store before JB
and a standalone near JNE for all 65,536 low flag values. The checks
included both store acceptance and refusal. The four images matched
262,144 reference results.

On the same 106,207 Alpine boot samples, allowing incoming flags
increased the number of accepted sequence starts from 63,569 to
63,918 and the total prefix steps from 442,710 to 443,704. Of these
samples 645 had longer prefixes and none had shorter ones. This
counts overlapping opportunities, excludes standalone branches and
does not measure emulator speed.

### Conditional branches with a scalar result

Use `guest::encode_branch(out, isa, start, code)` for a conditional
branch whose block has no GPR writes or memory effects. Both paths
must finish within the same grant. The operation takes the same six
arguments as the [single-register call](#single-register-providers).

```bash
printf '\x39\xc8\x72\xfc' | build/guest/emit_guest x86 ffffffff81001000 branch > build/cmp.chi
printf '\x10\x22\x00\x03\x00\x00\x00\x00' | build/guest/emit_guest mips ffffffff80000000 branch > build/beq.chi
```

The x86 example compares EAX with ECX and jumps back when EAX is
below ECX. A local comparison or test must provide the flags. Both
addresses pass the 48-bit canonicality checks in [branches.omg](branches.omg).
The result stores bits 0–47 of the next RIP in bits 16–63, leaving
the low 16 bits for the arithmetic flags. This encoding requires
48-bit canonical addresses.

The VR4300 example tests r1 against r2 and executes a NOP in the
delay slot. The result is the full 64-bit PC after the slot. A
missing slot or one that writes a GPR declines the export. The
[branch adapter](../chi-provider/README.md#conditional-branches)
checks the grant and writes back the result.

For an estimate of how often this shape occurs, use eight live
bytes per sampled instruction from Alpine long mode. Start at
the sampled PC. Decode one instruction and include an immediately
following short or near Jcc only if it also fits in the sample.
Submit that exact interval to `encode_branch`. From 106,207 samples
over 6.95 billion startup steps, 5,871 short and 558 near pairs
encoded successfully. Another 2,484 near pairs had an incomplete
displacement and were excluded. The file workload yielded 232 short
and 21 near pairs from 4,120 samples. These are opportunities at
sampled PCs. They do not measure invocation rate or speedup.

### Conditional branches on a RAM sample

For x86 CMP or TEST against RAM followed by Jcc, select
`guest::encode_test_branch(out, start, code)`. This uses the same
packed RIP and arithmetic flags. The sampled value follows the live
GPR arguments. Keep the emitted layout with the provider and use
[the guarded adapter](../chi-provider/README.md#branches-after-a-guarded-read).
Reject a noncanonical successor, a register write or a store.

```bash
printf '\x48\x83\x3d\x00\x00\x00\x00\xff\x75\xf6' | build/guest/emit_guest x86 ffffffff81001000 testbranch > build/mem-cmp.chi
printf '\x85\x14\x81\x74\xfb' | build/guest/emit_guest x86 ffffffff81001000 testbranch > build/mem-test.chi
```

The first pair compares the qword at start + 8 with −1. The
second tests the dword at RCX + RAX × 4 against EDX. Each needs
two steps and jumps back to the first instruction when taken.

From each sampled Alpine PC, scan the available bytes (at most
64, clipped to the current page) for a short or near Jcc. Try the
exact prefix ending at each candidate until the first successful
`encode_test_branch`. Of 106,207 boot samples, 741 produced a
provider, including 39 fixed addresses. Of 4,120 file samples,
42 produced one. These samples overlap existing frame coverage.
They measure eligibility only.

### Conditional branches with one word write

Use `guest::encode_word_branch(out, isa, start, code, destination)`
or append two hexadecimal register digits to `branch`. For example,
subtract one from EAX and jump back if nonzero, or compare r1 with
r2 before incrementing r1 in the VR4300 delay slot.

```bash
printf '\x83\xe8\x01\x75\xfb' | build/guest/emit_guest x86 ffffffff81001000 branch00 > build/count.chi
printf '\x10\x22\x00\x03\x24\x21\x00\x01' | build/guest/emit_guest mips ffffffff80000000 branch01 > build/slot.chi
```

The scalar holds the register value in bits 0–31, arithmetic flags
in bits 32–43 (zero on VR4300), and a signed byte displacement in
bits 44–63. Add this displacement to the address after the entire
interval, including the delay slot. A fallthrough uses zero. An
x86 near displacement outside −524,288 through 524,287 declines
export. Both x86 destinations must also be canonical. All admitted
VR4300 BEQ and BNE displacements fit, including the adjustment for
the delay slot.

Admission requires exactly one written register, no memory effects
and a final expression proving zero extension on x86 or word sign
extension on VR4300. Use the [word branch adapter](../chi-provider/README.md#branches-with-one-word-write)
to check the live grant before retiring the result.

Repeat the eight-byte Alpine sampling check above, trying each of the
16 destination indices until one succeeds. The startup trace admitted
313 short and seven near pairs out of 106,207 samples. The file trace
admitted five short pairs out of 4,120 samples. The eight-byte window
excludes 2,484 and 80 incomplete near pairs respectively. These counts
only cover a single instruction followed immediately by a Jcc.

### Conditional branches after a guarded read

The memory instruction can also set the flags. For example,
`33 05 00 00 00 00 75 f8` reads a dword at the entry PC plus six,
XORs it into EAX and jumps back if the result is nonzero. Select
`loadbranch00` and reserve two instructions. A VR4300 load and
branch still require at least three steps including the delay slot.

Use `guest::encode_load_branch(out, isa, start, code, destination)`
or `loadbranch` with two hexadecimal register digits. The first
example reads EAX through RAX and branches on TEST. The second
loads r2 through r2, branches on the loaded word and executes a NOP
in the delay slot. Each branch returns to the load for a nonzero word.

```bash
printf '\x8b\x40\x04\x85\xc0\x75\xf9' | build/guest/emit_guest x86 ffffffff81001000 loadbranch00 > build/read-jcc.chi
printf '\x8c\x42\xff\xfc\x14\x40\xff\xfe\x00\x00\x00\x00' | build/guest/emit_guest mips ffffffff80000000 loadbranch02 > build/read-bne.chi
```

The result uses the same word, flags and signed PC delta as
`encode_word_branch`. The input follows the [sampled load](#scalar-providers-with-one-ram-sample)
convention. Preserve `out.layout` with the image. The examples use
input masks `0x10001` and `0x100000004` respectively. Both expect
the incoming base followed by the sample and four zero arguments.
The [adapter](../chi-provider/README.md#branches-after-a-guarded-read)
checks the original base before replacing it. Extra register writes,
stores, missing delay slots and results that cannot fit in the
word representation decline the export.

For the eight-byte Alpine samples above, decode the first instruction
and try each prefix ending two to six bytes after it, up to the end of
the sample. Use the destination of the sole GPR write from the frame
projection. The exporter accepted a prefix at 98 of 106,207 startup
samples and two of 4,120 file samples. The window excludes longer
blocks. This counts possible entries, without checking dynamic memory
permissions or measuring how often the board could use them.

### Dependent RAM reads

When a later read needs a register produced by an earlier instruction,
try [sequence::plan](sequence.omg). It finds up to eight read-only
frames on one guest page. The x86-64 input must pass the
[span scanner](../../processors/x86-translate/span_decode.omg) in
4–96 bytes with at least two instructions. The host checks every
bound byte. A TEST and Jcc can form a four-byte frame. Source
profiles still need a full eight-byte key. A relative JMP needs no
flag writer. A conditional exit can read a local result or the
[incoming flags](#branches-on-incoming-x86-flags) after transfers. A
partial flag writer still needs a later full replacement. Every part
must also pass the frame encoder.

A VR4300 input can have up to 32 words. Only the last frame
may branch. A branch and its delay slot stay together.

For a sample of unknown length, call `sequence::longest(isa, start, code)`
before choosing the bytes to install. This host-side search clips the
window to the page and the ISA limit. On x86 it tries successively
shorter legal exits. A store after a pair of reads and a comparison
can leave the prefix through the comparison usable. On VR4300 it
keeps each successful frame and stops at the first complete branch
and slot. A branch without its slot can leave a shorter prefix
ending before the branch.

Check that `count` is in 1–8. Bind only the first `ends[count - 1]`
bytes and use the selected plan's step count. Derive any branch
target from those bytes. Keep the remaining bytes outside that
binding. A zero count means no match.
The CLI's `part0` through `part7` still require the exact selected input.

For example, at PC 4092 the bytes `85 c0 75 fc` test EAX and jump
back when nonzero. Select `part0` for the whole pair. At the same PC
`8b 03 8b 08` loads EAX through RBX and ECX through the new RAX.
Use `part0` and `part1` on the same four bytes. In both examples the
board must grant two steps and compare all four bytes before entry.
Moving the start one byte later forces a page crossing and neither
pair qualifies.

Each cut is the longest supported prefix at an instruction boundary.
A zero count declines the entire capture, even if a shorter prefix
could run. The planner does not search alternative partitions. On
success, `ends[i]` is the exclusive byte offset of part `i`. Encode
each slice with `guest::encode` at its own starting PC. Bind it to
`layouts[i]` and the exact original capture. For example, load RAX
from [RBX], then load RCX from [RAX], compare and branch.

```bash
printf '\x48\x8b\x03\x48\x8b\x08\x48\x39\xc1\x75\xf5' > build/pair.bin
build/guest/emit_guest x86 1000 part0 < build/pair.bin > build/first.chi
build/guest/emit_guest x86 1000 part1 < build/pair.bin > build/second.chi
```

The optional selector takes `part0` through `part7`. Pass the whole
capture each time. An absent part or a refused plan returns 3 with
empty output. Without a selector the original single-frame contract
applies, including its support for guarded writes.

[chi_series](../../execution/chi_series.omg) implements the register
and binding checks below. Give `install` the trusted plan, bytes, key
and decoded taken target (zero if absent). It checks the structure
without decoding the instructions again. Keep the returned nonzero
ticket, immutable providers and slot together. Tickets are local to
one slot. Never switch slots during a run. Use the normal dispatch
invalidation hooks on its binding. Only the host calls the providers.

1. Revalidate all code bytes, mappings and execution state. Check a
   grant for `steps` original guest instructions, including the final
   branch and any slot, before attempting the first part.
2. Make private copies of the registers and control. Set the control
   fallthrough to the end of the entire capture. For each part, use
   the current private registers to resolve any sample address,
   require already translated side-effect-free RAM and stage its
   exact value. Invoke that part and commit into the private copies.
3. On any refusal discard both copies and retry at the original PC.
   Publish results, retirement and time only after every part passes.
   This path excludes stores, MMIO, page walks and any access that
   could change state on a failed attempt.

Call `begin` with the live bytes, grant and original registers. Pair
each `stage` with one provider call and one `accept` using the same
frame buffer. The next operand depends on `run.registers`. Keep the
CPU, mapping, timing grant and memory stable throughout. If any host
check fails, abandon the run. On success, `publish` rechecks the key,
ticket and live bytes before copying results. It consumes the run and
returns the guest step count, or zero on refusal. The board still
owns all ISA guards, cycle accounting and retirement.

### Guarding an x86 fallthrough

When the first instruction is a short or near Jcc, try
[sequence::fallthrough](sequence.omg). A successful plan sets
`guard_first`. It includes the branch and a body selected by
`including_store` with at least two instructions. The body must fit
in seven frames and 23 steps. The ordinary single-page and 96-byte
limits include the branch. Pass only the selected prefix to each
`fall0` through `fall7` invocation.

```bash
printf '\x74\x0e\x89\xc8\x75\xfa' > build/guard.bin
build/guest/emit_guest x86 1000 fall0 < build/guard.bin > build/guard.chi
build/guest/emit_guest x86 1000 fall1 < build/guard.bin > build/body.chi
```

Here JZ guards MOV EAX, ECX and JNE back to the entry. Bind the
**body's** final target (the entry PC here) with `install`, or
`install_store` for a body ending in a deferred write. Grant all
three instructions before starting. Stage the first frame with
incoming flags and no RAM sample. Call `accept` before resolving any
body address. Only the PC immediately after JZ allows the next frame.
On a mismatch discard the run and retry at the original JZ without
charging steps or time. A pass leaves the private control fallthrough
at the end of the whole capture. Publish only after the body passes
all the same checks as an unguarded sequence.

### Following a taken forward branch

When a short or near Jcc usually jumps forward within the capture,
try [sequence::forward](sequence.omg). The plan includes the Jcc,
then starts the body at `ends[0] + guard_skip`. The displacement
must be positive. Keep the whole prefix, including skipped bytes,
within 96 bytes on one page. Compare it again at publication. A
backward edge needs a separate binding. A zero displacement can
use [fallthrough](#guarding-an-x86-fallthrough).

```bash
printf '\x75\x02\xcc\xcc\x89\xc8\x75\xf8' > build/forward.bin
build/guest/emit_guest x86 1000 jump0 < build/forward.bin > build/guard.chi
build/guest/emit_guest x86 1000 jump1 < build/forward.bin > build/body.chi
```

Here the first JNE jumps over two INT3 bytes. Bind all eight bytes.
The two providers receive the two-byte branch at 0x1000 and the
four-byte body at 0x1004. Only the taken edge can continue, with
three steps reserved and a final target of 0x1000. On a guard miss,
retry at 0x1000 so the interpreter can deliver the trap in order.
As with `fall0` through `fall7`, each `jump0` through `jump7` selector
requires the exact prefix and a nonempty corresponding part.

### Comparing before a conditional exit

Both edge selectors can start with one register CMP or TEST followed by
a short or near conditional jump. The first frame reads registers and
returns flags and the successor. It cannot read memory, write a register
or change the board. Its `guard_offset` locates Jcc within the frame.
An initial Jcc using live flags still has offset zero and costs one step.

```bash
printf '\x83\xfe\x07\x77\x02\x89\xc8\x89\xca\x74\xf5' > build/compare.bin
for part in jump0 jump1 fall0 fall1
do
    build/guest/emit_guest x86 1000 "$part" < build/compare.bin > "build/$part.chi"
done
```

Here CMP ESI,7 and JA form a five-byte guard. Both plans bind all 11
bytes. On JA the body starts at byte 7 and the grant covers four guest
steps. On fallthrough the body starts at byte 5 and the grant covers
five steps. The final JE targets the start of the capture. The private
flags from CMP must reach JE even though neither intervening MOV sets
flags. A wrong edge abandons the private run before any body access.
The caller retries at CMP. The 24-step cap includes both guard steps.


### One write after dependent reads

Use `sequence::including_store` to consider a single write in the last
frame. Inspect the last layout of a nonempty plan. If `copy` is false
and `store_width` is zero, use the read-only path above. Otherwise
keep exactly the selected bytes. Rebuild the plan from those bytes
with `sequence::store_plan` or export each frame with `save0` through
`save7`. Both require the entire input to end in a frame with a write.
No later memory operation or intermediate branch can be part of the plan.

1. Bind with `chi_series::install_store`. Keep the same exclusive grant,
   code, mappings, register state and provider ownership as for reads.
   Call `begin` and run all preceding frames with `stage` and `accept`.
2. Stage the final frame and invoke it once. For a copy, the original
   sample word must remain intact. For a computed store, the frame
   supplies both address and value. Call `publish_store` directly
   with the live bytes and the same frame buffer. Calling `accept`
   on this frame invalidates the run.
3. The adapter checks the ticket, bytes, control outputs and register
   count before asking the board to write through
   [CopyDestination](../../execution/chi_frame.omg). Apply the
   [single-write guards](#one-deferred-copy), including code aliases.
   A refusal must leave RAM, devices and clocks unchanged. The run
   is consumed either way. A successful write publishes all register
   and control results. Retire exactly the returned step count once.

For example, VR4300 can load a pointer with LW, read a halfword at
that pointer with LHU, then write it with SH. The first frame
produces the address for the second. The destination can still
refuse the write without exposing the pointer or the halfword.

### Register PUSH and POP on x86-64

A register POP gets its own frame. Read eight bytes at the incoming
RSP and use the verified sample when staging the call. The next frame
sees RSP advanced by eight, except that POP RSP replaces the increment
with the loaded value. Register PUSH is a final computed store. It
writes eight bytes at RSP minus eight and publishes the new RSP only
if the board accepts. PUSH RSP stores the original pointer.

For example, at PC 4092 use the four bytes `41 59 5c 54` with
`save0`, `save1` and `save2`. POP R9 and POP RSP read two adjacent
qwords. The last PUSH uses the newly loaded RSP for both the value
and the address calculation. Check the destination independently of
the source range. A refusal discards both reads and the stack change.
Preserve all flags. Guard ordinary RAM access, stack mode, canonical
addresses and alignment checks before any access. On any doubt,
return to the CPU for exact exception ordering.

Only the 64-bit register forms with at most one REX prefix qualify.
This excludes immediate and memory operands, word-size overrides and
returns. The source profile emitter still rejects stack operations.

### Direct near CALL on x86-64

An unprefixed E8 with a signed 32-bit displacement ends a series.
The last frame stores the address immediately after CALL as a qword
at RSP minus eight. Its only GPR output is the decremented RSP.
A successful call preserves the flags at entry to that frame.

For example, at PC `0x1000` pass `48 89 d0 e8 f8 ff ff ff` to
`save0` and `save1`. The first frame copies RDX to RAX. The second
stores `0x1008` and branches to `0x1000`. Bind the exact signed target
with `install_store`. A different successor, including an unexpected
fallthrough, must fail before the destination receives a write.
Reject a second store or any instructions after the transfer.

Validate the guest mode, stack permissions, canonical addresses,
alignment and event horizon as for PUSH. Only use this path when
ordinary long-mode CALL has no other effects such as a shadow-stack
write. The target must be canonical. Fetch its code under a fresh
execution guard. The ordinary CPU handles indirect and far calls,
prefixed calls and any refusal.

### Guarding a near RET on x86-64

An unprefixed C3 can end a read-only series. Give it a separate frame
with one qword sample at the current RSP. A successful frame advances
RSP by eight, preserves RFLAGS and sets guest RIP to the full sample.
No guest address is a host call target.

For example, `41 5c 41 5d c3` at 0x1000 restores R12 and R13 before
returning. Use `part0`, `part1` and `part2` to emit the frames. Each
read uses the RSP produced by the previous frame. To emit the final
operation alone use `emit_guest x86 1004 nativeframe` with the one
byte C3 as input.

Bind a predicted canonical guest target. Check the mode, stack
address, permissions, alignment, ordinary RAM access and full clock
grant. Exclude shadow-stack checks and any other return effects the
frame cannot model. Supply a fresh, side-effect-free sample even when
the preceding CALL was translated. The layout requires an unconditional
successor. A different sample, even one equal to fallthrough, fails
the target check before publication. On refusal resume the interpreter
at the original PC with the original RSP. Use the normal CPU for any
prefix, immediate adjustment or far return.

Repeat the [alignment NOP scan](#alignment-nops-on-x86-64) with the
same captures and Omega `ceac1c1f222`. Compare Silicon `d7d90c3` with
the RET translation. Sum the guest instruction counts of all selected
prefixes, including the final branch.

| Capture | Samples | Accepted before → after | Instructions before → after | Longer prefixes |
| --- | ---: | ---: | ---: | ---: |
| Alpine boot | 106,207 | 66,769 → 67,187 | 455,379 → 462,538 | 6,648 |
| File replay | 4,120 | 2,018 → 2,040 | 7,596 → 8,120 | 502 |

No prefix shortened. Replanning the exact intervals reproduced every
frame and instruction count. These counts measure static eligibility.
They omit address validation, event limits and target prediction misses.

### Alignment NOPs on x86-64

The value scanner accepts `90` and `0F 1F /0` with at most one
operand-size prefix and up to eight bytes per instruction. PAUSE,
prefetches and REX-prefixed exchanges stay outside this rule. An
addressing form adds no sampled input. Each NOP still occupies an
instruction and advances RIP by the whole encoding.

Try `9066900f1f842401020304488d0500000000` with
`emit_guest x86 40`. Three NOPs put the LEA at 0x4b, and the result
in RAX is 0x52. For a mixed block, use
`4883c1014c39c10f1f8424010203047501` at 0x1000. Inserting the NOP
after CMP keeps the flags live for JNE. The four-step block chooses
0x1011 or 0x1012.

On the Alpine samples, run `sequence::including_store` at each
sampled PC on up to 64 bytes. Recheck the selected prefix with
`sequence::plan` or `sequence::store_plan` according to its final frame.
With Omega `ceac1c1f222`, the number of accepted
starts rose from 66,007 to 66,769 of 106,207 during boot and from
1,967 to 2,018 of 4,120 during the file replay. No earlier prefix
became shorter. These are sampled opportunities. They do not
measure retired steps or predict a speedup.

### Logical register shifts and rotates on x86-64

The Chi path accepts 32-bit and 64-bit NOT and can lower SHL, SHR,
ROL and ROR with a count of one, an immediate byte or CL. Request
flags for these operations. Mask counts to five or six bits according
to operand width. A dword SHR starts from the low 32 bits, even if the
input register held a larger value.

SHL and SHR with a fixed nonzero masked count can supply the final
arithmetic flags, including for a following branch. CF comes from the
last bit shifted out. For a count of one, OF records the change of
sign. For other counts Silicon clears OF. As in the CPU, AF is cleared
and SF, ZF and PF come from the result. A masked count of zero or a
count in CL still requires a later full flag writer. Rotates also need
a later writer because they preserve some flags.

For example, SHL EAX,33 followed by JB uses the original bit 31 of
EAX to choose between `0x1000` and `0x1005`.

```bash
printf '\xc1\xe0\x21\x72\xfb' | build/guest/emit_guest x86 1000 > build/carry.chi
```

Omega `77866a57abc` produced a 320-byte native entry for this block.
A local Linux host compared it to the CPU over 65,536 inputs. Three
more runs covered SHL R9,63 with JB, SHR RAX,1 with JO and SHR EAX,31
with a register copy. All four matched on all GPRs, flags, successor
and retirement.

For ROL and ROR both the count and its complement are masked.
A count of zero keeps the operand value, with the usual clearing
of high bits on a dword write. RCL and RCR still require incoming
carry and remain unsupported.

For example, shift EAX by CL, compare EAX with ECX and branch below.
The return PC is either `0x1000` or `0x1006`. JB and JAE use CF
directly to select the differing bits of the two PCs.
JE and JNE use ZF the same way. This avoids an extra condition
over the entire flag expression at the branch.

```bash
printf '\xd3\xe8\x39\xc8\x72\xfa' | build/guest/emit_guest x86 1000 > build/shift.chi
printf '\xd3\xc8\x48\xd3\xc1\x48\x39\xc8\x75\xf6' | build/guest/emit_guest x86 1000 > build/rotate.chi
```

The second example rotates EAX right and RCX left by the incoming
CL before comparing RAX and RCX. With Omega `77866a57abc`, the native
compiler accepted this block with a 560-byte entry. A local replay of
65,536 inputs matched the CPU for all GPRs, flags, successor and
retirement. The same check passed for three more blocks covering
immediate, implicit and masked-zero counts. These checks exercise
the optional compiler path. Default dispatch is unchanged.

### Adjacent x86 fields

`x86_fields` and the guest encoder can share a sample across two
or more byte and word MOVZX loads. The loads must cover exactly
two, four or eight bytes without gaps or overlap. All addresses
use the same original base plus displacement, with no index. A
load into the base must be the last read. Unrelated register work
can occur between reads. The ordinary `x86_load` entry point still
requires a single load.

Supply one little-endian sample of the indicated width at the lowest
displacement. Require stable ordinary RAM for the entire range and
exclude watches, alignment faults, page crossings and any observable
intermediate access. The encoder shifts and masks each field in
guest instruction order. Bind the sample to one Chi parameter at
the first read. Subsequent fields reuse that value even when an
intervening instruction changes an unrelated register. See the
[Alpine measurements](../../execution/ranking.md#reading-adjacent-fields-during-alpine-decompression).
For example, read bytes one and zero into
ECX and EDI, then the word at offset two into EAX, replacing the
original base.

```bash
printf '\x0f\xb6\x48\x01\x0f\xb6\x38\x0f\xb7\x40\x02' | build/guest/emit_guest x86 1000 > build/fields.chi
```

In a local OsEmu experiment a 22-instruction Alpine decompression
span dropped from six native calls to three. The first pair of bytes
shared a word, the stack mask occupied a qword, and three table
fields shared a dword. Two other captured spans dropped from four
calls to two. The host still validated code, page translations, clock
budget and each RAM input before publishing any results.

For the 22-instruction span, compile the parts ahead of time through
Omega `f5c43d11c34` and compare a private Linux loader with its own
ordinary path. Trigger it at the original PC, check the first 32
accepted results against ordinary execution and run the rest
natively. Over 50,000,007 replay steps, each enabled run completed
704 checked and 11,506,572 native steps. A separate verify-only run
checked 9,163,682 steps. Its single-step fallback changes how often
the dispatcher encounters the original PC.

| Replay build | Ordinary median ms | Native enabled median ms |
| --- | ---: | ---: |
| Six calls | 477.128 | 471.179 |
| Three calls | 492.183 | 462.629 |

Use CPU 4 and four balanced orders repeated four times. The timer
includes opening and closing the shared libraries and execution. It
excludes checkpoint I/O and compilation. All 64 output checkpoints
matched the ordinary reference byte for byte. There were 91 throttled
periods. The ordinary paths varied by more than the difference between
the two enabled runs. Treat these as integration measurements. The
private loader and profile are outside the default emulator builds.

### Choosing which blocks to run

The 22-instruction case above saved time with a specialized adapter.
Promoting every supported read-only span made the same replay slower.
These private experiments use OsEmu `506c454`, the wide profile from
[direct selection](../../execution/ranking.md#direct-selection-by-first-word),
and Chi modules from Silicon `463aebf`. Restore the decompression cut at
step 171,000,010. Use the same timer and checkpoint comparison as above.
The stock launcher does not load these providers.

For each selected row, emit the parts separately, compile to Linux
x86-64 with Omega `f5c43d11c34` and resolve all entries before use.
Keep code, PC, execution mode, RAM and grant checks on the live path.
Count the first 32 accepted sequences against the single-step reference.
Collect a separate verification run with that check on every acceptance.
Do not count those instructions as native. Check the complete output
checkpoint in both modes.

| Adapter | Native steps out of 50,000,007 | Ordinary ms | Enabled ms | Runs per mode |
| --- | ---: | ---: | ---: | ---: |
| One span, installed sequence | 11,506,572 | 485.576 | 584.986 | 16 |
| One span, specialized transfers | 11,506,572 | 488.093 | 457.483 | 16 |
| Fourteen spans, return to CPU | 26,225,663 | 473.055 | 773.394 | 8 |
| Fourteen spans, direct continuation | 29,103,382 | 470.779 | 889.547 | 8 |

Each pair of rows used balanced orders on CPU 4. The first pair had
zero throttled periods and the second had one. The specialized adapters
use the planner's masks to generate direct register assignments. The
fourteen rows covered all read-only candidates, using eighteen native
images. The remaining row performed a copy. Returning to the CPU means
trying its quiet window after each accepted sequence. Direct continuation
tries the next selected PC first, under the remaining grant. Both wider
builds checked 4,802,955 steps in verification mode. They saw no native
steps at the before-modules, module-startup, file or services cuts.

To distinguish dispatch overhead from compilation, use Callgrind on
the first 5,000,000 steps, including restore and checkpoint output.
Use OsEmu `24a9eca` or later for `host_cost --dynamic`. In the direct
continuation trial, enabling the providers raised total host instructions
from 2,595,111,765 to 2,870,300,586. Shared objects including the loader
and providers accounted for 61,734,990 instructions in the enabled run.
Most of the increase was in the host executable.

For a separate selection trial, cache a PC nomination when publishing a
decoded instruction to the secondary bank. Keep live validation on entry.
Screen each candidate separately in the same executable. Repeat the
best candidates in balanced order. With only the longest span selected,
the median fell from 475.810 to 459.553 ms over 16 runs per mode. The
first five million steps took 2,599,110,596 and 2,497,542,527 host
instructions respectively. The timing set had 226 throttled periods.
This result supports measuring each promotion against its own fallback.
It does not establish an end-to-end boot speedup.

### Extending a table read

Try a longer sequence before promoting a short table lookup. On the
same cut, the seven instructions at 0x359c9dd require two native calls.
Starting at 0x359c9d4 adds a stack read and MOV EDI,1. Ending after
the JE at 0x359c9fe adds MOVZX, byte TEST and the branch. The first
16 bytes compute a table address. The next 28 bytes use a single
four-byte sample at that address. Both versions still need two calls.

With PC nominations, measure each version alone against its own host
with providers disabled. Use the 50,000,007-step replay above and
16 balanced trials per mode. The short sequence handled 1,921,164
native steps and took 518.586 ms against 484.208 ms. The longer one
handled 3,292,092 and took 503.589 ms against 492.130 ms. All 64
checkpoints matched and there were no throttled periods. On the first
five million steps, total host instructions went up by 8,868,447 for
the short sequence and down by 9,186,099 for the longer one. Neither
timing supports enabling the sequence by default.

A second trial reused the provider buffer and copied fewer registers
after verification. Its median was 510.559 ms against 507.676 ms. The
previous host in that trial took 505.508 ms against 486.004 ms. All
64 checkpoints matched with six throttled periods. The new host's
ordinary path slowed down. The smaller gap alone does not show a gain.

### One guarded RAM input

`x86_load(builder, tag, start, body, tail)` requires a base-relative
MOV, MOVZX or supported arithmetic read from memory. Register operations may precede
and follow the load. [scan_guarded](../../processors/x86-translate/README.md#optional-leading-ram-load)
rejects a prefix that writes the base or index, including a 32-bit alias.
Each read accepts a base, an optional index multiplied by
1, 2, 4 or 8, and a signed displacement. The address expression
and the frame adapter both use the incoming registers, even when the
destination replaces the index. A zero `load_scale` means there is no
index. A RIP-relative read instead sets `layout.fixed_address`. The
projector stores the full linear address in `layout.displacement`,
using the PC after the entire instruction, including an immediate.
Keep base, index and scale at zero. Check this address with the
same RAM guards. The value must be sampled again on each run.
Displacement-only SIB and address-size overrides still decline.
For MOVZX the caller reads just one or two bytes as specified by
`load_width`. A 64-bit destination still receives the zero-extended
byte or word. The legacy high-byte registers are excluded.
The arithmetic forms read a dword or qword. ADD, OR, AND, SUB and XOR
write the register operand. CMP accepts either operand order and TEST
accepts a register mask. Both can compare or test RAM against an
immediate with the instruction’s sign extension. Only the arithmetic
flags change for CMP and TEST. The RAM value occupies input 16 and
never appears in the register write mask.
Pass an empty tail for a straight block, a short or near Jcc or a
relative JMP. `vr4300_load(builder, tag, start, words)` accepts LB, LBU, LH,
LHU, LW, LWU or LD with supported register operations on either side.
The prefix must preserve the base register. Neither entry point admits
another read, a store or a merge load.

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

The prefix tests in [tests.omg](tests.omg) include an x86-64 ADD
before a stack load and a VR4300 DADDIU that saves a value derived
from the base before LW replaces it. The delay slot uses the saved
result. In a separate Linux check, the corresponding 3,409-byte and
2,366-byte Chi modules compiled through Omega `f5c43d11c34`. The two
native entries passed 65,536 calls each, including both branches,
x86 carry and zero checks and VR4300 sign extension. These tests
use prechecked samples outside the emulators.

### Branch exits

A nonzero `successor.index` names a wrapping `u64` expression for the
next guest PC. For conditional exits the [branch builder](branches.omg)
uses a predicate and a Chi `Select` between two constants. A direct
jump returns one constant. Each branch expression has
the guest PC and instruction index of the branch as its origin.

* `x86_branch` takes the register body and a separate final jump byte
  slice. Unprefixed Jcc accepts all 16 short and near conditions. It
  uses the last flag writer or incoming flags. JMP accepts EB rel8
  and E9 rel32, including an empty body. It preserves the body's flags
  and sets `layout.unconditional`. Commit then requires the decoded
  target even if the provider returned a valid fallthrough. The branch
  PC, fall-through and target must all be canonical. Test both outcomes
  against the live code and mapping contract before chaining.
* `vr4300_branch` takes 2–32 words ending in BEQ, BNE, J or JAL and
  a supported register operation or NOP in the delay slot. BEQ and
  BNE compare the registers before the slot. Both outcomes publish
  the slot’s writes, even if the slot replaces a branch operand.
  J and JAL take the upper 36 bits of the target from the slot PC.
  JAL writes the jump PC plus eight to GPR 31 before the slot, which
  may read or replace that link. The successor applies **after** the
  slot. With `layout.unconditional` set, commit requires word 66 to
  equal the decoded target. Only conditional branches can also return
  fallthrough. Enter outside a pending branch and guarantee
  uninterrupted execution through both instructions. Indirect jumps,
  branch-likely instructions and memory slots require
  normal execution.
* `vr4300_load_branch` takes 3–32 words. The body before the branch
  must pass `vr4300_load`. The rest follows `vr4300_branch`,
  including its slot rules. Check the load and reserve the full interval
  before execution. A load in the slot or a second load anywhere in the
  block rejects the whole projection. A taken back edge must repeat the
  guards and obtain a fresh sample. This API cannot read MMIO, predict
  device status or skip elapsed clocks.

The straight-line entry points leave the successor ID zero. On refusal,
discard the whole block, including the prefix. There is no implicit
control transfer inside a Chi expression.

For example, this JAL has DADDIU v0,ra,1 in its delay slot.

```sh
printf '\x0c\x00\x04\x11\x67\xe2\x00\x01' | build/guest/emit_guest mips ffffffff80000080 > build/link.chi
```

The native frame returns `0xffffffff80000089` in word 35 (v0),
`0xffffffff80000088` in word 64 (ra) and `0xffffffff80001044` in
word 66 (successor).

### Exporting one result

[wire.omg](wire.omg) packages a projected value in one public `main`
machine using [Omega's CHI v1 layout](https://github.com/CathedralOS/Omega/blob/136d5c274a5/source-rust/subsystems/compiler/chi/wire/encoding.md).
Give `encode` a caller-owned `Module`, exactly the occupied expression
rows from one fresh projection, the input count before compaction
and the ID of a wrapping u64 result. For register-only projections
use 16 for x86 and 32 for VR4300. Add one for a sampled operand.

On success use `bytes[..size]`. Supply a public u64 argument
for each set bit of `input_mask` in increasing bit order. Names
`r00` through `r32` refer to original parameter indices. A constant
projection has no parameters. The encoder keeps all rows, including
inputs to calculations outside the chosen result. It preserves
generator PCs and operation indices under a common `guest` tag.
The parameter limit is 31 after compaction to leave a slot in a
32-parameter calling policy for the dispatch table.

A missing or forward reference, unsupported row or literal, excessive
argument count or full 64 KiB output fails with size and mask zero.
Discard the buffer on failure. Only export the projection subset.
The consumer must still decode, admit and check types and contracts.
The module cannot update other registers, flags, clocks or memory.

Build the [Linux example](example/main.omg) with the same compiler
as above and run it from the Silicon root.

```sh
omega build --offline --build-dir build/emit tools/chi-translate/example/build.omg
build/emit/emit_chi x86 > build/x86.chi
build/emit/emit_chi mips > build/mips.chi
```

| Input | Argument order | Result |
| --- | --- | --- |
| `x86` | RCX, RDX | Low 32 bits of `(RCX - 1) XOR RDX`, zero extended |
| `mips` | GPR 3 | All 64 bits of GPR 3 inverted |

Both results target register 2. The input images have no host pointers,
compilation authority or deployment grants.

### Returning all outputs through one provider

`guest::encode_bytes` exports the [same frame](#returning-all-outputs)
for the mutable byte-slice interface in Omega `5d17b5137d5`. Use `bytes`
with the [guest tool](#captured-guest-code) to inspect a module.

```bash
printf '\x48\x83\xc1\x01\x4c\x39\xc1\x75\x01' | build/guest/emit_guest x86 1000 bytes > build/compare-bytes.chi
printf '\x64\x62\x00\x01\x64\x43\x00\x02' | build/guest/emit_guest mips 1000 bytes > build/pair-bytes.chi
```

The host keeps the export's layout, code identity, mapping and grant.
Use [prepare](../chi-provider/compile.omg) with the trusted wire bytes.
Load the two complete outputs together under this operation signature.

```omega
data Operation = machine(frame: @mutable [u8]) -> u64 reaches none;
data Operations { main: Operation; }
```

Stage the 67 words as below. Encode each word in little-endian order
starting at eight times its index, regardless of guest endianness.
Pass a private 536-byte scratch slice. The generated entry checks the
length before accessing any bytes. A short slice returns zero with
no writes. A complete call returns one. Decode only the selected
output words. A successful call still requires the frame's commit
checks, including overflow, memory effects and the approved successor.

The [integer predicates](predicates.omg) avoid nested conditional
expressions under the length check. Omega's checker can reject
those expressions even for a simple compare. The byte export uses
the high bit of a subtraction's borrow mask for unsigned order and
the high bit of `x | -x` for nonzero. The existing fixed-array and
scalar exports retain their original expression rows.

A Linux x86-64 host installed both examples through the compiler and
loader services. It checked the short slice, the dependent VR4300
writes, and both outcomes of ADD, CMP, JNE including RCX, flags and PC.
A separate timing harness called the trusted x86 image directly as a
shared object, with a paged guest and specialized staging and writeback.
Compilation, installation and provider dispatch are excluded. Each
iteration varied the inputs, forced equality on every fourth iteration
and checked RCX, R8, flags, successor and retirement.

| Path | Host instructions for 65,536 iterations | Median wall ms for 4,194,304 | Median user CPU ms |
| --- | ---: | ---: | ---: |
| Interpreter | 282,338,402 | — | — |
| Cached | 69,609,680 | 244.5 | 241 |
| Direct byte frame | 98,247,778 | 396 | 390.5 |

The 48 interleaved timed runs saw no throttling. The generated entry
alone executed 574 host instructions per iteration. Byte packing is
expensive for small blocks. Neither emulator promotes these by default.

### Returning one register with flags or a branch

`guest::encode_mixed` returns one full-width register and writes the
remaining effects through a private three-byte slice. The generated
function takes five `u64` arguments followed by `@mutable [u8]` and
returns a `u64`. The [host adapter](../chi-provider/mixed.omg) packs
live GPRs in ascending order, then the optional RAM sample and any
incoming arithmetic flags. Zero unused arguments. The export refuses
more than five inputs, unconditional exits, checked overflow, stores
and copies. It requires a conditional branch or an arithmetic flag
write.

```bash
printf '\x48\x83\xc1\x01\x4c\x39\xc1\x75\x01' | build/guest/emit_guest x86 1000 mixed > build/compare-mixed.chi
printf '\x10\x60\x00\x02\x64\x62\x00\x01' | build/guest/emit_guest mips 1000 mixed > build/delay-mixed.chi
```

A short slice yields zero without writes. With at least three bytes,
zero is a valid register result. When the layout writes flags, bytes
0 and 1 carry the six arithmetic bits in little-endian order. When
the layout branches, byte 2 is zero for fallthrough and one for the
approved target. Ignore unused bytes. Keep both approved PCs with
the binding. See the [live example](../chi-provider/install-mixed/main.omg).

For the same ADD, CMP, JNE benchmark described above, a second set
of 48 interleaved runs on one Linux x86-64 CPU saw no throttling.
The harness called the trusted native image directly and specialized
the input staging and writeback for this block. It excluded compiler,
loader and provider dispatch costs.

| Path | Host instructions for 65,536 iterations | Median wall ms for 4,194,304 | Median user CPU ms |
| --- | ---: | ---: | ---: |
| Interpreter | 282,339,989 | — | — |
| Cached | 69,611,267 | 246 | 245 |
| Direct mixed result | 57,125,525 | 194 | 193.5 |

The generated entry used 208 host instructions per iteration.
These are measurements of one short block. Neither emulator selects
this interface by default.

To isolate flag generation, rebuild the same ADD, CMP, JNE image
using the flag expressions here and at Silicon `bfd02ff`. Start
from the mixed example above, use Omega `ceac1c1f222` to emit Chi
and `5d17b5137d5` to compile both images. The new expressions
extract SF and OF by shifting their source sign bits. For ADD and
SUB, XOR the inputs with the result to obtain the carry or borrow
into each bit. At the sign position, XOR that bit with OF to
recover CF. Mask both dword operands and the result first.

The Chi module shrank from 4,273 to 3,004 bytes. On Linux x86-64
each native call took 138 host instructions instead of 208. Using
the same host binary for both images, including retirement and
result checks, 65,536 iterations went from 65,227,054 to 60,637,041
host instructions. For 24 launches per build with 4,194,304 calls
each, median wall and user times both fell from 219 to 202 ms
on CPU 3 with no throttling. Separately compare the generated
ADD, SUB and XOR entries against `flags.arithmetic` on 1,048,576
pairs per operation at each of 32 and 64 bits. All register
results and all six flags agreed.

In a private OsEmu `c1f0039` build, use the same [Alpine interval](../../execution/ranking.md#a-short-native-x86-branch-during-alpine-decompression)
with a shared fetch, first-word check and a single step count for
both the span and ordinary path. The only change between runs was
which image supplied the native entry. In five million guest steps
the 78,165 calls saved 5,471,550 host instructions, reducing the
total including restore from 1,630,993,982 to 1,625,522,432.
The default runner still used fewer instructions (1,570,036,235).
Both variants matched all six default checkpoints and resumes.

#### Direct branch decisions

For the mixed export only, the terminal branch can compute its
decision before committing register results. On x86, isolate the
relevant flag or compare the combined flag mask with zero. On VR4300,
compare the operands before the delay slot, even if it overwrites a
branch input. When both PCs coincide, report zero. A conditional
successor from `x86_body` with `decision` set or `vr4300_decision`
goes to `wire::encode_bit`. The older `wire::encode_mixed` still takes
the full PC expression and fallthrough address.

Repeat the ADD, CMP, JNE test above against `49120d8`. The Chi image
shrank from 3,004 to 2,827 bytes. The native entry used 119 host
instructions per call, down from 138. On CPU 3, median wall / user
times for 4,194,304 iterations went from 198 / 196 ms to 193.5 / 191 ms
across 24 launches per image. The same Alpine replay used 1,624,037,297
host instructions, including 9,301,635 in the entry.

In the [VR4300 delay slot experiment](../../execution/ranking.md#branches-with-an-integer-delay-slot),
keep the replay binary fixed and replace only the trusted images.
Use the same seven reference outputs in each mode. All 35 matched.
The table gives host instructions per call inside the compiled entry
and the whole replay including guards and staging. PCs are sign extended.

| Replay | PC | Earlier entry | Direct entry | Earlier total | Direct total |
| --- | --- | ---: | ---: | ---: | ---: |
| LZ77 | 80001044 | 43 | 24 | 1,451,214,540 | 1,449,370,533 |
| LZ77 | 800010a0 | 51 | 27 | 1,496,302,117 | 1,492,879,573 |
| N64NICCC | 80001e74 | 67 | 48 | 2,078,764,380 | 2,078,598,272 |
| N64NICCC | 80001e50 | 67 | 48 | 2,078,736,729 | 2,078,570,564 |

Interleave 12 launches per mode and image on CPU 3. Median wall
times in table order were 109.5, 116, 161 and 163.5 ms before,
and 113.5, 117, 160.5 and 164.5 ms after. Neither the 96 N64 runs
nor the 48 x86 runs were throttled. The smaller entries saved less
than 0.25% of the whole N64 replay and did not yield a consistent
time improvement. Both emulators keep their normal execution paths.

### Returning all outputs

Use `encode_frame` with the same rows and parameter count, and pass
the entire successful projection. The exported machine borrows a single
mutable array of 67 u64 words and returns unit. The input mask
keeps guest numbering. The caller owns the array for the entire call.

| Word | Value |
| --- | --- |
| 0–15 or 0–31 | Original x86 or VR4300 GPRs in processor order |
| 16 or 32 | Sampled load for x86 or VR4300, when used. Computed stores use word 32 as an output instead. |
| 17 on x86 | Incoming arithmetic flags on a conditional exit without a local flag writer |
| 33–64 | Output GPRs at 33 + register number, with one unused slot reserved on copies |
| 65 | x86 arithmetic flags or the [VR4300 overflow mask](#checked-vr4300-arithmetic), when present |
| 66 | Successor PC, when present |

Initialize the input words before calling. The machine writes only
the outputs selected by `written`, `arithmetic_flags`, `successor` and
`copy_address` or `store_value`.
Do not commit any other words. Apply the flag mask and load guards
above. A projection without outputs cannot be exported in this form.
The frame keeps inputs separate so later expressions can read the
original values even after an earlier output has been stored.

A successful frame export also returns `Module.layout`. Keep it with
the exact compiled entry. This is host metadata, outside the Chi wire
bytes. Scalar exports and failed exports clear it. The
[execution adapter](../../execution/chi_frame.omg) uses this layout
without importing the compiler.

1. Check the binding, code bytes and mapping, guest mode and event
   budget before entry. Validate the layout with `valid` and supply
   exactly 16 x86 or 32 VR4300 registers. A nonzero width requires one
   guarded RAM read at `address(layout, registers)` using the original
   register bank. The board owns translation, alignment, watchpoints,
   side effects and guest byte order.
2. Pass that address, width and value to `stage` as a `Sample`. Use
   width zero for a block without a load. For a frame that reads flags,
   initialize control first and use `stage_control` as [described above](#branches-on-incoming-x86-flags).
   Only invoke the matching
   trusted entry after staging succeeds. Keep guest state stable
   throughout the call.
3. Initialize `Control.next` to the approved fallthrough and
   `Control.flags` to the full incoming RFLAGS on x86. Pass the approved
   taken PC separately to `commit`. It checks the successor, overflow mask and flag
   bits before writing any registers, preserves unrelated flags, and
   leaves VR4300 register zero alone. On either adapter failure, retire
   nothing and return to ordinary dispatch. After success the board
   still owns PC installation, retirement, timing and cache accounting.

```sh
build/emit/emit_chi x86 frame > build/x86-frame.chi
build/emit/emit_chi mips frame > build/mips-frame.chi
```

In addition to register 2, the x86 example writes RCX minus one to
word 33. The VR4300 example writes all ones to word 34. Both examples
leave words 65 and 66 untouched.

### Sampled branch examples

The `load` option emits a frame with a sampled operand and a successor.
The caller supplies the low 32 bits of a guarded word from the address
in register 0 (x86) or 1 (VR4300), minus eight. The examples do not
access host or guest memory themselves.

```sh
build/emit/emit_chi x86 load > build/x86-load.chi
build/emit/emit_chi mips load > build/mips-load.chi
```

* x86 starts at 32. It loads EAX, compares it to one and branches back
  on inequality. Word 33 receives the zero-extended value, word 65 the
  CMP status and word 66 either 40 for equality or 32 for inequality.
* VR4300 starts at `0x80000000`. It loads GPR 1, masks bit zero and
  branches back when set. Word 66 receives the start address for odd
  samples or `0x80000010` for even ones. The delay slot clears GPR 1
  in both cases, so word 34 is zero regardless of the branch decision.

### One deferred copy

`x86_copy` uses the same arguments as `x86_load`. Start with the read
and follow it immediately with a MOV of the same width from the loaded
register to memory. The store can use the result of the load in its
address.
The remaining body uses registers only. An optional final Jcc or JMP goes
in the tail. `vr4300_copy` takes the same arguments as `vr4300_load`
for straight-line code. `vr4300_copy_branch` takes the same arguments as
`vr4300_load_branch`. Include exactly one SB, SH, SW or SD of the
original sampled value at the read width before any branch. Register
operations may precede and follow the store. The delay slot still
requires a register operation or NOP. Both projections capture the
destination at the store, before any later register updates.

Keep the 67-word ABI. With `layout.copy` set, word 64 on x86 (no
GPR 31) or word 33 on VR4300 (immutable GPR zero) receives the
virtual destination. Plain `commit` rejects this layout. Call
`commit_copy` with the board's `CopyDestination`. After checking
control outputs, it passes the destination, byte width and low bits
of the original sample to `write`. The board must recheck write
translation, alignment, RAM bounds, timing, watches and executable
aliases, and store in guest byte order. A refusal must leave memory,
caches, dirty bits and clocks unchanged. Only a successful write
permits register and control publication. Replay the whole block
on refusal. Never retry an accepted store.

```sh
build/emit/emit_chi x86 copy > build/x86-copy.chi
build/emit/emit_chi mips copy > build/mips-copy.chi
```

The first example copies a word from R14 + 2×RCX to R11 + 2×RCX,
increments RCX and compares against R8. The second copies a byte
from T4 to A1, increments T4, decrements T3 and branches on T3,
incrementing A1 in the slot. Using the Linux compiler check below,
both emitted modules (3,848 and 2,996 bytes) passed 65,536 native
calls each. The x86 run covered every word and the VR4300 run
covered every byte at 256 bases. Both included both branch outcomes.
A test board declined and then accepted each write on the same frame.
This checks the interface separately from live emulator RAM and clocks.

### One computed store

`x86_store(builder, tag, start, body, tail)` accepts one MOV from a
register or immediate to a base-relative address, optionally indexed.
C6 /0 and C7 /0 can also store to a RIP-relative address. Use the
RIP after the immediate. C6 stores one byte. C7 stores two or four
bytes, or sign-extends the immediate to eight bytes under REX.W.
Use an empty tail or a supported Jcc or JMP. `vr4300_store` accepts
one SB, SH, SW or SD.
`vr4300_store_branch` also requires a final BEQ, BNE, J or JAL and register
delay slot. Register instructions may precede and follow the write.
Neither form admits a load, second store or memory delay slot.

The projection captures both address and value at the store. Later
register updates can change either operand. Use a zero-width input
sample. With `layout.store_width` nonzero, the frame returns the
destination in the same slot as a copy and the full source in word
32. Call `commit_store` after execution. It masks the source to the
store width and applies the same board and publication rules as
`commit_copy`. Plain commit and copy commit refuse computed stores.
The board must be able to decline the entire block before any write.

The x86 example advances RDI by eight, writes EAX to
`[RDI + RCX*4 - 4]`, clears RAX and branches on zero. The VR4300
example computes a halfword and its address using register 2, then
overwrites that register in the delay slot. The Linux check below
ran 65,536 calls of each image with Omega `f5c43d11c34` as compiler.
Both examples declined and retried every write. This exercises the
native entry and frame protocol independently of emulator performance.

### Store a constant

The same protocol handles a single immediate store. Try the following
inputs with `emit_guest x86 ffffffff81001000`. The first row tests EAX,
stores the sign-extended value −2 at the entry PC plus 4096, then
branches to the entry on zero. Its displacement uses the address
immediately after MOV, two bytes before the end of the slice.

| Guest bytes in hex | Store |
| --- | --- |
| `85c048c705f30f0000feffffff74f1` | qword at RIP + 4083 |
| `c64104ff` | byte at RCX + 4 |
| `66c704910102` | word at RCX + RDX × 4 |
| `4889d1c7045901020304` | dword at the original RDX + RBX × 2 |

Each image passed 65,536 native calls, including refused writes.

### Compile and call the copy examples

Omega [#31212](https://github.com/CathedralOS/Omega/pull/31212)
supports `CompilerInvocation` in a native Linux x86-64 program.
The [compiler driver](compile/main.omg) reads one Chi module from
standard input. It invokes Omega's installed compiler with a Linux
x86-64 target. The `psi` option writes a terminal Psi artifact and
`native` writes a shared library exporting `main`. Each invocation
accepts at most 65,536 bytes of input and 262,144 bytes of output.
Compilation includes admission and checking. Neither the emitter nor
the native verifier needs compiler authority.

Use a trusted, matching compiler and library. The compiler driver was
tested with the [in-process compiler](#standalone-native-branch-example). Run this from the
Silicon root on Linux x86-64 with glibc 2.34 or newer. The verifier
loads **executable code** from its working directory. Use only the
two freshly compiled examples in the private directory below. The
export name does not authenticate a library or its ABI.

```sh
set -eu
ulimit -s 131072
mkdir -p build
out=$(mktemp -d "$PWD/build/chi-copies.XXXXXX")
omega build --offline --build-dir "$out/emit" tools/chi-translate/example/build.omg
omega build --offline --build-dir "$out/compile" tools/chi-translate/compile/build.omg
omega build --offline --build-dir "$out/check" tools/chi-translate/verify/build.omg
for isa in x86 mips
do
  "$out/emit/emit_chi" "$isa" copy > "$out/$isa-copy.chi"
  "$out/compile/compile_chi" psi \
    < "$out/$isa-copy.chi" > "$out/$isa-copy.psi"
  "$out/compile/compile_chi" native \
    < "$out/$isa-copy.chi" > "$out/$isa-copy.so"
done
(cd "$out" && check/verify_copies)
```

To test computed stores as well, keep the same private directory.

```sh
for isa in x86 mips
do
  "$out/emit/emit_chi" "$isa" store > "$out/$isa-store.chi"
  "$out/compile/compile_chi" native \
    < "$out/$isa-store.chi" > "$out/$isa-store.so"
done
(cd "$out" && check/verify_copies store)
```

For [dependent reads](#dependent-ram-reads), build the four parts in
the same trusted directory. The first pair compares two pointers.
The second uses a sign-extended LW result to address an LBU, then
executes BNE and its delay slot. The [read verifier](verify/reads.omg)
checks both branch outcomes, flags, loaded values and step counts on
65,536 inputs per ISA. It uses synthetic RAM samples.

```bash
omega build --offline --build-dir "$out/guest" tools/chi-translate/block/build.omg
printf '\x48\x8b\x03\x48\x8b\x08\x48\x39\xc1\x75\xf5' > "$out/x86.bin"
printf '\x8c\x22\x00\x00\x90\x43\x00\x01\x14\x60\xff\xfd\x00\x00\x00\x00' > "$out/mips.bin"
for isa in x86 mips
do
  pc=1000
  if [ "$isa" = mips ]; then pc=80000040; fi
  for part in 0 1
  do
    "$out/guest/emit_guest" "$isa" "$pc" "part$part" < "$out/$isa.bin" > "$out/$isa-$part.chi"
    "$out/compile/compile_chi" native \
      < "$out/$isa-$part.chi" > "$out/$isa-$part.so"
  done
done
(cd "$out" && check/verify_copies reads)
```

For a final store, use the same private directory and verifier. The
x86 example stores AX, compares RAX with RCX and takes JNE on odd
inputs. The VR4300 example uses the dependent halfword copy above.
The verifier checks the address, width, value, write count, registers
and control results on all 65,536 halfword values for each ISA.

```bash
printf '\x48\x8b\x03\x66\x89\x07\x48\x39\xc8\x75\xf5' > "$out/x86-save.bin"
printf '\x8c\x22\x00\x00\x94\x43\x00\x00\xa4\x83\x00\x00' > "$out/mips-save.bin"
for isa in x86 mips
do
  for part in 0 1
  do
    name=first
    if [ "$part" = 1 ]; then name=second; fi
    "$out/guest/emit_guest" "$isa" 1000 "save$part" < "$out/$isa-save.bin" > "$out/$isa-$name.chi"
    "$out/compile/compile_chi" native \
      < "$out/$isa-$name.chi" > "$out/$isa-$name.so"
  done
done
(cd "$out" && check/verify_copies saves)
```

Use the output only on success. Driver exits 1 and 2 indicate an
output failure and an invalid command or input size respectively.
Exits 3 through 7 indicate admission refusal, checking refusal,
emission refusal, insufficient output space and unsupported target.
The runtime rejects a missing compiler grant before invocation.

The [verifier](verify/imports.omg) resolves the entry through
`dlsym`, invokes it through a typed function field, then closes the
library. It regenerates the matching layout from [the same examples](examples.omg).
It exits zero after all 131,072 cases pass. Exits 1 through 4 identify
a load, symbol, comparison or close failure. The board is a test
receiver. Both emulators continue to build independently of this
Linux tool.

For a host that already owns installed code, the optional
[placement adapter](../chi-placement/README.md) checks the guest bytes,
frame, dispatch ticket and Omega entry pin. The loader above remains
responsible for obtaining a callable.

### Earlier live compilation check

The following is an integration result, separate from the package tests.
A private Linux x86-64 harness used the Rust facade from Omega
[`136d5c274a5`](https://github.com/CathedralOS/Omega/blob/136d5c274a5/source-rust/application/tests/chi_end_to_end.rs).
The public Omega builder and the compiler facade came from different
revisions. Neither emulator needs this compiler to run.

1. Pass each example's output bytes to `compile_chi_bytes` with an
   empty `ReceivingEnvironment`. Authorize the returned program with
   `authorize_chi_program`. For each scalar export, compare six
   wraparound and boundary inputs in the terminal Psi interpreter.
2. Follow the host target installation and shared library publication
   in the linked upstream test. Export the compiled entry as `chi_entry`.
   Keep the matching ABI for each image. Only load libraries built
   locally by the trusted compiler.
3. Call each image through a typed Omega function field while the
   handle is live. Check each result and close the handle. The four
   images passed. Additional samples covered both load forms and two
   adjacent x86-64 blocks from the Alpine decompression profile. A
   separate driver relocated those blocks to 4096 and 4105, called the
   second only on fall-through and checked registers, arithmetic flags
   and PC on 1,048,576 inputs against the register operations in the
   profile and Silicon's arithmetic helper.

The public entry takes ordinary public u64 values or an ordinary u64
array. The wire encoder casts inputs to wrapping u64 for guest arithmetic
and converts results back before publication. Wrapping entry parameters
failed scalar instantiation. Wrapping array elements failed structural
qualification. These checks require a matching compiler. No compiler
binding, provider or native image ships in this package.

### Keeping repeated computations in locals

A frame can reference one value from several stores, flags and the
branch predicate. Some compiler versions expand the input expression
tree again on each reference. Count uses before emission and introduce
an immutable wrapping u64 local for each repeated register input,
integer computation or selection. Predicates remain boolean expressions.
A reference to local zero is distinct from an absent expression ID.
The extra rows and statements count against the same 64 KiB limit.

Using the Linux integration check above, the separate native entries
for the two Alpine blocks shrank from 1,216 and 864 bytes to 432
bytes each. On CPU 1 the following isolated test alternated three
variants in all six orders, repeated three times. A launch called the
first block 8,388,608 times with synthetic register values, continued
on half the calls and accumulated a digest over four GPRs, flags and
the successor. All 54 digests agreed.

| Native calls | Median wall time | Median user CPU |
| --- | ---: | ---: |
| Separate, original | 231 ms | 227.5 ms |
| Separate, with locals | 115 ms | 115 ms |
| One speculative call with locals, experimental | 147.5 ms | 144.5 ms |

The experimental variant selected between both paths' results and ran
more operations on early exits. Keep the two blocks independent. This
measurement includes host dispatch and result accumulation. It excludes
compilation, live guest guards and device clocks. It measures generated
code on one input distribution.

### VR4300 taken paths

Use `guest.encode_taken` only when profiling favors the taken edge of
a forward BEQ or BNE. Capture up to 32 words in one page, including
the skipped words. The [path scanner](../../processors/mips/vr4300/branch_path.omg)
requires that the branch skip at least one word after its delay slot.
The second stretch ends with BEQ, BNE, J or JAL and another delay slot.
Both stretches admit only register operations outside the branches.

This example tests r1, increments it in the first slot, skips a load
and tests the new r1 before adding two in the final slot.

```sh
printf '\x10\x20\x00\x02\x24\x21\x00\x01\x8c\x02\x00\x00\x14\x20\xff\xfc\x24\x21\x00\x02' |
    build/guest/emit_guest taken 1000 > build/taken.chi
```

With r1 initially zero, the result is r1 = 3, next PC = 0x1000 and
four executed instructions. Otherwise the first branch falls through.
Word 66 then holds the unaligned value 1. Discard **all** outputs
and retry at the original PC with the original clock budget. Never
dispatch that value as a PC. The ordinary `mips` mode still rejects
this example. Use [the taken-path adapter](../../processors/mips/vr4300/README.md#two-branch-taken-paths)
to check the active lift and account for the executed words.

### Checked VR4300 arithmetic

ADD, ADDI, SUB, DADD, DADDI and DSUB require a full frame. With
`layout.checks_overflow`, word 65 is a rejection mask. A set bit 31
indicates signed word overflow and a set bit 63 indicates signed
doubleword overflow. The projection combines all failures, including
writes to zero and results later overwritten. For example, try ADDI
to register zero followed by ADDIU to register 2.

```sh
printf '\x20\x20\x00\x01\x24\x22\x00\x01' |
    build/guest/emit_guest mips 1000 > build/checked.chi
```

With register 1 equal to 7, word 65 is zero and register 2 becomes 8.
With register 1 equal to 0x7fffffff, word 65 is nonzero. Discard all
outputs, even the speculative value for register 2. Staging initializes
the guard to a nonzero value. Commit requires zero before any register,
control or RAM update. This applies to the final write of a series too.

Retry from the original entry with the original clock budget. The
interpreter executes the prefix, delivers the first exception and owns
EPC and the branch delay bit. Never synthesize a fault at the end of
the frame. Only use side-effect-free samples and check execution mode
and instruction eligibility before entry. Scalar providers cannot
return the rejection mask.

### VR4300 shifts and comparisons

SLL and SRL use the low word and sign-extend the result, including
when the shift count is zero. The doubleword forms use all 64 bits.
DSLL32, DSRL32 and DSRA32 add 32 to the encoded count. Fixed shifts require
a zero source field (`rs`). NOR complements all 64 bits of the OR
result and requires a zero shift field.

SLLV, SRLV and SRAV use the low five bits of `rs`. DSLLV, DSRLV and DSRAV use
the low six. All six read the value from `rt` and require a zero
shift field. SLT and SLTI compare signed 64-bit values. SLTU and
SLTIU compare unsigned values. Both immediate forms sign-extend the
16-bit constant. The result is a full register containing zero or one.

SRA and SRAV match Silicon’s VR4300 interpreter even for input registers
whose high half differs from the sign extension of the low word. Shift
the full register right, then sign-extend the low word of the result.
For DSRA, DSRA32 and DSRAV the result is a signed doubleword shift.
Chi uses a logical shift with an explicit sign-bit bias and subtraction,
including at counts zero and 63.

The [projection tests](tests.omg) exercise a write over the count
register, register zero, reserved fields, signed ordering and a
negative immediate. To compile a separate four-operation test with
the guest encoder above, run

```sh
printf '\x00\x41\x18\x04\x00\x41\x20\x06\x00\x41\x28\x14\x00\x41\x30\x16' |
    build/guest/emit_guest mips 1000 > build/variable.chi
```

Set GPR 1 to the input and GPR 2 to the count. Expect GPRs 3–6 to
hold the word left, word right, doubleword left and doubleword right
results. A count of 63 shifts the word by 31 and the doubleword by
63. A zero word shift still sign-extends bit 31.

The nine-instruction `check_displacement` test in [tests.omg](tests.omg)
uses a sampled byte to form a copy address and length. A local Linux
integration run compiled its 3,392-byte frame module with Omega
`136d5c274a5`. The native entry matched the following calculations
for all 65,536 high and low byte pairs at four destinations (zero,
`0xffffffff80000000`, `0x80000fff` and `0x12345678ffffffff`).

* Subtract the low 12 bits of the byte pair and one from the destination,
  then sign-extend the low word.
* Add three to the upper four bits of the high byte.

The check also covered the incremented pointer, shifted high byte,
unchanged inputs and unused output slots. The host supplied the byte.
This checks the compiled arithmetic separately from console memory and timing.

### Execution requirements

Expressions alone confer no execution authority. A consumer still has
to admit and authorize a machine, validate live code and architectural
preconditions, reserve time, and install a provider before execution.
The package tests evaluate the emitted rows in construction order
under Psi and native Omega. Run the separate Linux check above to
compile and call the generated code.

The examples seed a preexisting origin tag in the public builder tables
for compatibility with Omega `ceac1c1f222`. That revision's native
`intern_string` failed on nonterminal recursion in `copy_bytes_into`.
Omega #30991 changed that recursion to a terminal transition.
