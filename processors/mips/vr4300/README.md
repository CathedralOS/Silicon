# VR4300 execution

Begin with `step_vr4300` in [the interpreter](../vr4300.omg). Use the
same guest PC, instruction bytes and cycle budget to compare a lifted run.

| Symptom | Follow |
| --- | --- |
| Wrong address or exception | [Access](access.omg), [MMU](vr4300_mmu.omg), then [fault entry](exceptions.omg) |
| Wrong next PC or register state | [Branches](branches.omg), [coprocessors](coprocessors.omg) and [floating point](vr4300_fpu.omg) |
| Difference confined to a cached block | [Lifter](../vr4300_lifter.omg), [lowering](lowering.omg), [fast memory](fast_memory.omg) and [cold operations](cold.omg) |
| Difference after installing a compiled region | [Promotion](promotion.omg) and [dispatch](dispatch.omg). Compare the selected window with the [cache state](../vr4300_cache.omg). |
| A Chi entry inside a lifted block refuses to run | Check the [frame adapter](chi_frame.omg), the current operation index and the remaining grant. |

Return to the [MIPS guide](../README.md) for the other execution tiers and verification plans.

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
2. Call `stage` only inside an active Tier 1 grant, after its normal
   fetch, cache and interrupt checks. Supply the live block, index and
   remaining steps. A refusal continues at that same operation.
   Comparing packed operations checks the translation against the
   active block. It cannot establish that an arbitrary cached block
   still describes guest memory.
3. Keep the grant, block, image, plan and registers exclusive through
   the synchronous call. Give the trusted provider only the 67-word
   buffer. Call `commit` with the same image ID. An invalid successor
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
