# VR4300 execution

Begin with `step_vr4300` in [the interpreter](../vr4300.omg). Use the
same guest PC, instruction bytes and cycle budget to compare a lifted run.

| Symptom | Follow |
| --- | --- |
| Wrong address or exception | [Access](access.omg), [MMU](vr4300_mmu.omg), then [fault entry](exceptions.omg) |
| Wrong next PC or register state | [Branches](branches.omg), [coprocessors](coprocessors.omg) and [floating point](vr4300_fpu.omg) |
| Difference confined to a cached block | [Lifter](../vr4300_lifter.omg), [lowering](lowering.omg), [fast memory](fast_memory.omg) and [cold operations](cold.omg) |
| Difference after installing a compiled region | [Promotion](promotion.omg) and [dispatch](dispatch.omg). Compare the selected window with the [cache state](../vr4300_cache.omg). |

Return to the [MIPS guide](../README.md) for the other execution tiers and verification plans.
