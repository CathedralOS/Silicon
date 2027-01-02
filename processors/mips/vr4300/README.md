# VR4300 execution

Begin with `step_vr4300` in [the interpreter](../vr4300.omg). Use the
same guest PC, instruction bytes and cycle budget to compare a lifted run.

## Interpreter

The [driver](../vr4300.omg) checks interrupts, fetches the word and charges
pipeline interlocks and bus waits. For a decoded word, [dispatch](interpreter/dispatch.omg)
checks the execution mode before routing to the ALU, branches, coprocessors
or [virtual memory](access.omg).

The KSEG0 burst and single-step paths share [direct dispatch](interpreter/direct.omg).
For an unhandled access, check the [RDRAM handlers](interpreter/memory.omg)
before following fallback to the bus. Both dispatchers use the same
[integer operations](interpreter/integer.omg) for division and shifts.

| Symptom | Follow |
| --- | --- |
| Wrong address or exception | [Access](access.omg), [MMU](vr4300_mmu.omg), then [fault entry](exceptions.omg) |
| Wrong next PC or register state | [Branches](branches.omg), [coprocessors](coprocessors.omg) and [floating point](vr4300_fpu.omg) |
| Difference confined to a cached block | Follow [Tier 1](#tier-1-blocks) from slot lookup through retirement. |
| Difference after installing a compiled region | [Promotion](promotion.omg) and [dispatch](dispatch.omg). Compare the selected window with the [cache state](../vr4300_cache.omg). |
| A Chi entry inside a lifted block refuses to run | Check the [frame adapter](chi_frame.omg), the current operation index and the remaining grant. |

Return to the [MIPS guide](../README.md) for the other execution tiers and verification plans.

## Count and Compare

Use [ticks_until_compare](exceptions.omg) to measure the next timer
edge in Count ticks. Count advances every two CPU cycles. Equal values
mean 2³² more ticks until the next match. Check any pending interrupt
separately before dispatch.

For a fixed number of cycles per instruction, pass the requested steps
and a positive reserve in Count ticks to `fixed_compare_grant`. The
result accounts for an existing half tick. It may be zero. Bound all
continuations by that one grant. Keep the board's earlier event deadline
and handle variable wait cycles separately. The ordinary KSEG0 burst
takes a single step if it cannot run its full request safely.

## Tier 1 blocks

1. The [window](window.omg) calls the [lifter](../vr4300_lifter.omg).
   Start at `run_vr4300_tier1_until` for interrupt and timer limits.
   The driver looks up the PC, counts hits and successful lifts, chains
   blocks and commits the elapsed cycles.
2. On a miss, [lift](tier1/lift.omg) checks instruction cache residency
   and passes each word to [lowering](lowering.omg). Only a nonempty
   translation publishes a [block](tier1/block.omg) with generation guards.
3. [Execute](tier1/execute.omg) owns the remaining budget and the branch
   delay slot. For one packed instruction follow [operations](tier1/operations.omg),
   [fast memory](fast_memory.omg) or [cold operations](cold.omg).

A burst can stop immediately after a branch. At the next grant,
`resume_delay` can retire a pending NOP directly from a resident
KSEG0 I-cache line. It charges one instruction, restores the saved
target and leaves block counters unchanged. A line miss, an active
read watch or a nonzero instruction leaves the entire slot for the
normal step. Interrupt, interlock and Count checks precede the probe.

For a warm J or BEQ zero,zero back to itself, Tier 1 can also
finish an unclipped grant of at most 256 instructions. It checks
both resident words on the same page and the block generation,
then counts one block hit. Each NOP and branch pair leaves the
delay slot pending. An odd final NOP returns to the branch. A
profile entry or active Chi yield stops execution at the target.

In the block loop, `run_straight_in_block` handles
XOR, SLTU, SUBU, SLLV and SRLV before the general operation groups.
`run_delay_slot` handles ADDU, ADDIU and OR after the branch has selected
its target and checked the budget. Both paths use the packed selectors
from [lowering](lowering.omg), restore GPR 0 and rejoin normal retirement.
For a delay-slot discrepancy check the remaining budget and the saved
branch target before comparing the source and destination registers.

After ANDI, SUBU, SRLV and SLLV, `run_mask` checks for OR, SLTU,
OR and XOR in the same block. The second group needs four more
budgeted instructions. Each reads its inputs after the previous
write, including writes to register zero. If a check fails, dispatch
continues at the first unexecuted operation. A mask in a delay slot
always executes alone.

Straight COP1 arithmetic can continue in the current block. Each
instruction still rounds separately and updates FCR31 before the
next one. The [FPU](vr4300_fpu.omg) shares the normal and zero
checks for single-precision addition, subtraction and multiplication.
A large exponent gap can lose a nonzero addend even in binary64.
Keep that case in the Inexact calculation.

On a trap the lifter restores only the faulting instruction's
incoming FCR31 and retries at that PC. The previous operations stay
retired. A delay slot always takes the single-instruction path.
See the [replay comparison](../../../execution/ranking.md#consecutive-vr4300-floating-point-instructions).

## Following a COP1 result

Start at [the FPU](vr4300_fpu.omg). Raw instructions try guarded shortcuts.
Decoded instructions and misses use [format dispatch](fpu/dispatch.omg),
which commits the FCR31 cause before writing a register or condition bit.

- Check [bit classification and result types](fpu/formats.omg) for NaNs,
  subnormal inputs and pending causes.
- Follow [arithmetic](fpu/arithmetic.omg) into [rounding](fpu/rounding.omg)
  for a one-bit difference, overflow or a flushed result.
- Follow [integer conversions](fpu/conversion.omg) for rounding to a word
  or long and for the reverse conversion.

## Calling a register-only Chi entry

A branch can lead to the middle of an active Tier 1 block. A translated
sequence there can be shorter than the remainder of the block. The
[frame adapter](chi_frame.omg) matches the sequence at the current
operation index. The default CPU has no provider probe.

1. Keep the image and its authority in the host. Supply `prepare` with
   the same starting PC, guest words and [layout](../../../execution/chi_frame.omg)
   as the trusted [Chi export](../../../tools/chi-translate/README.md).
   Assign each installation a fresh nonzero image ID. Discard plans
   with their images. A failed preparation invalidates the old plan.
   The adapter accepts a register sequence ending in BEQ, BNE, J or
   JAL and a register delay slot. The entire sequence must fit one page.
   ADD, ADDI and SUB require the [overflow guard](../../../tools/chi-translate/README.md#checked-vr4300-arithmetic).
   Checked doubleword arithmetic still needs ordinary execution here
   because Tier 1 does not lift those instructions.
2. Call `stage` only inside an active Tier 1 grant, after its normal
   fetch, cache and interrupt checks. Supply the live block, index and
   remaining steps. A refusal continues at that same operation.
   Comparing packed operations checks the translation against the
   active block. It cannot establish that an arbitrary cached block
   still describes guest memory.
3. Keep the grant, block, image, plan and registers exclusive through
   the synchronous call. Give the trusted provider only the 67-word
   buffer. Call `commit` with the same image ID. An overflow or invalid successor
   leaves the registers alone and returns zero steps. Fall back at
   the original index without charging the guest.
4. On success, `next` includes the branch decision and `steps` includes
   both the branch and its delay slot. Resume as for a completed
   delay slot. Advance the index and remaining grant by the prefix
   length before calling the existing branch completion logic, which
   accounts for the final two instructions. The enclosing burst owns
   retirement and Count/Compare accounting. Do not execute the slot
   again. A zero successor PC is a valid address, so check `steps`.

See [the adapter tests](../tests/vr4300_tier2_tests.omg) for a block
with an earlier entry, a changed delay slot, a short budget and a
rejected target.

## Sampling a cached load

Use `prepare_load` for one LB, LBU, LH, LHU, LW, LWU or LD before
the branch. Earlier register operations must preserve the incoming
base. The adapter checks the encoded base, displacement and width
against the trusted layout. It rejects further memory operations,
including a load in the delay slot.

Call `stage_load` under the same grant and code validation as `stage`.
The caller must establish kernel access to cached KSEG0, big-endian
data, ordinary RAM, and no pending watchpoint, reservation or other
observer requiring normal execution. Keep the cache and mapping
exclusive through `commit`. Pass the actual RAM extent. The adapter
refuses an active read watch, an unaligned or uncached address, an
incomplete line or a tag miss. It never fills or evicts a line.
A hit supplies the raw big-endian bits, including dirty bytes, in
word 32. The provider applies the load's sign or zero extension.
Use the same branch retirement and fallback rules as above.

In samples of 4,096 lifted dispatches per workload after boot,
preparation accepted 156 additional LZ77 slices and 59 additional
N64NICCC slices. Cube had no additional matches. These counts measure
slice eligibility before checking cache residency or the live grant.

## Committing a cached store or copy

Use `prepare_store` with a trusted export containing one SB, SH, SW
or SD before the branch. For a computed value, use `stage`. For
a load followed by a matching store, use `stage_load` and observe
the same load rules as above. The Chi translator proves that the
stored expression in a copy still refers to the sample. The plan
checks store width, order and the absence of a second store.
Both forms forbid memory in the delay slot.

After the synchronous call, use `commit_store` with the live L1 and
the same KSEG0 and RAM authority. Plain `commit` refuses both forms.
The host must exclude store observers, active reservations and
operations requiring a board callback. Word 33 holds the effective
destination at the point of the store. Word 32 holds the computed
value or the original sample. A later register change cannot change
either. The adapter checks the result and destination before changing
any state. On a resident hit it writes the low bytes in big-endian
order, marks the line dirty and publishes the registers. A refusal
leaves the cache and registers intact for normal execution.

The same post-boot sample added 770 LZ77 byte stores, 375 LZ77
byte copies and 13 Cube word stores. N64NICCC added none.

## Resuming after a straight-line prefix

For a scalar entry, [linear.omg](../../../tools/chi-provider/README.md#retiring-a-straight-prefix-on-vr4300)
uses the active block directly. It shares `matches` and `sample` with
the frame path below and returns the same step count and successor.

A trusted image without a branch uses `prepare_linear`. Pass one or
more ordinary instructions, with the same restrictions on register
work, arithmetic overflow, loads and stores as above. A prefix can
end just before a branch or at the last word on a page. It cannot
contain a branch. The host must enter at an ordinary operation,
outside a pending delay slot. Staging also rejects a preceding
branch within the same block.

Use `stage_load` for a sample or copy, otherwise `stage`. Use
`commit_store` for a store or copy, otherwise `commit`. On success
`next` is the starting PC plus four times `steps`. Word 66 is unused.
Advance the operation index and debit the entire prefix once.
Resume ordinary dispatch without completing a branch or executing
a delay slot. At block end use the normal boundary check.

The following scan considers up to eight words at each of 4,096
post-boot dispatches per replay. It tries successively shorter prefixes
until both export and preparation succeed. The first two columns
count accepted starting points. The final column sums the accepted
lengths and compares them with all words offered. Overlapping samples
can include the same instruction many times.

| Replay | Branch | Straight | Prefix words / offered |
| --- | ---: | ---: | ---: |
| LZ77 | 2,787 | 1,309 | 13,918 / 21,752 |
| N64NICCC | 1,077 | 2,537 | 11,249 / 23,788 |
| Cube | 197 | 658 | 1,478 / 26,152 |

These are preparation counts. They exclude the live grant, cache
and block checks. Single-operation prefixes account for 196, 862
and 432 matches respectively.

## Two-branch taken paths

For a [taken Chi path](../../../tools/chi-translate/README.md#vr4300-taken-paths),
call `prepare_taken` with the full capture and the emitted frame layout.
It builds a `TakenPlan` with two register-only slices. The first ends in
the conditional branch and its slot. The second begins at its target
and ends in the final branch and slot. The first predicate uses register
values from before its delay slot.

Use the same exclusive Tier 1 grant as above. Call `stage_taken` at the
first operation. It checks both slices in the same active block and
requires room for the executed words only. Keep the register writes in
the frame until `commit_taken` accepts the final successor. On zero steps
the entire path declined, so retry the first instruction unchanged.

On success distinguish **index** from **time**. The final branch sits at
`index + plan.join + plan.tail.count - 2`. Advance the elapsed count by
`exit.steps - 2` before the normal two-step branch completion. This
includes the first branch and its slot but excludes every skipped word.
Keep the usual entry, interrupt and instruction-cache checks. A host
that must stop at an interior PC should decline the path.
