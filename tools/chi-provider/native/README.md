# Native Chi calls on Linux x86-64

Start with the [VR4300 cluster example](../../chi-translate/cluster/main.omg)
to follow a call from compilation through retirement. The
[cluster compiler](../../../processors/mips/tiers/README.md#chi-binary)
determines the entry signature. Its [example build plan](../../chi-translate/cluster/build.omg)
binds the installed entry to the matching adapter.

## Follow a cluster call

1. Keep the placement from [installation](installation.omg) live through
   every call. The [calling policy](calling_policy.omg) uses the final
   parameter to select the callee.
2. In [cluster::invoke](cluster.omg), check the state length in words and
   the RDRAM length in bytes. The low 16 bits of the argument select the
   block. The next 32 bits carry a nonzero instruction budget. Leave the
   top 16 bits clear or the adapter rejects the call.
3. Inspect the exit flags even when zero instructions retired. After a
   memory block, the board checks for invalidated code before re-entry.
   Close the placement only after all callers have returned.

## Match the export to its adapter

| Export | Adapter |
| --- | --- |
| One register or a packed pair of words | [single](single.omg) or [packed](packed.omg) |
| Standalone branch or a branch with a word result | [branch](branch.omg) or [delay](delay.omg) |
| Scratch bytes or a fixed word array | [frames](frames.omg) or [word_frame](word_frame.omg) |

See the [provider contracts](../README.md) and the
[cluster installation checks](../../chi-translate/README.md#installing-a-vr4300-cluster).
