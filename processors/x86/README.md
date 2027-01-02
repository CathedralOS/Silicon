# Silicon x86 compatibility profiles

For a shared scheduler grant, use [window.run](window.omg) with the same
board clock, memory policy and secondary decode storage as `run_clocked_cached`.
If the board already reserved the first tick and both bounds are positive,
`window.run_nonempty` also proves that the scheduler can debit at least one step.
See [grant accounting](../../execution/README.md#grant-accounting) for
partial REP, faults and early returns.

[cpu.omg](cpu.omg) remains the board entry point for creation, stepping, execution windows and interrupts. Start at [decode](decode.omg) for instruction shape and [registers](registers.omg) for state and retirement.

- For an integer instruction start at [scalar execution](integer/scalar.omg). A memory form returns to [dispatch](instructions/dispatch.omg). Follow [writeback](integer/writeback.omg) for flags or [atomic operations](integer/atomic.omg) for exchanges.
- For control flow follow [the stack](memory/stack.omg) for near calls or [gate delivery](system/delivery.omg) for interrupts, faults and returns. [Segment operations](system/segments.omg) share the same frame validation.
- For CPU features, start with [CPUID leaves and profile eligibility](system/cpuid.omg). Follow [model-specific registers](system/msr.omg) for clock reads, MSR validation and writes. The reset core enters through `cpu.startup_msr`, which filters registers before the long-mode handoff.
- For repeated I/O follow [string transfers](memory/strings.omg) back to `cpu.finish_in`. The pending input and split-store progress live in [registers](registers.omg).
- [Operand access](memory/operands.omg) owns translation, split transfers and data breakpoints. Follow it to [paging](memory/paging.omg) and [the TLB](memory/tlb.omg).
- [x87 execution](floating/execute_x87.omg) and [SIMD execution](simd/execute_simd.omg) coordinate operand access with the arithmetic modules in their directories.
- [System gates](system/gates.omg) describe control transfers. [Checkpoints](checkpoint.omg) own the serialized form. The [reset core](../x86-reset/) shares these contracts.

## From instruction fetch to retirement

1. `cpu.run` resolves pending input and checks [debug state](instructions/debug.omg)
   before attempting [fetch_instruction](instructions/fetch.omg). Compatibility
   mode uses its own byte decoder. Long mode translates the next page only
   when decoding needs another byte.
2. `step_with_code` can enter `decode_word` with a board-supplied word.
   A window miss enters `decode_uncached` after the window checks its banks.
   Both paths still validate instruction bytes through [the code cache](memory/code_cache.omg).
3. [Dispatch](instructions/dispatch.omg) samples tracing before scalar execution.
   Follow `remainder` by decoded form and `dispatch_all` by opcode. Check
   [operand groups](instructions/operand_groups.omg) for memory permissions and
   integer operations, [control](instructions/control.omg) for flags and counted
   branches, or [floating-point state](instructions/fp_state.omg) for MXCSR and FX transfers.
4. Dispatch checks completed REP elements and retirement before raising a trap.
   The caller handles [fault delivery](system/delivery.omg) and the remaining budget.
   Reset uses the same handlers through the public `cpu.omg` interface.

## Cached execution windows

Start at `window` in [cpu.omg](cpu.omg). It checks the executable page,
then chooses a path according to who owns the clocks. A normal window with
no usable page takes one step. A reserved window can return zero steps.

| Path | Where to follow the grant |
| --- | --- |
| Normal or clocked | [run_cached](windows/grant/grant.omg) tries to [resume](windows/grant/resume.omg) a pending REP or register loop before entering the cache loop. A fault exits through one delivery point. |
| Quiet interval | [run_quiet](windows/grant/quiet.omg) stops before a bus callback. A branch to another page requires a new translation check. |
| Speculative reads | [resume_trace](windows/grant/reads.omg) revalidates the body, saves the incoming registers and restores them on a refused reservation. |

[Decode](decode.omg) classifies full-width MOV immediates and self-XOR
or self-SUB once. A self-operation still supplies both operands to a
register loop or translated span. Byte and word CMP or TEST can use
[the same arithmetic](windows/wide_ops.omg) as a wide register operation
when both inputs occupy low bits. An AH through BH operand without REX
still needs [scalar extraction](integer/scalar.omg). The grant retains
control of retirement, including RF and interrupt shadows.

A taken backward branch can enter [loop validation](windows/grant/back_edges.omg).
Follow register-only loops to [plan execution](register_loop.omg), a single
leading RAM instruction to [stream execution](windows/grant/stream.omg), and
multiple loads to [read traces](windows/grant/reads.omg). For stale code,
check [byte validation](windows/grant/validation.omg) before the handler.

- [Eligibility](windows/eligibility.omg) checks translation, permissions and resume state. A matching loop shape allows another probe. The probe still has to validate current bytes.
- For indexed loads, updates, forwarding and vector copies, start at [indexed execution](windows/indexed.omg). A refused grant can suggest a trip length without advancing the CPU. The board can use [block operations](windows/blocks.omg) after excluding other RAM observers.
- For a register or flag difference, check [wide operations](windows/wide_ops.omg). The caller chooses quiet retirement or a full commit.
- For a missed data translation, check [RAM access](windows/ram.omg). It uses the board's `CodeMemory` and `DataRange` contracts. A partial REP charges a tick and leaves RIP on the same instruction.
- For a read loop that ends early, check [guarded execution](windows/guarded.omg) against [read plans](read_loop.omg). A complete trip can skip dead flags. The exact walker takes the remaining steps.

The [TLB and window tests](tests/tlb_tests.omg) cover refused grants,
late faults, register retirement and page crossings.

## Legacy memory types

The [legacy decoder](../x86-reset/legacy.omg) accepts [AAD](https://www.felixcloutier.com/x86/aad) and [AAM](https://www.felixcloutier.com/x86/aam) in 16-bit and 32-bit code. Both use an immediate byte radix. The [integer operations](../x86-reset/operations.omg) update SF, ZF and PF from AL and clear the three undefined arithmetic flags. AAM with zero radix reports a divide error. LOCK raises an invalid-opcode fault before arithmetic.

For a legacy-only board set `state.mtrr.present` before running the reset core. The [register bank](../x86-reset/mtrr.omg) advertises MTRR support and a 36-bit physical address width through CPUID. It implements eight variable pairs, eleven fixed registers, a read-only capability register and the default type. Invalid types and reserved bits fault before retirement. The register layout follows the [MTRR reference](https://wiki.osdev.org/MTRR). These registers model configuration and readback only. The physical bus remains coherent. Preserve the whole reset state for replay. This option defaults off and does not extend to the separate long-mode CPU.

## Protected-mode startup

The reset core accepts zero-based 32-bit legacy code segments with a
finite inclusive limit. A far jump checks its target before loading CS.
Subsequent fetches check the cached limit, including the last byte of a
multi-byte instruction. Long-mode entry and 32-bit DS, ES and SS descriptors
still require the full limit. An unsupported segment load reports the
initiating opcode. Protected interrupt and trap gates check the handler
offset against the target code descriptor before writing the stack.
Successful entry refreshes the cached CS limit even when the selector
is unchanged. IRETD checks the return descriptor independently.

For writable expand-up FS and GS descriptors, the reset state caches the
base and the segment length when the selector is loaded. A zero
`fs_span` or `gs_span` means no additional bound. Null selectors use the
separate invalid selector mask. A [POP into a segment register](https://www.felixcloutier.com/x86/pop)
commits the stack increment only after a successful descriptor load.
Checks use the effective offset before adding the base. A repeated string
transfer checks its source once per iteration. Vector and x87 operations
use their full memory operand widths and retain unit fault priority.

In the reset core, set CR0.PE and CR0.PG and leave CR4.PAE
clear to use the two-level [32-bit walk](https://cdrdv2-public.intel.com/782157/325384-sdm-vol-3abcd.pdf#page=114).
It accesses 32-bit entries, handles 4 KiB pages and adds 4 MiB
pages when CR4.PSE is set. CPUID does not advertise PSE-36. The
walker checks permissions at both levels and updates accessed and
dirty bits via supervisor bus cycles. String port input uses the
same translations as fetches, descriptors and ordinary data transfers.

Reset tests switch the executing instruction page on MOV CR0, retry
a write-protected store, perform INSB and turn off paging again.
A separate case takes a timer interrupt with an upper-half stack alias
and returns through IRETD. Flat 32-bit user code can enter the kernel
through a protected gate with a TSS stack switch or through SYSENTER.

With CR4.PAE set and EFER.LME clear, the core loads the four directory
pointers together on entry to [legacy PAE](https://cdrdv2-public.intel.com/782157/325384-sdm-vol-3abcd.pdf#page=119).
Writes to CR3 reload them, as do changes to PG, CD, NW, PAE, PGE and
PSE that leave PAE paging active. An invalid present pointer faults
before any of the four registers change. Edits in memory do not change
the loaded pointers. Version 2 bootstrap checkpoints preserve them in
words 135 through 138 when active.

The 64-bit entries support 4 KiB and 2 MiB mappings, supervisor write
protection, NX and reserved-bit checks. Split data transfers translate
both pages before touching operand bytes. Enabling paging with both
PAE and LME set selects the four-level path to long mode instead.
The IA32 OVMF build supplied with QEMU 11.0.2 went through PEI, DXE
and the boot manager to the UEFI shell under OsEmu with 256 MiB.

For RAM-backed page tables, `cpu::set_tlb(@mutable state.cpu, true)`
enables the same 64-entry translation cache in all three paging modes.
Instruction fetches use 4 KiB slices. Data walks through 2 MiB, 4 MiB
or 1 GiB leaves can cache one aligned 2 MiB slice. A collision with
a resident instruction entry falls back to ordinary 4 KiB indexing.
RAM and MMIO dispatch still check each physical access. The cache distinguishes
instruction fetches, reads and writes, supervisor and user accesses,
WP and NXE. The first write still walks the tables to set Dirty. Failed
walks leave no negative entry. INVLPG, MOV to CR0, CR3 or CR4 and
writes to EFER flush the cache. Board code that changes a mapping out
of band must call `cpu::flush_tlb` before resuming.

Configure the destination using `checkpoint::summary(input).tlb_enabled`
before restoring. The version 2 bootstrap record packs two 32-bit linear
tags per word in words 144 through 175, followed by full physical frames
in 176 through 239. This preserves guest edits awaiting invalidation.
Bit 5 of each tag identifies a 2 MiB data entry in both record formats.
Its linear and physical bases must be aligned. Earlier records load
with 4 KiB entries. Older readers reject live large entries. With
caching disabled those words stay zero, as in older images.

The reset core shares the MMX and SSE execution paths with long mode.
In 16-bit code the actual 66 prefix selects an XMM operation where the
unprefixed instruction selects MMX. CR4.OSFXSR enables XMM operations.
[MOVNTI](https://cdrdv2-public.intel.com/782151/253667-sdm-vol-2b.pdf#page=100),
CRC32 and POPCNT use the general registers. They work with OSFXSR
clear and do not access the x87 or XMM state.
The legacy decoder resolves segment bases and address sizes before
execution, including the implicit DS:(E)DI operand of
[MASKMOVDQU](https://cdrdv2-public.intel.com/782151/253667-sdm-vol-2b.pdf#page=10).
The x87 data pointer records the offset within the selected segment.
SIMD and x87 check the 64 KiB real-mode limit and reject transfers that
wrap the linear address space. Bounded FS and GS accesses also check
the cached protected-mode length.

## Caller-owned decode cache

`run_clocked_cached` accepts caller-owned zeroed entries. An empty slice
uses the inline cache alone. The standard bank (`EXTRA`) has 65,536
entries. With at least `LARGE_BANK` entries the CPU uses 262,144 slots.
Smaller slices retain the 16-bit index and skip slots beyond their end.
Use `bank_slot(rip, capacity)` for observations and check the result
against the slice length. `extra_slot(rip)` gives the standard index.
Both fold all 48 low virtual address bits and preserve the same low six
bits for loop retry counters. Each hit compares current instruction bytes
at the mapped address. The cache stores no guest state and can be
discarded at a checkpoint.

For short, byte-matched secondary hits, the decoder identifies register
MOV, arithmetic, shifts, rotates, unary operations and LEA with 32-bit
or 64-bit operands. These instructions, relative branches and hints can
retire directly from the cache lookup. The CPU evaluates register values,
shift counts, flags, effective addresses and branch conditions on each
attempt. MOVZX from a low byte or word uses a predecoded source mask.
Legacy high-byte reads and partial register writes still use the
subregister path.

### Reserved RAM intervals

A board that excludes interrupts, DMA, other cores and device deadlines
through the entire budget can call `try_quiet_window` with the unified
RAM contract. The caller owns clock settlement. The CPU never calls the
clock or the device bus here. A zero return leaves the pending attempt
with the caller. A positive return counts retired instructions, including
taken branches. Charge only that prefix and resume at the resulting RIP.

An optional [page profile](../x86-translate/README.md#selecting-spans-by-page)
lets a board use `cpu::profiled_page` to decide when to offer a grant.
The default returns false. This hint carries no fetch or clock authority.
After any ordinary execution, check the current page again before
offering another interval.

The CPU checks the execution context and instruction translation on entry.
It follows branches, checks live instruction bytes on each step and
uses cached data translations for ordinary RAM. On a page change the
destination needs its own executable TLB hit and valid RAM frame. A
store can modify a later instruction, even on the next page. A byte
mismatch, declined RAM operation, translation miss, pending exception
or instruction needing normal dispatch stops the run before that
attempt. Even a warm REP stays on the normal clocked path.
No extra state is needed in a checkpoint.

Clocked and quiet windows can reuse decodes of 9–15 bytes. Check the first
eight bytes, then probe a second qword starting at byte seven and
compare only the remaining instruction bytes. Both probes must stay
within the page and the board must accept both. A mismatch or refusal
returns to incremental fetch.

### Register loops

Start at [register_loop.omg](register_loop.omg). The [backward branch](windows/grant/back_edges.omg)
builds the plan with `append` and `prepare`. For a later grant, [resume](windows/grant/resume.omg)
checks the bytes before `entry` locates the stopped instruction.

- For flags or partial trips, follow `execute` to [operations](register_loop/operations.omg).
  A complete, unobserved trip can use `run_body` to update only register values.
- For a counted loop, `intermediate` checks for an [IMUL chain](register_loop/multiply.omg).
  Otherwise it tries [accumulation](register_loop/accumulate.omg) and then
  [paired LEAs](register_loop/address.omg). A declined optimization runs the ordinary body.
- For an indexed read, `stream` and `gathered` share the [load reduction](register_loop/loads.omg).
  Both leave the last register tail for `execute`. The register and load paths share
  [operand checks and rotation distances](register_loop/reduction.omg).

After a taken backward branch the CPU can reuse up to eight register
operations and the closing branch on the same executable page. The CPU
checks the complete body against live bytes before reuse. It skips flag
writes only when a later operation overwrites them before any use.
Most plans expire when execution leaves this run of the loop.

For register loops ending in a 32-bit or 64-bit INC or DEC and JNZ,
the CPU can predict the number of complete iterations from the counter
and remaining budget. No other operation can write this counter or
consume carry. INC and DEC overwrite every arithmetic flag except CF.
In the register plan each operation either preserves CF or computes
it from operands, including rotates with a fixed count. The last full
iteration therefore recovers the live flags even when every instruction
preserves CF. A memory prefix still requires a full flag writer in
the register tail. A declined reservation falls back to testing the
branch after each iteration.

Register plans accept LEA with a register base and 64-bit addressing.
Read both operands before updating the destination. A pair of LEAs
can update two accumulators in sequence using the counter and the
first result as inputs. When the three registers are distinct and
have the same width, the CPU advances the scaled counter by a fixed
increment and keeps both results in local variables. The first
accumulator may rotate after the second update. All arithmetic wraps
at the operand width. Other supported combinations use the ordinary
register plan.

Register plans also support two- and three-operand IMUL on 32-bit
and 64-bit registers. The immediate forms read the ModRM source
even when the destination is different. A result with live flags uses
the full signed product. CF and OF reflect signed overflow. Other
arithmetic flags follow the interpreter.

When a binary operation combines an accumulator and the independent
counter, the following products may depend entirely on that result
`x`. Track a factor and degree for each defined register. Multiplying
by an immediate changes the factor. Multiplying two linear terms
gives a quadratic term. Keep a single recurrence for the accumulator
over intermediate trips. Using 64-bit wrapping arithmetic preserves
the low 32 bits as well. Run the last intermediate trip normally to
publish all temporarily written registers with the right width.
An unrelated input, inconsistent width or higher degree keeps the
ordinary register plan. The full final trip and any partial tail
still use the normal flag rules.

One proven counted loop may stay in the CPU across clock windows. Its
transient cache records the bytes, instruction boundaries and two views
of the register operations. The complete trip may omit overwritten
flags. A partial trip at the end of a window must produce every flag.
The cache is disposable and does not appear in checkpoints.

At a new window, recheck the instruction TLB, the entry address and
every byte of the loop including its closing branch. Decline a stopped
JNZ if ZF is set. Only windows of at least 18 attempts can use this
path, leaving room for a full trip even after a partial start. Near
counter exhaustion, with pending debug state or an interrupt shadow,
or after a byte mismatch, resume ordinary dispatch.

Boards opt in with `WindowClock::register_block`. The current attempt
has already been charged. After a taken branch the request covers
complete iterations including their closing branches. For a validated
restart it covers the remaining `limit - 1` clocks, which can end at
any instruction boundary.
The board must guarantee stable code and routing, with no observable
events or changes to interrupt eligibility during these clocks. Decline
without advancing time if an event might occur. A decline or a shorter
remaining budget resumes ordinary instruction-by-instruction dispatch.

A unified clocked RAM window can also reuse loops beginning with one
direct load, memory-source ALU operation or store before the register
operations. The CPU recalculates the effective address and verifies a
canonical address, the matching data TLB entry and a page-contained
qword in the RAM range on every ordinary iteration. The fetch frame is excluded,
including writes through a second virtual mapping. A rejected iteration
returns to ordinary execution at the memory instruction, preserving
page fault and access/dirty bit behavior.

Loads use only side-effect-free RAM peeks and defer register changes
until clock reservation succeeds. Stores require a separate opt-in via
`WindowClock::store_block`. The board must perform the exact-width RAM
write and charge the full iteration together or decline both. Reject
device windows, alternate aliases of the code backing and any possible
intervening observer. Split flash and RAM windows never use this path.

When a 32- or 64-bit MOV store immediately precedes a MOV load of
the same width at the same base and displacement, `try_indexed_window`
can forward the stored value as a register copy. This requires a fixed
base throughout the loop, an independent INC or DEC counter followed
by JNZ and matching warm read and write translations outside the code
frame. The ordinary path must first resolve any translation miss.

The CPU computes complete intermediate trips in private registers.
If the copied value is only read as a source and the original source
stays available, those trips can use it directly. Otherwise they keep
the copy, including when the loaded register is itself updated. The
last trip supplies the only observable store and recomputes the copy,
flags and branch. The board must exclude observers across the entire
grant and accept this single write through `store_block` together with
the remaining clocks. The first clock has already been charged. On
refusal no speculative state is published.

A counted JNZ loop starting with a base-relative 32-bit or 64-bit MOV
can reuse one RAM read per quiet window. The load cannot target its
own base and the register tail must preserve both base and destination.
The core revalidates the trace from the current mapping. A partial first
trip finishes with the old register value, then the next MOV requires
a fresh, page-contained RAM peek through an existing read translation.
An expired translation, changed instruction or denied reservation rolls
back the partial trip. No data value is cached between windows.

For reductions that consume a register held constant across the loop,
the input has zero stride. Only the independent counter advances.
Complete trips use the same register execution and final flag updates
as other counted loops. Declining a reduction keeps the ordinary
register plan available.

### Read-only loops

An unconditional back edge can also close a read-only trace of up to
16 instructions. Revalidate the instruction bytes, allow only pure
RAM reads through current translations and save the register state
until the clock grant succeeds. A failed first trip or a refused grant
must leave the CPU at the original loop entry.

For CMP or TEST followed by JZ or JNZ, evaluate the zero condition
directly on complete trips. The body may only contain register and
read operations that do not consume flags. Leave at least the next
comparison for ordinary execution. It overwrites all arithmetic flags
before a stop can expose them. On a translation miss or unsupported
operation, discard speculative work beyond the last committed trip
and use full flag updates to locate the exact exit. Partial trips
always use the full updates.

Each guarded attempt lowers the validated body to a temporary plan.
Copies, increments and constant logical shifts use one register
transform. A memory-source binary operation can absorb a preceding
shift of its destination if neither address register uses that
destination. A subsequent self-copy can narrow the result across
independent transforms. High-byte operands, variable shifts and
segmented or address-size overrides use their decoded operations.
Every read needs a live translation and a board-approved RAM range.
Charge the original instruction count for each successful trip.

For an equality exit, a cursor updated by a constant can feed a
single memory reduction. An optional independent accumulator can
consume the previous result before the cursor advances. The cursor
and comparison must use the same width. A register limit and a
separate address base must remain invariant. The CPU checks these
dependencies on the lowered operations, then keeps the recurrence
in local values. The first read on each linear page requires a
canonical address and a matching positive TLB hit. During this
read-only grant the page translation stays valid. Each qword still
passes both the range check and the board's memory probe. A miss
returns only complete trips to the exact walker, and a refused clock
grant rolls back the entire attempt.

The [table reduction](read_loop.omg) recognizes a byte stream that
indexes a 256-entry dword table. It requires a 64-bit cursor advancing
to an invariant limit. Each byte XORs with the high byte of EAX to
select a word. The word XORs with the shifted accumulator and a swap
leaves the index in the temporary register. The table can contain
arbitrary data. Recognition uses the lowered operations and register
dependencies, without a guest address or a training profile.

For four or more complete trips, validate two page-contained RAM
views for the duration of the read-only grant. Include the padding
needed for the last qword probe in each view. A split table, a TLB
miss or a board declining either view selects the ordinary plan.
The exact walker handles the final comparison, partial iterations
and faults. No view survives a grant. See the [Alpine replay](../../execution/ranking.md#alpine-table-reads).

An optional build-time profile can handle the same guarded trips.
The default `read_profile.omg` always declines. A replacement emitted
by `x86-translate/read_emit.omg` receives the freshly lowered plan and
its header. A return of `0xffff_ffff_ffff_ffff` requires unchanged
registers and selects the ordinary reduction or plan interpreter. Zero discards
speculation and runs the exact walker. Positive counts must represent
whole trips and reserve the next header. Memory operands use the same
`read_word` translation and RAM checks as the ordinary path. The
profile receives no mutable board or CPU state besides the registers.

The CPU remembers the entry and final jump of a successful read loop
until another loop replaces them. These two addresses are hints and
are absent from checkpoints. A board with a longer quiet interval
can check `read_candidate` and call `try_read_window` using the same
unified RAM contract. The CPU checks the whole instruction sequence
and the unconditional back edge again. A restart in the middle must
match an instruction boundary. Execute the remaining suffix with full
flags and require a return to the head before resuming complete trips.
A declined grant restores the original RIP, retirement count, flags
and registers, including any changes from that suffix. The first
clock is already charged, so the board reserves the issued count
minus one. A zero result leaves the original attempt to the caller.

For MOV followed by INC or DEC of its scaled index and JNZ,
`WindowClock::store_run` can accept several iterations together.
The scale must match the 4- or 8-byte operand size and the base must
remain fixed. The CPU clips the count at the page edge, counter exit
and instruction budget, then checks both ends against the same writable
translation. `StoreRun` describes non-overlapping writes in ascending
address order, with either a constant or an incrementing value. Only
use `write_run` on ordinary RAM when the board can defer every event
for the full grant. On refusal the CPU retries a single iteration.
The last INC or DEC supplies the flags and preserves incoming carry.

`run_clocked_split` accepts separate `CodeMemory` implementations for
instruction fetches and data. Firmware can execute from an immutable
flash window while reading and writing ordinary RAM. The code cache
bounds still restrict instruction fetches. The data view must independently
check each physical access against live RAM mapping, routing and wait
states, declining without side effects on any mismatch. Only warm
translations with matching permissions and page-contained operands qualify.
A declined transfer goes through the standard bus path.

Within a window the fetch tag supplies the current privilege, write
protection and NXE bits. Every data access still checks the root,
valid bit, linear page and access kind. A cached load cannot authorize
a store. The decoder distinguishes base-plus-displacement register
MOV and MOVZX from indexed, FS/GS and address-size override forms so the
latter retain full effective-address calculation. A narrow store checks
the original memory width and falls back if the board declines it.

Boards can opt into `WindowClock::repeat_store` to continue forward
`F3 AA` (REP STOSB) within a single writable RAM page. The core checks
the opcode again, rejects the fetch frame and stays within both RCX
and the caller's remaining budget. The board must combine only stores
with no wait states, aliases, device effects or intervening events.
Successful callbacks include all additional clocks. Declined requests
resume the usual one-element path. Retirement occurs only on completion.

`WindowClock::repeat_copy` extends this contract to forward `F3 A4`
(REP MOVSB). Both translations must be warm, with a read entry for
RSI and a write entry for RDI. Clip to the earlier 4 KiB boundary
even on a large page. The selected spans must be physically disjoint.
The destination cannot be the active instruction frame. The board
must check both complete spans for ordinary memory and reject any
additional aliasing through its own routing. Overlapping byte streams
can depend on earlier writes in the same instruction.

The optional `WindowClock::repeat_dwords` callback covers forward
`F3 A5` (REP MOVSD) in 64-bit mode. The count is in elements. Move
four bytes per attempt and account for exactly `count - 1` additional
clocks. The core compares physical ranges in bytes and stops before
an element crossing either page boundary. The source follows the same
read rules as MOVSB. The destination can be outside the code bank.
Check its full physical range against live bus routing on every call.
Only accept a contiguous, side-effect-free backing with no aliases,
intervening observers or wait states. For example, a linear framebuffer
may qualify while its control registers must take the normal bus path.
Refusal must leave both memory and time unchanged.

Two optional callbacks extend the ordinary RAM path to forward
`F3 48 A5` (REP MOVSQ) and `F3 48 AB` (REP STOSQ). For both
`repeat_qwords` and `fill_qwords`, the count includes the first
clock and measures eight-byte elements. A fill repeats all 64 bits
of RAX. A copy requires disjoint source and destination spans.
Check both ends of the physical range, including unaligned elements.
The core clips to complete elements within a page and excludes the
current fetch frame as a destination. As with the byte callbacks,
declining leaves time and memory unchanged. The default is to decline.
The first element still uses ordinary dispatch. A partial transfer
leaves RIP on the prefix and keeps the interrupt shadow. The final
element retires once and advances RIP by three.

Use `try_repeat_window` only after the first clock and interrupt
arbitration, with a budget that cannot cross an observable event.
It accepts a pending repeat, revalidates the instruction and updates
TSC by the actual count, which can be shorter than the budget. A
zero result leaves the CPU and board ready for normal dispatch.

On macOS arm64 with OsEmu `da29b1f`, these were host instructions retired
for two fixed runs from OSFC checkpoints, including restore and excluding
checkpoint output. Counts are rounded to billions. These measurements
are workload specific.

| Guest | Machine steps | 16,384 entries | 65,536 entries | 262,144 entries |
| --- | ---: | ---: | ---: | ---: |
| Ubuntu Server 24.04.4 after getty.target | 240,000,000 | 129.1 | 122.8 | 121.6 |
| Alpine 3.22.2 after firmware reboot | 200,000,000 | 127.9 | 97.3 | 93.1 |

The middle size added about 4 MiB to the Ubuntu process peak. The largest
added another 15 MiB. Separate runs saving both guests at the same
boundaries produced identical SHA-256 hashes at the first two sizes.

### Counted loop measurements

On Linux x86-64, compare Silicon `fdf99e2` with the register cache
using two builds of OsEmu `c4bcb9f` and the same release Omega binary
(SHA-256 `cd3a6cb787cd46e7a0f4550a25d0310b70c38244ba490be236e66142c8510dda`).
From the OsEmu root, set up the baseline, candidate and QEMU links
as described in `tools/cpu-bench/README.md`. Use separate directories
for runs that regenerate the ROMs.

```sh
taskset -c 4 build/cpu-bench/cpu_bench --long --steady --compare
taskset -c 4 build/cpu-bench/cpu_bench --high --steady --compare
taskset -c 4 build/cpu-bench/cpu_bench --long --steady --target
```

Median loop time in milliseconds for 8,388,608 iterations, five
measured trials after one warm-up. Both paired comparisons passed.

| Placement and workload | Baseline | Cached | Time change |
| --- | ---: | ---: | ---: |
| Low arithmetic | 561.116 | 347.907 | −38.0% |
| Extended arithmetic | 451.573 | 284.440 | −37.0% |
| Low memory | 1183.101 | 1260.923 | +6.6% |
| Extended memory | 1115.824 | 968.866 | −13.2% |

Memory timings moved in opposite directions and other host work
continued on separate CPUs. An earlier experiment that selected
partial-trip flags in the shared executor failed one extended-memory
comparison. This version keeps that selection out of the memory loop.
The separate low-placement target run failed both gates. QEMU 10.0.13
TCG took 16.394 ms for arithmetic and 86.779 ms for memory, versus
361.927 and 1214.342 ms for OsEmu. These timings cover synthetic
loops, excluding firmware startup.

The OsEmu `tools/cpu-replay` suite passed all 40 checkpoint comparisons
with each placement of the steady long-mode ROMs. The protected-mode
ROMs were unchanged across both runs. The register-window differential
in `tlb_tests.omg` also checks every entry and stop position, a refused
clock grant, a changed immediate, a changed branch displacement, an
overridden ZF and counter exhaustion against single stepping.

### Integer XMM operations

Common SSE2 register instructions use the register execution path.
PCMPEQB, PCMPEQW and PCMPEQD compare all lanes of each 64-bit half
in parallel. The decoder retains register indices, never register
contents. Execution rechecks CR0 and CR4, so changing the task state
or disabling SSE still causes the appropriate exception on a cache hit.

Full-width MOVDQA, MOVDQU, MOVAPS, MOVAPD, MOVUPS and MOVUPD can use
direct RAM windows. Both halves must lie on one page with the required
permissions, alignment and board approval. Loads stage both qwords
before changing the destination. Stores require a writable translation
and a board opt-in via `CodeMemory::poke_pair`. This operation must
write all 16 bytes or decline without effects. The ordinary path
handles device accesses, page crossings, scalar variants and exceptions.

On macOS arm64, 850 million machine steps from an Ubuntu Server 24.04.4
installer checkpoint took 354 to 358 billion host instructions in two
runs, down from 424 to 425 billion at Silicon `28a1d64`. The counts
include restoring the 4 GiB machine. An Alpine BusyBox checksum workload
used about 25.6 billion host instructions in both versions. Separate
checkpoint comparisons matched byte for byte after 150 million steps
on Ubuntu and 12 million on dual-core Alpine.

Use the optional x86-64-v2 profile to test guest loaders and libraries that
select optimized code through CPUID. The default CPU keeps the original
feature mask. A board can separately enable CMPXCHG16B, LAHF/SAHF and
PREFETCHW by registering RAM for 16-byte atomic operands.

Both profiles accept the F2 BND prefix on near calls, jumps, returns
and conditional branches. This includes an ENDBR64 linkage stub followed
by an indirect RIP-relative jump. The CPU has no MPX bounds state.
See the [Intel instruction prefix definitions](https://cdrdv2-public.intel.com/843847/253666-sdm-vol-2a-dec-24.pdf#page=32).

## Enabling x86-64-v2

Configure the CPU before the first instruction or before restoring a
checkpoint. For example, a board with ordinary RAM from 1 MiB up to
256 MiB can use the following setup.

```omega
|cpu|::set_extended_ram(@mutable processor, 0x100000u64, 0x10000000u64);
let enabled: bool8 = |cpu|::set_x86_64_v2(@mutable processor, true);
```

Check the return value. Enabling requires room for an aligned 16-byte
operand in the half-open physical address interval. Clearing or shrinking
that interval until no such operand fits also clears the profile. Calling
the setter with `false` keeps the registered RAM interval.

The board holds the bus for the entire step. Each allowed pair of aligned
qword reads or writes must complete without a fault. The default
`HardwareBus64::allows_atomic16` permits every address in the interval.
Override it to exclude holes, device aliases, flash and any other locations
that cannot meet this guarantee.

The profile adds SSE3, SSSE3, SSE4.1, SSE4.2 and POPCNT to the RAM-enabled
feature mask. Leaf 1 ECX becomes `0x00982201`. Extended leaf `0x80000001`
ECX stays at `0x101`. Vendor selection, APIC and physical address width
are independent. Version 1 CPU checkpoints record the setting in bit 5
of word 3. A mismatch in either direction returns `BoardMismatch` and
leaves the destination unchanged.

## Coverage and limits

The profile controls feature discovery. Some instructions also execute
when their CPUID feature is hidden. The interpreter reports unsupported
encodings explicitly. Guest software requiring AVX, XSAVE, BMI or
MONITOR/MWAIT cannot rely on this profile.

[ENTER](https://cdrdv2-public.intel.com/868140/253666-089-sdm-vol-2a.pdf#page=414)
uses the low five bits of its nesting level. It checks each stack slot
and the final stack pointer for paging faults before copying enclosing
frame pointers in push order. A physical bus failure during the copy
can still leave completed writes visible.
[XLAT](https://cdrdv2-public.intel.com/858449/334569-088-sdm-vol-2d.pdf#page=40)
adds unsigned AL to the table base at the selected address size before
applying any FS or GS base.

[ROL and ROR](https://cdrdv2-public.intel.com/782151/253667-sdm-vol-2b.pdf#page=530)
rotate across the operand, while RCL and RCR include the carry bit.
All four compute the result directly, including a 65-bit rotation for
a qword with carry. A masked count of zero preserves all flags. Counts
above one retain the prior overflow flag where hardware leaves it
undefined. The tests compare every masked count at all four widths
against a one-bit model with both starting carry values.

The eight x87 transcendental instructions use integer arithmetic, including
the [66-bit approximation of π](https://cdrdv2-public.intel.com/874240/325462-090-sdm-vol-1-2abcd-3abcd-4.pdf#page=227)
for reducing periodic arguments. The approximations target the documented
input ranges. Last-bit rounding, unmasked exceptions and SIMD estimates
can differ from physical CPUs.

### Floating-point context switches

The CPU reports CPUID leaf 7 EBX bit 13 clear. It records the x87
[instruction and data selectors](https://cdrdv2-public.intel.com/843827/253665-sdm-vol-1-dec-24.pdf#page=211)
with the corresponding offsets. The low 32 bits of checkpoint word 99
hold FCS followed by FDS. Older checkpoints restore both as zero.
The protected-mode environment and FXSAVE layouts preserve the selectors.
In [real-address mode](https://cdrdv2-public.intel.com/843827/253665-sdm-vol-1-dec-24.pdf#page=214)
the 14-byte x87 environment holds 20-bit pointers and the 28-byte
environment holds 32-bit pointers. Both include the 11-bit opcode.
FLDENV and FRSTOR clear the saved selectors on real-mode loads.
FXSAVE64 uses full 64-bit offsets instead and FXRSTOR64 clears both
selectors.

[FXSAVE and FXRSTOR](https://cdrdv2-public.intel.com/868140/253666-089-sdm-vol-2a.pdf#page=525)
raise vector 7 when CR0.TS or CR0.EM is set. In compatibility mode
they transfer XMM0 through XMM7. In 64-bit mode they transfer all
sixteen XMM registers, with or without REX.W. Only the defined prefix
is transferred, leaving the software-owned tail untouched.

## Exception delivery

With `deliver_gates` enabled, instruction faults enter the guest IDT at
the faulting RIP without retiring the instruction. UD2 explicitly requests
vector 6. Invalid selectors preserve their error codes. A fault while
entering an interrupt or exception can redirect delivery to another handler
or to a double fault. If the CPU also faults while entering the double-fault
handler, it returns `GateFault { vector: 8, error: 0 }`. Treat this as a
terminal shutdown until the board resets the CPU. Physical bus failures
and unknown instructions remain separate exits for diagnostics.

The board holds a separate [NMI](https://cdrdv2-public.intel.com/835754/253668-sdm-vol-3a.pdf#page=204)
latch until `nmi_ready` permits `nonmaskable_interrupt`. It wakes HLT and
enters vector 2 even with IF clear. This core inhibits NMI during the
one-instruction MOV SS and STI shadows. An unfinished INS or pending
single-step trap also takes precedence. Further NMIs wait until
[IRETQ](https://cdrdv2-public.intel.com/868140/253666-089-sdm-vol-2a.pdf#page=601),
including an IRETQ that faults. Software INT 2 leaves NMI blocking
unchanged. With gate delivery disabled the external handler receives
`Interrupt { vector: 2 }` and must clear `nmi_blocked` on return.
Version 1 checkpoint word 31 bit 9 preserves blocking across a restore.

[Alignment checking](https://cdrdv2-public.intel.com/874240/325462-090-sdm-vol-1-2abcd-3abcd-4.pdf#page=3385)
requires CPL 3, CR0.AM and RFLAGS.AC. A misaligned scalar data access
checks page permissions before reporting vector 17 with error code zero.
INS performs these checks before requesting a device read. SGDT and
SIDT check the descriptor address once and transfer six bytes in
[compatibility mode](https://cdrdv2-public.intel.com/782151/253667-sdm-vol-2b.pdf#page=619)
or ten bytes in 64-bit mode.

## Cache line flushes

CPUID leaf 1 reports CLFLUSH in EDX bit 19 and eight 8-byte units per
line in EBX bits 15 to 8. A [CLFLUSH](https://cdrdv2-public.intel.com/868140/253666-089-sdm-vol-2a.pdf#page=262)
checks its byte address at the current privilege level, including page
permissions. Successful translation sets Accessed and leaves Dirty
unchanged. CLFLUSH runs independently of the SSE and x87 controls.

The interpreter issues stores synchronously in guest order and has no
write-back data cache. The instruction therefore retires after translation
without a read or write to the translated device. Even a cached decode
ends the current execution window here. CLFLUSHOPT, CLWB and a LOCK
prefix on CLFLUSH raise #UD.

## Miscellaneous processor controls

Reset code and long-mode guests can read and write
[IA32_MISC_ENABLE](https://cdrdv2-public.intel.com/868150/335592-089-sdm-vol-4.pdf#page=33)
at MSR 0x1A0. It defaults to 0x1801. Clearing bit 0 routes MOVS and
STOS through the ordinary bus, preserving the per-element clock and
interrupt boundary. Bits 11 and 12 always report branch trace storage
and event-based sampling unavailable. On the two-core profile, bit 22
limits CPUID leaf 0's reported maximum basic leaf to 2.

Unsupported control bits cause #GP on write. This includes the older,
model-specific XD disable bit. NX remains available to the guest
through EFER.NXE. MONITOR and MWAIT raise #UD, consistent with the
clear MONITOR feature flag.

CPUID leaf 0Ah reports zero performance counters. Every
[RDPMC](https://cdrdv2-public.intel.com/782151/253667-sdm-vol-2b.pdf#page=545)
index consequently raises #GP(0), including at CPL0 or with CR4.PCE
set. A LOCK prefix raises #UD instead. The processor does not substitute
host counters or elapsed guest time.

Probes for XGETBV, XSETBV, the
[XSAVE and XRSTOR families](https://cdrdv2-public.intel.com/929356/334569-093-sdm-vol-2d.pdf#page=56),
FSGSBASE, RDPKRU, WRPKRU, RDRAND and RDSEED raise #UD. The long-mode
decoder still fetches the entire instruction but skips all data accesses.
Unknown opcodes remain inspectable emulator exits.

Each core has independent controls. INIT preserves them. CPU checkpoint
word 123 stores the disabled fast-string setting in bit 0 and the CPUID
limit in bit 1. The zero value in older images restores the defaults.

## Breakpoints and single stepping

The long-mode core checks each enabled
[execution breakpoint](https://cdrdv2-public.intel.com/874250/253669-090-sdm-vol-3b.pdf#page=155)
in DR0 through DR3 before fetching the target instruction. Local and
global enables act per CPU. All matching enabled slots set the low
four bits of DR6 and deliver vector 1 with the original RIP. The
instruction does not retire. A handler can set RF in the saved flags
before IRETQ to resume past that breakpoint. MOV SS suppresses an
execution breakpoint on the next instruction, while STI allows it.
A REP continuation does not recheck the breakpoint between iterations.
The CPU uses single attempts while any slot is enabled.

Version 1 checkpoint word 31 bit 10 distinguishes the MOV SS shadow
from an STI shadow. Older images restore that bit clear.
[MOV DR](https://cdrdv2-public.intel.com/782151/253667-sdm-vol-2b.pdf#page=45)
raises #UD on REX.R or an access to DR4 or DR5 with CR4.DE set.
MOV DR and MOV CR ignore the Mod field in ModR/M and use a register
operand. A LOCK prefix or invalid control register generates #UD.

Setting [DR7.GD](https://cdrdv2-public.intel.com/874250/253669-090-sdm-vol-3b.pdf#page=151)
arms a fault before the next debug-register access. The fault sets
DR6.BD, leaves the instruction unretired and saves RF set. Entering
the debug handler clears GD so the handler can read the debug registers.

[Data and I/O breakpoints](https://cdrdv2-public.intel.com/874250/253669-090-sdm-vol-3b.pdf#page=156)
trap after the matching instruction or REP element completes. The CPU
compares linear byte ranges of length 1, 2, 4 or 8, aligned down to
their length. It accumulates every matching enabled slot in DR6. A
faulting instruction discards those hits. A watched MOV SS read delays
delivery until the following instruction completes. Page-table walks
and internal descriptor accesses do not count as data operands.

CPUID leaf 1 advertises debug extensions in EDX bit 2. Port watchpoints
require CR4.DE. The board receives the I/O exit first.
The debug trap becomes pending after the port handoff, or after the
latched INS data reaches memory. Word 125 of a version 1 checkpoint
keeps the low four deferred hit bits. Restore rejects hits that do not
match enabled slot types or lack a pending I/O or MOV SS boundary.

Long-mode guests can set IA32_DEBUGCTL bit 1 at MSR 0x1D9 to
[single-step taken branches](https://cdrdv2-public.intel.com/874250/253669-090-sdm-vol-3b.pdf#page=160).
With TF and BTF set, a successful taken branch triggers a trap even
when the target equals the fall-through address. Untaken branches,
ordinary instructions, port I/O and REP iterations do not step.
Generating #DB clears BTF, including for INT1 and execution breakpoints.
Version 1 CPU checkpoint word 124 preserves the control. Other bits,
including last-branch recording, are unsupported and fault on write.

With [TF](https://cdrdv2-public.intel.com/874250/253669-090-sdm-vol-3b.pdf#page=157)
set on instruction entry, successful execution sets DR6.BS and delivers
vector 1 at the new RIP. POPF and IRETQ can arm the following instruction.
MOV SS suppresses the trap until after the following instruction.
STI blocks external interrupts for one instruction when it sets IF, but
still allows the debug trap. INT and INT3 enter their own handlers.
[INT1](https://cdrdv2-public.intel.com/868140/253666-089-sdm-vol-2a.pdf#page=578)
enters vector 1 without setting DR6.BS or checking the gate DPL.
With gate delivery disabled, the core returns `GateFault` for vector 1
at the same post-execution boundary.

The board services port I/O before the core delivers its trap. While
that trap is pending, `interrupt_ready` stays false and the next step
delivers the trap without fetching another instruction. A trap or IRQ
between REP iterations saves the string instruction's RIP and sets
[RF](https://cdrdv2-public.intel.com/843857/253669-sdm-vol-3b-dec-24.pdf#page=153)
in the saved flags. Version 1 checkpoint word 31 uses bit 7 for the
pending I/O trap and bit 8 for a partially completed REP instruction.

## Status and descriptor queries

[SMSW](https://cdrdv2-public.intel.com/789581/325383-sdm-vol-2abcd.pdf#page=1381)
exposes CR0 at the chosen register width or stores its low 16 bits in
memory. The long-mode core keeps PE set across privileged
[LMSW](https://cdrdv2-public.intel.com/782156/325383-sdm-vol-2abcd.pdf#page=714)
updates. [CLTS](https://cdrdv2-public.intel.com/874240/325462-090-sdm-vol-1-2abcd-3abcd-4.pdf#page=852)
clears TS at CPL 0.

[LAR](https://cdrdv2-public.intel.com/671110/325383-sdm-vol-2abcd.pdf#page=691)
and [LSL](https://cdrdv2-public.intel.com/782156/325383-sdm-vol-2abcd.pdf#page=728)
use the GDT or the cached LDT. The selector operand uses the caller's privilege,
while implicit descriptor reads use supervisor privilege. An inaccessible
selector clears ZF and leaves the destination intact. A page fault preserves
both. LAR returns zero for undefined bits 19 through 16.

## Local descriptors

At CPL 0, [LLDT](https://cdrdv2-public.intel.com/671110/325383-sdm-vol-2abcd.pdf#page=712)
loads a 16-byte system descriptor from the GDT or disables the LDT on a
null selector. A loaded base and effective limit persist across GDT edits
until the next successful LLDT. Version 1 checkpoints preserve this cache
in words 116 and 117. Both words are zero when the LDT is disabled.

Local selectors can address entry zero. They work with MOV to segment
registers, LFS, LGS, LSS, POP FS/GS, VERR, VERW, LAR, LSL and long-mode
gate entry and return. A fault during a selector lookup or accessed-bit
update leaves the destination and stack pointer intact.

## Optional two-core package

The default profile has one logical processor. For a second core,
call `cpu::set_dual` with ID 0 on the bootstrap processor (BSP) and
`reset::prepare_ap` on separate reset storage with the configured BSP
as its second argument. The latter creates application processor (AP)
1 in place. It takes the bus width, ISA profile and cache configuration
from the BSP. `reset::application()` also creates AP 1 with default
settings. Each core needs a separate xAPIC and its own register state.

The two-core profile advertises one socket with two physical cores and
one thread per core. [CPUID](https://cdrdv2-public.intel.com/671110/325383-sdm-vol-2abcd.pdf)
leaf 1 reports the initial APIC ID, two logical processors and HTT.
Leaf 0Bh returns shifts 0 and 1 for thread and core. The ID in this
leaf does not imply x2APIC support. IA32_APIC_BASE reports the BSP
bit only for processor 0.

Power-on and `reset::init_ap` put the AP into
[wait-for-SIPI](https://cdrdv2-public.intel.com/835754/253668-sdm-vol-3a.pdf#page=307).
The board should leave the AP unscheduled while `wait_for_sipi` is
set. The first accepted `reset::sipi` starts real-mode execution at
the vector times 4096. Later SIPIs are ignored, even at HLT, until
another INIT. Run the reset core until `long_mode` becomes true and
then continue with the same CPU in the long-mode interpreter.

The board owns INIT and SIPI delivery, local interrupt controllers,
clock synchronization and scheduling. It must serialize operations
on shared guest memory at instruction boundaries. CPU checkpoint
profile bits 6 and 7 identify the package configuration and APIC ID,
so restoring a core into its sibling fails. Saving a complete machine
also requires both cores, reset state where applicable, device state
and the scheduler position.

A version 2 reset record stores `Bootstrap.wait_for_sipi` in bit 2 of
word 134. Only AP 1 at the INIT reset vector can wait. A halted AP
that has accepted a SIPI must keep this bit clear. Configure each reset
CPU using its own summary flags for TLB and code cache enablement.
An AP returning from long mode through INIT can retain both settings.
The long-mode record and preexisting single-core images are unchanged.

## Timestamp and processor signature

Call `|cpu|::set_rdtscp(@mutable processor, true)` before starting a new
guest to expose [RDTSCP](https://cdrdv2-public.intel.com/874240/325462-090-sdm-vol-1-2abcd-3abcd-4.pdf#page=1844)
in CPUID leaf 80000001h EDX bit 27. This setting is independent of the
x86-64-v2 profile. RDTSCP returns the same virtual counter as RDTSC
in EDX and EAX, plus the guest's 32-bit
[IA32_TSC_AUX](https://cdrdv2-public.intel.com/874240/325462-090-sdm-vol-1-2abcd-3abcd-4.pdf#page=3844)
value in ECX. Each processor has a separate signature, initially zero.
CR4.TSD restricts both instructions to ring 0 when set.

Version 1 checkpoints store the capability in profile bit 8 and the
signature in word 122. Configure the destination from `summary().rdtscp`
before restoring. Older images have both fields clear. With RDTSCP
disabled, the instruction raises #UD and accesses to MSR C0000103h
raise #GP.

## Flat 32-bit user code

A return to a flat DPL 3 code segment with L clear and D set selects
32-bit compatibility mode. A 64-bit interrupt gate switches back to
long-mode instructions. IRETQ uses the saved code selector to return
to the right decoder. Version 1 checkpoints preserve the current mode
in bit 8 of word 118.

The compatibility decoder uses the regular paging, exception and
instruction paths. It bypasses the 64-bit decode caches because the
same bytes can mean different instructions. For example, 48h is DEC EAX
in a 32-bit program and a REX prefix in 64-bit code. Stack operations
default to four-byte slots and a ModRM displacement without a base
uses a 32-bit absolute address.

The guest kernel can serve INT 80h and the Intel
[SYSENTER and SYSEXIT instructions](https://cdrdv2-public.intel.com/671110/325383-sdm-vol-2abcd.pdf#page=691).
CPUID leaf 1 advertises SEP. In IA-32e mode SYSENTER loads a 64-bit code and stack
pair, sets RIP and RSP from the corresponding MSRs and clears IF.
SYSEXIT and SYSRET return to 32-bit code by default, or 64-bit code
with REX.W. Version 1 checkpoint words 119 through 121 store the
SYSENTER CS, ESP and EIP registers. Older images restore these as zero.
Boot the guest again before using its SYSENTER path with an older image.

For [legacy protected mode](https://cdrdv2-public.intel.com/782151/253667-sdm-vol-2b.pdf#page=693),
`legacy_fast_entry` uses the low 32 bits of the targets. Both SYSENTER
and SYSEXIT install 32-bit code and stack segments. After a successful
call, the reset core must set both cached bases to zero, set the code
limit to 0xffffffff and enable 32-bit operand and stack defaults.

Compatibility-mode FS and GS addresses wrap at 32 bits after adding
the segment base. This lets i386 programs use negative TLS offsets.
A 67h override in 64-bit code wraps only the offset before the addition.
In compatibility mode 67h selects the same 16-bit ModR/M table used
by the reset core. String operations use SI, DI and CX while preserving
the rest of each register, including across pending INS checkpoints.
The subset assumes flat data segments. It omits general legacy
segmentation, 32-bit kernel execution and AMD's compatibility SYSCALL
path.

## Privilege transitions

An indirect far CALL or JMP accepts a memory pointer with a 16-bit
selector and a 16-, 32- or 64-bit offset. A direct code descriptor
keeps CPL unchanged. A 64-bit call gate instead supplies the target
address and uses 64-bit stack slots. CALL can switch to a more privileged
stack from the TSS. JMP through a gate must stay at the current privilege.
The interpreter checks both pages of a split call frame before writing
either. A physical bus failure can still stop a sequence of stores.

An interrupt into a conforming code segment retains the caller's CPL.
IRETQ and RETF can return to conforming or ordinary long-mode code.
An outer RETF validates CS before fetching the outer stack pair. Its
immediate byte count applies to both stacks.

On an outer return, the CPU uses the cached access levels of ES, DS, FS
and GS to invalidate inaccessible selectors as specified for RET and IRET
in the [Intel instruction reference](https://cdrdv2-public.intel.com/671110/325383-sdm-vol-2abcd.pdf).
It retains the FS and GS MSR bases, following
[QEMU's segment handling](https://github.com/qemu/qemu/blob/master/target/i386/tcg/seg_helper.c).
Checkpoint word 118 stores two bits per selector in the order above.
Older version 1 images have zero here, so their data selectors default
to kernel-only access until reloaded.

## Port I/O permissions

When CPL exceeds IOPL, IN, OUT, INS and OUTS consult the current
[64-bit TSS](https://cdrdv2-public.intel.com/835781/325462-sdm-vol-1-2abcd-3abcd-4.pdf#page=3365).
The processor reads the map offset at byte 102, then checks the
[permission bits](https://www.intel.com/content/dam/support/us/en/documents/processors/pentium4/sb/25366521.pdf#page=358)
for all bytes of the port operand. Both bytes of the permission word
must fit within the TSS limit. Missing permissions raise #GP before a
port exit. Page faults during the lookup are supervisor reads.

String I/O checks permissions before REP dispatch, following the
[QEMU x86 instruction order](https://github.com/qemu/qemu/blob/master/target/i386/tcg/emit.c.inc).
A restarted iteration rechecks the bitmap. An input already handed
to the board completes its pending store without a second port read.

Run `omega build --compare-tests processors/x86/build.omg` from the Silicon
root to compare instruction, feature and checkpoint tests on Psi and the
native backend.

## Profiled straight-line execution

The default `span_profile.omg` returns false from `enabled()` so
the dispatcher can skip reading the per-instruction hint. See the
[generator](../x86-translate/README.md#compiling-straight-line-spans)
for private builds. Regenerate older span modules to include
`enabled()`, `RESERVED` and `nominate()`. When publishing a secondary
decode, generated profiles check the whole row. Linked profiles
also require a matching PC and CR3. This bit is a hint. Both the clocked unified
path and reserved RAM intervals recheck the live key, the entire instruction sequence
on the current executable page and each required RAM translation.
A board can provide a complete code view or pure word peeks.

A span produces only local values until its guards succeed. In a clocked
window the caller already charged the first step and the clock must
grant the rest together. In a quiet window the board already owns the
interval. Each span, including a linked successor, checks the remaining
budget and skips the clock callback. The board settles the returned
prefix once, including any ordinary cached steps before or after it.
Insufficient budget, a deadline, changed code or an unavailable read
leaves normal single-instruction execution responsible for progress
and faults. Neither the hint nor the successful call and step counters
are architectural state. Checkpoints can move between builds.
