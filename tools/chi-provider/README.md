# Guarded scalar calls

[registers.omg](registers.omg) connects the
[single-register Chi exporter](../chi-translate/README.md#single-register-providers)
to a board that owns a verified Omega provider. Both architectures share
one six-argument signature for hosted calls. Only the board needs compiler and installation
authority. Neither emulator calls this adapter by default.

## Running a native VR4300 cluster

Follow the [native call guide](native/README.md) for placement lifetime,
argument packing and board retirement.

The [Linux x86-64 adapter](native/cluster.omg) accepts only the signature
from the [VR4300 cluster emitter](../../processors/mips/tiers/vr4300_chi_cluster.omg).
Use the [example build plan](../chi-translate/cluster/build.omg) to bind
the dispatch field. Run the [installation checks](../chi-translate/README.md#installing-a-vr4300-cluster)
before integrating a new compiler revision.

1. Validate the guest code, mapping and clock grant. Synchronize the
   CPU and cache state into at least 1,792 words and supply at least
   4 MiB of RDRAM. Set the authorized bits in `CHI_W_BLOCK_VALID`.
2. Pack the index in bits 0 through 15 and the instruction budget in
   bits 16 through 47. Clear the exit and memory fault flags before
   calling `cluster::invoke`. An invalid argument returns zero.
3. Account for actual progress. Inspect the exit flags even on zero
   steps. Preserve a pending delay slot on a fault. Process dirty
   pages and revalidate affected code before another dispatch.
4. Flush any outstanding register and L1 changes before handing
   control back to the interpreter or another observer. Retire the
   placement only when there are no active calls.

## Running a standalone native branch

With Omega `b1ab54eb47a`, use the separate
[native package](native/build.omg) and its
[executable example](../chi-translate/README.md#standalone-native-branch-example).
The package accepts a verified executable entry by reference. It
requires page memory authority. The calling application owns the
placement and any compiler or file access.

For local compilation, pass the two outputs of [prepare](compile.omg)
to [installation::install_main](native/installation.omg) with a fresh
placement ID and scratch space for the flat image. This verifies the
description and ELF for Linux x86-64 and locates the `main` export.
The caller must trust the compiler and know the export signature.

On `Ready`, use `resolve_installed_entry` with the returned placement
and offset. After all synchronous calls have returned, move the placement
to `installation::close` even if resolution or guest execution failed.
Discard every entry before closing. A rejected export is closed inside
the installer. Treat `CleanupFailed` or a false close result as a host
error. See the [ownership example](../chi-translate/native/installed.omg).

Use only the matching three-argument export from
`guest::encode_native_branch`. Keep the live instruction bytes, key,
decoded count and returned input mask together. For a branch without
a register write use `registers::bind_branch`. For a single word
result use `registers::bind_word_branch` with the same destination
as the emitter. The slot does not identify the compiler or the
calling convention. The owner must check the image and bind it to
the correct slot before making the entry available.

Call [branch::run](native/branch.omg) with the current ticket, bytes,
clock grant and guest registers. A stale binding, changed code,
incorrect PC, short budget, or more than three inputs returns zero
before invoking the provider. The caller retains responsibility for
fetch permissions, pending exceptions, instruction boundaries and
clock accounting. Keep the placement live and the guest state exclusive
through the synchronous call. Charge only the returned step count.
Use the normal execution path on zero. The lower-level commit helpers
share retirement with the six-argument adapter and assume the caller
already staged this exact invocation.

## Running a standalone native register write

Use [single::run](native/single.omg) for `guest::encode_native_register`
or a `Native::Register` selection. Keep the verified three-integer
entry pinned and associate the image with the source bytes, key,
instruction count, destination and layout as for a branch.

* With zero `layout.width`, call `registers::bind` with `layout.inputs`
  and the selected register index. The sample is ignored.
* With a read, use `registers::bind_load` with the complete layout.
  Check RAM access and supply a current [sample](#one-ram-sample).
  The adapter checks its width and effective address before changing
  any register, including when the destination is also the base.

A rejected call returns zero and leaves the registers unchanged.
On success the adapter writes the one destination and returns the
step count. The caller advances the PC and owns clock retirement.
Never use the six-argument hosted image with this entry.

### Cost of a standalone register write

Use the four [register checks](../chi-translate/native/register_check.omg)
with Omega `b1ab54eb47a` on Linux x86-64. Compile each interval twice,
once with `encode_native_register` and once with `encode_native_frame`.
Install and bind before timing. For each call reset the destination
to 256, supply a two-step x86 or one-step VR4300 grant, run the adapter
and verify both the result and step count. Supply the same RAM sample
as in the example. For the frame also check the returned fallthrough.
The register caller already knows the fallthrough.

Run the register cases in table order and the frames in reverse order
on CPU 4. Measure elapsed time for 13 batches of one million calls per
entry, discard the first batch and take the median. Repeat the trial.
Both trials had zero throttled periods. Times are nanoseconds per call.

| Interval | Register, trials 1 / 2 | Frame, trials 1 / 2 |
| --- | ---: | ---: |
| x86 LEA and NOT | 19.8 / 19.3 | 148.4 / 138.5 |
| x86 MOV from RAM and NOT | 22.0 / 22.2 | 141.2 / 146.1 |
| VR4300 LW | 22.1 / 21.4 | 135.3 / 132.0 |
| VR4300 DADDIU | 19.1 / 24.8 | 130.0 / 130.2 |

These calls include the slot, live byte, grant and sample checks.
They exclude guest translation, RAM lookup, clock retirement and
compilation. They do not predict whole-emulator throughput.

## Running a standalone native word pair

For a `Native::Packed` selection use [packed::run](native/packed.omg).
Bind the live bytes, count, mask and both returned indices with
`registers::bind_words`. For explicit lowering, pass the same indices
to `guest::encode_native_words`. As for a single register, the owner
must keep the verified three-argument image paired with the binding,
supply the grant and advance the PC only after a nonzero return.

On x86 the low word zero-extends into the selected register. Use zero
for the high index. The high word carries the six arithmetic flags.
On VR4300 both words sign-extend independently. Automatic selection
puts the lower register number first. In both cases the projection
must establish that no result loses significant bits. A fourth live
input requires a frame.

## Native word branches inside VR4300 blocks

To reuse an active Tier 1 block, compile a register-only slice ending in
BEQ or BNE and one delay slot. Use `guest::encode_native_branch` with
a word write. Pass the same words in guest order, key, returned input
mask and destination to [word_delay::bind](word_delay.omg). The slot
joins the lowered operations and exits with up to three input registers
in ascending order. Only bind a successful projection to its own verified
entry. The slot cannot infer which function an address represents.

Pin the placement and use [delay::run](native/delay.omg) at the active
operation index. Check the block generation, executable permissions,
pending events, LL state and PC first. The adapter checks the ticket,
budget, preceding branch and every lifted operation through the delay
slot. An invalid exit or nonzero status leaves the registers untouched.
A zero step count returns control to Tier 1. On success the adapter has
written one sign-extended word. Retire the returned steps and next PC
at the board's normal delay-slot boundary.

The [native example](../chi-translate/native/block_check.omg) uses a
delay slot that overwrites a branch operand, crosses the signed word
boundary and produces both branch outcomes. It then changes the lifted
delay slot and checks that no write occurs.

## Running a standalone native frame

Use this adapter for a trusted
[nativeframe export](../chi-translate/README.md#standalone-native-frames).
The [frame slot](frames.omg) retains the original bytes, register
layout, instruction count and branch target. The board owns the
verified image and pins its entry until the call returns.

1. Decode one contiguous block on one translation page. Keep the
   successful emission's layout and target with the image. For a
   [near RET](../chi-translate/README.md#guarding-a-near-ret-on-x86-64),
   supply a predicted canonical guest target and recheck the stack
   sample on every execution. Use the decoded target for direct branches.
   Count every instruction, including the VR4300 delay slot. Supply
   any value for an unused target. Call `frames::bind` with that count,
   target and the exact bytes. A zero ticket leaves the old slot in
   place. Keep the serial across replacements and invalidate the
   binding on mapping or executable changes.
2. Check fetch permissions, state, watches and pending events. Supply
   a fresh side-effect-free sample if required. Use `control.next`
   for the **current** PC at entry. Set the step and event budgets in
   guest attempts. The board must be able to complete the entire block.
3. Call [native/frames::run](native/frames.omg) with the matching
   verified entry, key, ticket, live bytes, grant, registers, sample,
   control and a board implementing `chi_frame::CopyDestination`.
   A board without writable memory can always decline the callback.
   A successful callback must perform the exact store once. A rejected
   one must leave the board unchanged. Do not invalidate a live code
   placement until it is safe to retire.
4. Charge only the returned steps. On success `control.next` holds
   the actual successor. On zero, resume the exact path at the same
   PC. This includes VR4300 overflow, so the ordinary processor still
   handles precise traps. The provider sees only the scratch frame and
   a completion token. Matching the token cannot authenticate an
   image or its ABI.

### Reusing native frame storage

For repeated calls, allocate one `native/frames::Scratch` outside
the loop and pass it as the last argument to `run_with_scratch`.
Keep exclusive access until the call returns. Store it on the host,
outside guest state and checkpoints. A call resets all 536 bytes
before exposing them to the entry. Only declared inputs are read
from the private word array. On success the same array receives the
declared outputs, including status and branch validation fields.
Discard its contents on return. A rejected call may change scratch.

The ordinary `run` creates its own zeroed storage and shares the same
word array between staging and collection. Both paths require the
same ticket, code, permission, sample and budget checks.

Repeat the [four adapter checks](#cost-of-a-standalone-register-write)
with the explicit native frame encoder and the release compiler
library from Omega `b1ab54eb47a`. Compare the [original adapter](https://github.com/CathedralOS/Silicon/tree/ad73f78/tools/chi-provider/native)
with fresh storage and reused storage, in that order and then in
reverse order on CPU 4. Each cell gives the two trial medians in
nanoseconds per call. Each trial discards one warmup batch and
measures twelve more batches of one million checked calls. The reused
case allocates once per batch. No throttled periods were recorded.

| Interval | Original | Fresh | Reused |
| --- | ---: | ---: | ---: |
| x86 LEA and NOT | 140.9 / 155.9 | 113.2 / 116.8 | 83.4 / 85.5 |
| x86 MOV from RAM and NOT | 154.4 / 149.0 | 119.7 / 118.7 | 91.3 / 86.4 |
| VR4300 LW | 140.7 / 136.5 | 107.1 / 108.9 | 76.3 / 78.6 |
| VR4300 DADDIU | 131.8 / 135.6 | 121.9 / 115.2 | 71.6 / 70.9 |

The inputs also fit the cheaper single-register call. Forcing frames
here isolates storage costs. This measurement excludes compilation
and emulator dispatch.

### Predicting a single x86-64 RET

The [return history](../../processors/x86/return_history.omg) is optional.
Allocate one zeroed history per CPU outside checkpoints. Clear it on
reset or restore. After a direct near CALL retires, record its CR3,
post-push RSP and link with `note_call`. Before a one-byte RET, ask
`predict` for two candidate guest PCs using CR3, RSP and RIP. A tag
match in the stack table gives the link. A match in the site table
gives the last successor at that RET. Either address can be zero.

Use these guesses to look up candidate continuations. Neither guess
allows a fetch or replaces the stack read. In an exclusive interval,
exclude shadow-stack effects and authorize both physical ranges as
ordinary RAM. Pass the current eight-byte sample, its physical address
and the trusted RET layout to [returns::bind](x86/returns.omg). A zero
ticket declines. Otherwise invoke the frame immediately as above,
using the same sample and grant. Revalidate the successor before
entry. After either native or ordinary retirement, call `note_return`
with the old CR3, RSP and RIP and the observed successor. Leave the
history alone on a fault.

#### Measuring the two guesses

A private OsEmu probe used the x86 CPU from Silicon `faa6e2c`,
OsEmu `04c38a0` and Omega `67a11e155d7`. Start each Alpine replay with
empty tables. In [ram.omg](../../processors/x86/windows/ram.omg),
record successful direct calls in `push` and count successful unprefixed
C3 operations in `pop` before changing RSP. Compare both guesses to
the loaded word before training. These counts cover only that fast
path. Run with `--ram=512 --load --profile --map-iso build/bench/alpine.iso`
and the step limits below. Sampling changes the grants.

| Replay | Steps | Returns | Site match | Stack match | Either |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before modules | 20,000,003 | 72,460 | 38,953 | 57,087 | 63,439 |
| Modules | 20,000,003 | 269,564 | 94,352 | 216,054 | 230,693 |
| After modules | 20,000,003 | 289,704 | 168,706 | 253,168 | 272,731 |
| Services | 20,000,003 | 435,250 | 262,276 | 361,508 | 401,199 |
| File | 90,000,007 | 368,384 | 258,216 | 333,153 | 354,333 |
| Decompression | 50,000,007 | 170 | 41 | 167 | 167 |

All serial output and ordinary diagnostics matched. Repeat services
and file under Callgrind without sampling. Including restore, history
and counters raised host instructions from 8,674,311,536 to
8,761,186,945 in services and from 10,375,056,818 to 10,451,700,556
in file. The probe never routed a continuation. These are prediction
rates and collection costs only. The default CPU allocates no history.

## Installing a candidate

Keep the provider, slot and current ticket together under one exclusive
owner. Use the exact guest bytes, destination, PC and input mask from a
successful `guest::encode_register`. Record the decoded instruction count
from [scan_values](../../processors/x86-translate/admit.omg) for x86-64.
For VR4300 use the number of words. Bind checks the shape of these fields.
The trusted translator is responsible for their correspondence to the image.

The host first verifies the native image and its matching component
description. The Omega loader traps on refusal. Use only admitted inputs
from a trusted compiler host. With `registers` imported from this package
and `provider` from `{omega}/language/core/types/provider.omg`, the host
loads a candidate with the following operation type.

```omega
let candidate: |provider|::Provider<|registers|::Operations> =
    |provider|::ProviderLoader::<|registers|::Operations>::load_provider(image, description);
let ticket: u64 = |registers|::bind(@mutable slot, key, code, steps, inputs, destination);
```

Allocate a fresh nonzero image identity for the key. On a zero ticket
discard the candidate and keep the prior binding and owner unchanged.
On success publish the ticket and candidate together. For a replacement,
end all borrows of the old provider before calling
`|provider|::replace::<|registers|::Operations>(@mutable loaded, move candidate)`.
Keep the slot serial across replacements. Use
[dispatch](../../execution/dispatch.omg) to invalidate the binding on
mapping changes and overlapping physical writes.

## Executing

Resolve the current mapping and execute permission, including pending
exceptions, interrupt state, debug stops and code visibility. Supply a
fresh matching key and instruction bytes. Hold the CPU and grant exclusively
for the synchronous call. Pass 16 x86 GPRs or 32 VR4300 GPRs in guest order.

```omega
let ops: @|registers|::Operations = |provider|::get::<|registers|::Operations>(@loaded);
let used: u64 = |registers|::run(@slot, ops.main, key, ticket, live, grant, @mutable gpr[..]);
```

The callable must belong to that same binding. The adapter checks the
ticket, key, byte contents and both grant limits, then packs up to six
source registers and zeroes unused arguments. On failure it returns zero
without invoking the operation or changing the registers. On success it
writes one GPR and returns the exact step count. The board advances the
PC by the code length, handles RF and interrupt shadow on x86, and debits
the grant once. Never replay an accepted block.

## Retiring a straight block on x86-64

The optional [CPU adapter](x86/retire.omg) accepts a single-register
entry or a packed dword and arithmetic flags. Use `retire::bind` with a
fresh image ID and the exact mask and destination from the matching
export. Set `arithmetic` only for `guest::encode_words` with high index
zero. The host must verify these fields against the image. The adapter
decodes the entire interval to recover its instruction count. A
rejected replacement leaves the old binding intact.

Supply the actual current executable RAM bytes and physical address
under an exclusive grant. Pass the borrowed operation from that image
and its ticket to `retire::run`. The CPU must have a current instruction
translation when paging is active. A data translation cannot substitute
for it. A changed mapping, changed bytes, pending debug stop or short
grant returns an empty report. Arbitrate interrupts before calling.

On success the adapter writes the result, clears RF, advances RIP and
updates retirement. Debit the returned steps and cycles once. Never
retry a successful block. Continue to handle memory operations, branches,
faults and shadowed instructions through the ordinary CPU. No emulator
installs a probe by default.

Run `omega build --offline --compare-tests tools/chi-provider/x86/build.omg`
to compare paged and unpaged retirement on the interpreter and native
backends. A separate Linux x86-64 host check on Omega `9d2ca9d19f4`
used the first installed example above on a paged CPU. It declined one
step, then retired both instructions and advanced RIP by eight bytes.

### Measuring the call overhead

A private microbenchmark on release Omega `67a11e155d7` repeatedly
entered the eight-byte LEA and NOT example with varying RAX and RCX
on the paged x86 test board. The harness reset RIP between entries and
checked both registers, flags, RIP and retirement on every return.
It used a local six-argument operation to isolate the adapter cost.
This excludes the compiler, loader and emulator device loop.

For 65,536 entries, Callgrind counted 50,494,310 host instructions in
the cached window test, 45,906,151 through the adapter when packing
all six positions, and 39,876,839 after stopping at the last input.
For 4,194,304 entries per process, interleave all six orders four
times on CPU 4. There were no throttled periods in the 72 launches.

| Path | Median wall ms | Median user ms |
| --- | ---: | ---: |
| Cached execution | 176.5 | 175.5 |
| Adapter scanning six positions | 195.5 | 195 |
| Adapter stopping at the last input | 187 | 182.5 |

The shorter scan reduced adapter CPU time by 6.4%. Cached execution
remained faster for this pair. Use a longer block to amortize the
entry checks before considering promotion.

## Retiring a straight prefix on VR4300

[linear.omg](linear.omg) runs an operation against the active Tier 1
block. Bind the exact guest words, key and results of the following
exports. Use the same ticket and borrowed operation throughout the call.

| Guest export | Bind with | Run with |
| --- | --- | --- |
| `encode_register` | `bind` with input mask and one destination | `run` |
| `encode_words` | `bind_words` with input mask and both destinations in result order | `run` |
| `encode_load` | `bind_load` with the complete sample layout | `run_load` |

Enter at an ordinary operation outside a delay slot. The host must
hold the current mapping, block and registers under the same exclusive
grant. Supply the current operation index and arbitrate events first.
For a load, supply the live cache, KSEG0 cache mode and RAM size.
The [CPU adapter](../../processors/mips/vr4300/README.md#sampling-a-cached-load)
checks for a resident, aligned, unwatched RAM access. It samples
the guest-order bytes before overwriting any base register.

Zero steps leave the registers unchanged. Retry with ordinary execution.
On success the operation has updated one full register or two independently
sign-extended words. Resume at `next` and debit `steps` once, including
the usual Count and Compare handling. Keep pending branches, checked
arithmetic, stores and any cache fills on their normal paths.

### Measuring eligible prefixes

Using the same 4,096 post-boot dispatches per replay as the
[frame scan](../../processors/mips/vr4300/README.md#resuming-after-a-straight-line-prefix),
try prefixes of up to eight words, longest first. Require both a successful
scalar export and a matching binding. The middle columns count starting
points with at least two accepted instructions. The last sums the longest
accepted lengths, including single instructions.

| Replay | Any prefix | One result, ≥2 | Allow pairs, ≥2 | Total words with pairs |
| --- | ---: | ---: | ---: | ---: |
| LZ77 | 2,534 | 309 | 517 | 3,389 |
| N64NICCC | 2,246 | 279 | 611 | 2,857 |
| Cube | 294 | 97 | 98 | 392 |

Pairs extend existing prefixes here. The samples overlap, and live cache
misses, short grants and changed blocks can still prevent execution.
These counts measure eligibility only. Neither emulator enables this
path by default.

## One RAM sample

A sampled scalar result cannot report VR4300 arithmetic overflow.
Binding rejects layouts with `checks_overflow`. Use a
[full frame](../chi-translate/README.md#checked-vr4300-arithmetic) instead.

For a [sampled scalar image](../chi-translate/README.md#scalar-providers-with-one-ram-sample),
use `bind_load(slot, key, code, steps, layout)` with the complete
layout from `guest::encode_load`. The single written bit selects the
destination. The binding retains the layout and packs the incoming
registers separately from the sample. The ordinary `stage` and `run`
entry points decline a load binding.

Under the same exclusive grant, authorize one ordinary RAM read at
`chi_frame::address(layout, gpr)`. Check the actual mapping, full
width, permissions, alignment, watchpoints, device boundaries and
cache visibility. Use the ordinary CPU path if sampling can fault,
change guest state or require additional clocks. Pass a fresh
`chi_frame::Sample` to `run_load(slot, operation, key, ticket, live,
grant, gpr, sample)`. The adapter checks the width and recomputes the
address before writeback, including when the destination aliases the
base. A RIP-relative sample uses the fixed linear address bound to the
original PC. It needs the same live mapping and permission checks.
Only the value crosses the provider boundary. A zero return
leaves the GPRs intact. Retire a successful result as for `run`.

On Linux x86-64 with Omega `9d2ca9d19f4`, both examples and a VR4300
load with four XORs matched independent arithmetic for 65,536 inputs
each through the native loader. A separate in-process test replaced
the x86 provider with the VR4300 provider. It checked a short grant,
both writebacks, the old ticket and a write to the code mapping.
These tests used trusted host component descriptions.

## Two word results

For [packed outputs](../chi-translate/README.md#two-word-results-in-one-scalar)
use `bind_words(slot, key, code, steps, inputs, low, high)` with the
same indices passed to `guest::encode_words`. Use `run_words` with the
same arguments as `run` followed by a mutable `u64` for flags. Pass the
live RFLAGS on x86 and a scratch word on VR4300. The adapter writes
only the six arithmetic flags on x86 and leaves the scratch word
unchanged on VR4300. Both VR4300 indices must be distinct and nonzero.
The low and high values can have different signs.

One operation returns both words. The adapter checks all destinations
and stages all inputs before invocation. As with `run`, retire only
the returned steps. An attempt to use `run` with a two-word ticket,
or `run_words` with a single-register ticket, returns zero.

On Linux x86-64 with Omega `9d2ca9d19f4`, the loader ran each packed
example against an independent arithmetic reference on 65,536 inputs.
An additional in-process check compiled and installed the x86 image
with host-issued component metadata. It refused a short grant, then
retired two instructions and preserved non-arithmetic flags. After
replacement, the VR4300 image returned signed words 0x80000000 and
0x7fffffff. The old ticket and a subsequent write to the code were
both detected before another invocation.

## Two full-width results

[dual.omg](dual.omg) retires a [pair of scalar images](../chi-translate/README.md#two-full-width-results)
under one ticket. Load the two verified providers for the exact same
interval and keep their order. Use `dual::bind` with the shared layout,
the decoded instruction count and a fresh image ID for the pair.
A failed bind preserves the previous pair. On successful replacement,
publish the ticket, slot and both providers together. Invalidate
`slot.entry.binding` on writes to the covered physical interval.

Pass both borrowed operations to `dual::run` in image order. The host
must check the executable mapping and supply the live guest bytes and
a single exclusive grant. Use a zero-width sample for register-only
work. For a load, authorize and supply [one RAM sample](#one-ram-sample).
The adapter checks the sample address against the original registers.
Both calls see the same packed arguments. It writes both results only
after both calls return. Only the six arithmetic bits of RFLAGS change
on a flag write. The host still owns RF, the next PC and retirement.
Zero steps request ordinary execution with the registers untouched.

### How often two calls extend a prefix

For each sampled PC, decode complete instructions on the current page.
Keep the longest straight prefix with a successful scalar export,
at most six inputs and at most one read. Compare the existing single
register, load and packed-word exports with the same set plus dual
images. Stop the x86 scan at the first unsupported frame prefix or
16 instructions. For VR4300 use the [same lifted block preparation](#measuring-eligible-prefixes)
as the one-result scan and try up to eight instructions.

| Replay | Samples | At least two instructions before | With dual images | Sum of longest lengths before | With dual images |
| --- | ---: | ---: | ---: | ---: | ---: |
| Alpine boot | 106,207 | 2,499 | 14,900 | 46,121 | 71,199 |
| Alpine file | 4,120 | 40 | 439 | 1,506 | 2,380 |
| LZ77 | 4,096 | 517 | 1,331 | 3,389 | 4,410 |
| N64NICCC | 4,096 | 611 | 1,271 | 2,857 | 3,916 |
| Cube | 4,096 | 98 | 124 | 392 | 425 |

Lengths include single instructions. The intervals can overlap.
Only 1,439 boot samples and 18 file samples admitted three or more
instructions with both paths available. These are translation
opportunities before runtime guards. Neither board enables the
two-call path by default.

A Linux x86-64 host using Omega `9d2ca9d19f4` checked five pairs of
installed images against 65,536 inputs per image. These covered
arithmetic flags, an aliased register copy, and RAM samples on both
ISAs. A separate live compiler and loader test executed ADD and XOR
with the two borrowed operations under one ticket. A short grant
left both RAX and RFLAGS unchanged.

### Cost of calling two images

On Linux x86-64 a paged guest ran `ADD RCX,1` followed by
`CMP RCX,R8`. Each iteration varied the operands and checked RCX,
R8, RFLAGS, RIP and retirement. The three timed paths ran in all six
orders four times each, with 4,194,304 pairs per launch. Times are
medians. Callgrind counts cover a separate run of 65,536 pairs
including process startup and the test loop.

| Path | Host instructions | User CPU ms | Wall ms |
| --- | ---: | ---: | ---: |
| Interpreter | 214,811,076 | — | — |
| Cached dispatch | 59,556,985 | 198.5 | 203 |
| Two local operations via `dual::run` | 56,410,564 | 193 | 196.5 |
| Two direct Chi calls | 50,906,760 | 194.5 | 197 |

The last row calls two trusted shared objects compiled by Omega
`9d2ca9d19f4`. It retains the CPU guard and `registers::stage`, with
specialized RCX and flags writeback. It excludes compilation,
installation and provider dispatch. Even with those advantages, the
15% reduction in host instructions over cached dispatch yielded only
a 2% reduction in user CPU time. This small example provides little
reason to promote every two-instruction match.

## VR4300 word multiply and divide

Use [hilo.omg](hilo.omg) for the
[HI/LO exporter](../chi-translate/README.md#vr4300-word-multiply-and-divide).
Keep a separate `hilo::Slot` with the verified provider. Pass
`bind` the key, exact instruction bytes and the module's input mask.
On a zero ticket retain the old slot and provider. A successful bind
records the destination of every MFHI and MFLO, including repeated
writes and aliases with the sources.

Call `run` with the provider operation, current key and ticket, freshly
validated executable bytes, grant and core state. Use a straight
execution interval without observers or pending events. The adapter
requires the core at the entry PC, outside a delay slot, with no
pending branch. It accepts fixed costs above one cycle per instruction,
including Nostalgia's two-cycle setting. The single-cycle pipeline stays
with the interpreter to account for interlocks and the extra
four cycles for a multiply or 36 for a divide.

A zero return leaves the core unchanged. On success HI, LO and the
selected GPRs have been written. The board advances PC by four times
the returned instruction count and accounts for retirement and clocks.
The adapter never writes r0.

A Linux x86-64 check on Omega `9d2ca9d19f4` installed a signed
multiply and replaced it with an unsigned multiply, then repeated
the test with division. It exercised short grants, source aliasing,
sign extension, stale tickets and an overlapping write. Eleven images
matched 327,680 reference products and 393,216 reference divisions.

Of 4,096 post-boot N64NICCC samples, 57 additional starts began with
a multiply and 107 with a divide. Counting each longest matching prefix
once gave 354 instructions including the copies. There were no additional
starts in the LZ77 and Cube samples. These are translation opportunities.
Nostalgia does not install this provider by default.

## VR4300 single-precision multiply

Use [single_product.omg](single_product.omg) with a verified
[MUL.S image](../chi-translate/README.md#vr4300-single-precision-multiply).
Bind a separate slot with the exact four bytes and input mask 3.
Call `run` with the slot, operation, current key and ticket, freshly
validated bytes, grant and mutable core. The board owns instruction
fetch, observer checks, PC advancement and clock accounting.

The adapter requires CU1, a fixed cost above one cycle, nearest-even
rounding and disabled Inexact traps. It declines a pending branch or
delay slot. It selects FS according to FR, reads both operands before
writing FD and treats f0 as an ordinary register. Either operand or
the result outside the normal range causes a retry. Zero steps leaves
the state unchanged. One step writes FD, clears previous FCR31 causes
and sets the Inexact cause and sticky flag if rounding lost bits.

In 4,096 post-boot samples per replay, 725 Cube starts matched the
opcode. None matched in LZ77 or N64NICCC. The count includes repeated
PCs and precedes runtime guards. The default runner has no new probe.

On Linux x86-64, Omega `9d2ca9d19f4` compiled two images. Each
installed scalar operation matched 65,536 reference products. An
Omega host replaced one with the other and checked short grants,
stale tickets, an overlapping code write and FCR31. Separate native
checks against `execute_cop1_raw` covered two sets of 1,048,576 input
pairs, including both signs, ties, exponents 1 through 254 and
out-of-range results. The second set compared accepted results and
flags, leaving exceptional products to the existing implementation.

For a live cost check, a private Nostalgia `c50705a4` runner used
the same trusted magnitude operation directly at the lifted COP1
case. It selected the registers from the current word and kept the
normal grant and retirement path. This isolates the operation from
the public slot and loader overhead. All seven replay records matched
with the call enabled and disabled, excluding four added counters.

| Cube calls | MUL.S visits | Native products | Other COP1 arithmetic visits |
| ---: | ---: | ---: | ---: |
| 64 | 167,848 | 167,792 | 340,880 |
| 256 | 727,244 | 726,894 | 1,477,884 |

On 64 calls the default runner took 2,268,177,559 host instructions.
The private control took 2,296,216,554 and the native version took
2,311,500,154, excluding compilation. The extra 0.67% over the
control argues against promoting individual products by default.

## Conditional branches

Use `bind_branch(slot, key, code, steps, inputs)` with a matching
[branch image](../chi-translate/README.md#conditional-branches-with-a-scalar-result).
Include the Jcc in the x86 instruction count and the delay slot
in the VR4300 count. At a normal instruction boundary, pass the
live GPRs by read-only reference, the current PC and the flags.

```omega
let steps: u64 = |registers|::run_branch(
    @slot, ops.main, key, ticket, live, grant, @gpr[..], @mutable pc, @mutable flags
);
```

The entry PC must match the key. A successful call already sets
the next PC. Charge the returned instructions once and retain the
board's usual retirement handling. On x86 the adapter sign extends
bit 47 of RIP and replaces only RFLAGS bits selected by `0x8d5`.
On VR4300 it rejects a misaligned PC, leaves the flags word alone
and completes the delay slot before returning. A zero count leaves
the PC and flags unchanged.

On Linux x86-64, Omega `9d2ca9d19f4` compiled and installed the
two linked examples. Each matched 65,536 reference results covering
both outcomes. A separate live replacement test checked the kernel
RIP, arithmetic flags, VR4300 target and rejection on a short grant,
an expired ticket or a write to the code.

## Branches with one word write

Use `bind_word_branch(slot, key, code, steps, inputs, destination)`
with the destination and input mask from the [word branch exporter](../chi-translate/README.md#conditional-branches-with-one-word-write).
Pass a mutable register slice to `run_word_branch`. The remaining
arguments match `run_branch`. Include the conditional transfer and
any delay slot in the grant. The operation reads the original
registers. Neither the updated GPR nor the successor is visible
until all output checks pass.

The adapter zero extends x86 writes and merges CF, PF, AF, ZF, SF
and OF with the incoming RFLAGS. It sign extends VR4300 word
writes and leaves the flags argument alone. Each successful call
already sets the PC. Charge the returned steps once.

With Omega `9d2ca9d19f4`, a Linux x86-64 test host installed the
two example images and compared 65,536 calls per image against
independent arithmetic including both outcomes. An in-process
compiler and provider test then replaced the x86 countdown with
the VR4300 branch. It verified both writebacks, a short grant,
the old ticket after replacement and a physical code invalidation.
These checks used trusted host component descriptions. The board
still owns admission and provider lifetime.

## Branches after a guarded read

Bind a [sampled branch](../chi-translate/README.md#conditional-branches-after-a-guarded-read)
with `bind_load_branch(slot, key, code, steps, layout)`. Keep the
translator's layout with the exact code and image. Use the same
arguments as `run_word_branch` followed by a `chi_frame::Sample`.
Both example loops need a grant of at least three steps.

```omega
let steps: u64 = |registers|::run_load_branch(
    @slot, operations.main, key, ticket, live, grant,
    @mutable gpr[..], @mutable pc, @mutable flags, sample
);
```

The board must authorize a side-effect-free RAM read and keep the
mapping, value and grant stable through the call. Pass the guest-order
value and the original effective address, even if the destination is
the base register. A mismatched address or width, expired ticket,
changed code, insufficient grant or invalid packed result leaves the
registers, flags and PC unchanged. Retire the returned steps once.

On Linux x86-64 with Omega `9d2ca9d19f4`, both installed examples
matched 65,536 reference results each, including both branch outcomes.
An in-process run used trusted host-issued descriptions to replace
the x86 provider with the VR4300 provider. It checked both results,
a short grant, the old ticket and physical code invalidation.

For an x86 [memory comparison or test](../chi-translate/README.md#conditional-branches-on-a-ram-sample)
with no register destination, use `bind_test_branch` and
`run_test_branch`. Pass a read-only GPR slice. Only the canonical
next RIP and arithmetic flags change on success. The sampled and
register-only adapters reject each other’s bindings. A stale ticket,
short grant or mismatched address or width returns zero without
calling the provider.

## Verification

From the Silicon root, run the pure tests with a matching Omega library.

```sh
omega build --offline --compare-tests tools/chi-provider/build.omg
```

The pure tests use local operations. The live check below requires a
compiler and a loader. Neither is needed by the library test plan.

## Running a live installation

[install/main.omg](install/main.omg) is an opt-in Linux x86-64
host check. In one process it translates the two
[single-register examples](../chi-translate/README.md#single-register-providers),
compiles them to native images and installs each using the same slot.
It checks a short grant, the x86 result in RAX, replacement with the
VR4300 image, refusal of the old ticket, r2 writeback and invalidation
by an overlapping write. It needs no guest files or filesystem grants.

Use Omega `b1ab54eb47a` with its matching library. From Silicon's root
run the following on the trusted host.

```sh
omega run tools/chi-provider/install/build.omg
```

Success is silent with exit status zero. The check also attempts a
replacement with just one byte for the component description. The
compiler must report `OutputBufferTooSmall` and the original x86
provider must remain callable.

[compile.omg](compile.omg) uses `compile_chi_to_provider` to obtain the
native image and its matching description together. Pass the exact wire
bytes from a successful scalar export to `prepare` with separate scratch
buffers. Keep the compiler and loader authorities on the host. Never
accept a guest-supplied image or description.

Only `Candidate::Ready` lends the two complete output slices. Pass
them to the loader and bind the resulting provider before
publishing the replacement as described [above](#installing-a-candidate).
On `Refused` or `InvalidLengths`, leave the existing binding alone and
use ordinary dispatch. The loader traps on refusal. Neither emulator
runs this check or requires compiler services during normal execution.

## Installing a byte frame

For the standalone native interface, see
[native frames](../chi-translate/README.md#standalone-native-frames).
The hosted interface here takes only a byte slice.

[install-frame/main.omg](install-frame/main.omg) generates two
[byte-frame providers](../chi-translate/README.md#returning-all-outputs-through-one-provider)
in process. On Linux x86-64 with Omega `b1ab54eb47a`, run the following
from Silicon's root.

```sh
omega run tools/chi-provider/install-frame/build.omg
```

The x86 example tests ADD, CMP and JNE. The VR4300 example branches on
v1 and changes it in the delay slot. Both providers run taken and
fallthrough cases. Before each call the example passes a short buffer
and checks every byte for changes. Success is silent.

[bytes.omg](bytes.omg) transfers the selected inputs and outputs between
the word frame and private byte storage. Supply a fresh, exclusive
536-byte buffer. Keep its provider, layout and execution guards together.
After checking the current code, mapping and grant, use `stage` with
the original registers and one authorized sample, or a zero-width
sample when no load is present. Invoke the verified entry only on
success. A result other than one requests fallback without writeback.

Use `collect` only after success. Finish through
[the frame adapter](../../execution/chi_frame.omg) with the approved
branch target and fallthrough. For a store or copy use `commit_store`
or `commit_copy` with the required board callback. Advance the clock
and retire only after commit. The example owns the whole grant and
uses fixed code with no guest memory accesses.

## Installing a full-width result with flags or a branch

[install-mixed](install-mixed/main.omg) checks three synthetic blocks
on the same host as the byte frame example. Run it from Silicon's root.

```sh
omega run tools/chi-provider/install-mixed/build.omg
```

The x86 examples exercise an ADD followed by CMP and JNE, and a MOV
that overwrites its own base register before JE reads the incoming
flags. The VR4300 example executes a full-width increment in a BEQ
delay slot. The host checks both outcomes, high register bits, short
output slices and refusal of a sample from the wrong address.

Use [mixed.omg](mixed.omg) with the
[matching export](../chi-translate/README.md#returning-one-register-with-flags-or-a-branch).
Keep the provider, slot and ticket together. Bind only after verifying
the mapping and decoding the exact code at the key PC. Supply the
step count including the delay slot, the export's layout and the
decoded target. Use zero for an unused target. After a successful
replacement, retire the previous provider when its last user exits.
Invalidate `slot.entry.binding` on overlapping writes.

Before each call the board must check fetch permissions, mode, traps
and interrupts and authorize any side-effect-free RAM sample. Supply
a zero-width sample otherwise. `run` checks the current PC, ticket,
code bytes, grant and any sample address and width before invoking
the provider. It accepts only defined arithmetic bits and a decision
of zero or one. An incomplete result leaves the CPU unchanged.
On success, charge the returned steps once and apply the architecture's
retirement rules. On zero, resume ordinary execution at the original PC.

### Executing mixed results on a CPU

The [x86 adapter](x86/conditional.omg) scans the body for a supported
register block or guarded read. It decodes the exact short or near
conditional exit with the [same decoder](../../processors/x86-translate/relative.omg)
as the exporter. Supply the matching layout and current executable RAM.
On a data read, call `resolve` before staging the sample. A TLB miss,
an alignment fault or a page crossing requires fallback. Check the
physical range for ordinary RAM, then supply the physical address along
with the guest address, width and little-endian value to `run`. The
adapter rechecks the mapping and returns a window report. The board
still owns the clock debit and the exclusive grant.

For register blocks, `run_registers` returns only the retired count.
It checks the fetch mapping, execution state, live bytes, ticket and
grant on each call. It refuses a binding that needs a sample. Both
paths update RIP, RFLAGS and retirement only on success. Neither
performs a page walk or delivers an exception.

The [VR4300 adapter](delay.omg) binds an active Tier 1 interval with
one conditional branch and its delay slot. Pass the current block,
index and clipped grant to `run`. Enter outside a pending delay slot.
The operation may consume one aligned, resident cached KSEG0 read.
Read watches, misses, changed operations and short grants request
fallback without writeback. A successful exit returns the next PC and
the step count including the delay slot. The lifter applies this exit
and advances Count and Compare once. For example, LW r2,-4(r2) followed
by BNE r2,r0,entry and DADDIU r2,r2,1 can take the branch and finish
with zero in r2 when the cached word is all ones.

### Cost of retiring a short x86 block

Two private Linux x86-64 harnesses used the
[ADD, CMP, JNE comparison](../chi-translate/README.md#returning-one-register-with-flags-or-a-branch).
Each bound one mixed image to matching code in a paged guest with
a warm fetch TLB. The guard and retirement code ran in the native
host. The harness used a direct call to the trusted shared object
at the invocation site. Each iteration varied RCX and R8, then
checked RCX, R8, flags, RIP and retirement. The harness charged
the returned step count to the board.

Each pair below covers 48 interleaved launches on one CPU with no
throttling. Timings are medians for 4,194,304 iterations. A separate
Callgrind run counted host instructions for 65,536 iterations.

| Harness | Path | Host instructions | Wall ms | User CPU ms |
| --- | --- | ---: | ---: | ---: |
| Initial report path | Cached | 69,619,100 | 240 | 237.5 |
| Initial report path | Mixed | 73,484,590 | 250 | 248 |
| Register count | Cached | 70,143,388 | 237 | 236 |
| Register count | Mixed | 65,227,054 | 207 | 205.5 |

The first pair preceded the extraction of the shared writeback
helper. Each comparison uses its own cached control. These figures
exclude compilation, installation, provider dispatch and block
selection. The live installation examples use a Psi host to call
native Chi entries. Omega `b1ab54eb47a` also supports compilation in a
[standalone host](../chi-translate/README.md#standalone-native-branch-example)
with the system installer. Neither emulator enables this path by default.

## Installing a fixed word frame

For a trusted Linux x86-64 host, `guest::encode` produces an entry
that takes one mutable array of 67 words and returns unit. The
[word adapter](native/word_frame.omg) passes the array by reference.
The native body reads inputs and writes outputs directly, without
serializing every word into separate bytes. Run the
[installed examples](../chi-translate/native/main.omg) using the
[build plan](../chi-translate/native/build.omg) to check both guest ISAs.

Bind `LinuxX64WordFrame::call` to the target field of the verified
entry. Keep the placement live until all calls return. Match the
entry with the exact guest bytes, key, instruction count, branch
target and layout that generated it. A verified placement authenticates
neither that association nor the export signature. Calling a byte
entry with this binding would violate the ABI.

Use `frames::bind` and pass the returned ticket to `word_frame::run`.
The host checks the ticket, current PC, bytes, grant and RAM sample
before invoking the entry. The ticket stays on the host. The fixed
array has no short-buffer return path. After the call, the same
publication logic as the byte adapter checks overflow and successor
and lets the board refuse memory writes. Charge only returned work.

For repeated calls within one grant, allocate a mutable `[u64; 67]`
once and pass it as the final argument to `word_frame::run_with_scratch`.
Give each concurrent or reentrant caller its own array. Keep it separate
from the guest registers and board memory. The adapter checks admission
on every call and stages the inputs declared by the trusted layout.
Unused words may still contain earlier values. Treat the array as
private temporary storage, including on rejection. The board should
only use published results and the returned step count.

### Repeated installed calls

A Linux x86-64 adapter probe with Omega `b1ab54eb47a` and the shared
compiler timed one million calls per batch after installation. Each
call reset the destination, checked the step count and checked the
destination value. The reuse case also checked the successor and used
one scratch array per batch. Three launches on a pinned core ran the
fresh cases in table order and the reused cases in reverse. Each
launch discarded the first of 13 batches per case. The table gives
medians of the remaining 36 batches in milliseconds.

| Guest sequence | Fresh | Reused |
| --- | ---: | ---: |
| x86-64 LEA, NOT | 66.64 | 45.85 |
| x86-64 sampled MOV, NOT | 73.80 | 50.85 |
| VR4300 LW | 65.88 | 48.36 |
| VR4300 DADDIU | 72.93 | 48.55 |

These measurements exclude compilation, guest memory lookup and device
scheduling. A separate x86-64 emulator experiment with a specialized
adapter saved 75.7 million host instructions over five million early
Alpine steps. Timing improved there, but varied on a later checkpoint
with fewer installed calls. Choose the storage lifetime using the
caller's workload and keep the fresh path for occasional calls.
