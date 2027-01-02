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
   memory block that wrote RDRAM, the board checks for invalidated code
   before re-entry. A [cached loop](../../../processors/mips/tiers/README.md#repeating-a-cached-byte-loop)
   can repeat inside one call while RDRAM stays clean. A ranked counted
   copy also permits a writeback outside its own code page. The board
   must still drain all pending writes before dispatching other code.
   Close the placement only after all callers have returned.

## Match the export to its adapter

| Export | Adapter |
| --- | --- |
| One register or a packed pair of words | [single](single.omg) or [packed](packed.omg) |
| Standalone branch or a branch with a word result | [branch](branch.omg) or [delay](delay.omg) |
| Scratch bytes or a fixed word array | [frames](frames.omg) or [word_frame](word_frame.omg) |
| One VR4300 cluster or a pool of up to four | [cluster](cluster.omg) |
| Several VR4300 calls under an exclusive grant | [continuation](continuation.omg) |

See the [provider contracts](../README.md) and the
[cluster installation checks](../../chi-translate/README.md#installing-a-vr4300-cluster).

## Check compiler linkage separately from provider installation

On Linux x86-64 with Omega `b1ab54eb47a`, the host imports
`omega_compiler_open_session` and `omega_compiler_compile_chi_to_provider`
from `libomega_compiler.so`. The [compiler adapter](../compile.omg)
returns image bytes and a description. [Installation](installation.omg)
uses those bytes to create the placement. Repeated calls use its
resolved entry. An in-process compilation can still depend on the
dynamic loader and writable temporary storage.

Build the [cluster example](../../chi-translate/README.md#installing-a-vr4300-cluster)
with a trusted toolchain. From the repository root, with the matching
library on the loader path, inspect the host and trace one launch.

```bash
host=build/native-cluster/native_cluster
readelf -d "$host"
readelf --dyn-syms -W "$host"
strace -f -qq -e trace=%process,%file,mmap,mprotect,memfd_create \
  -o build/native-cluster/trace "$host"
```

In a successful run of the four compilations at Silicon `3a777fb`,
the loader opened the compiler library once. The process created
and unlinked four private `.omega-image-*.tmp` files. Each installation
made a mapping executable. No compiler subprocess or additional
provider library was loaded. Compiling one module alone also created
one temporary image. Keep traces separate from timing runs.

When testing a statically linked compiler, rebuild the host. Check
that the compiler imports and library dependency are gone. Run the
host without the compiler library available and check for exit zero
and no library open in the trace. Clearing `LD_LIBRARY_PATH` alone
cannot rule out a system installation. Separately, run
`TMPDIR=/dev/null "$host"` to exercise the staging dependency. With
the shared compiler available on this revision, that probe exits 2
during compilation. Fixing linkage alone need not remove staging.

## Install several word frames

For a trusted [group](../../chi-translate/README.md#compiling-several-word-frames-together),
pass the exact number of layouts as the length of the offsets slice to
[install_frames](installation.omg). It installs one image and resolves
the requested names. If a name is missing, it retires that placement
and leaves the entire slice unchanged. Use offsets only on `Ready`.
A digest cannot establish that the layouts or signatures match the
image. Keep the compiler output and its layouts together.

Resolve each required offset on the live placement. Pass the matching
layout, execution key and current guest bytes to the
[word adapter](word_frame.omg) through its own slot and ticket.
Discard every resolved entry before closing the placement once.
See [group_check](../../chi-translate/native/group_check.omg) for the
missing-export case and for both outcomes of the installed guards.

For a [series](../../chi-translate/README.md#installing-a-series-in-one-image),
install the two to eight offsets in the same order as
the plan. Keep the placement live for the entire call sequence.
Use [begin](../../../execution/chi_series.omg) once, then call
[invoke_part](word_frame.omg) with the full offsets slice and a
guarded sample from the current private registers. An unsuccessful
invocation invalidates the run. Pass each result to `accept` and
finish with `publish`. For a deferred write, pass the last result
directly to `publish_store` instead of accepting it. The board
charges only the returned step count. See the
[series example](../../chi-translate/native/series_check.omg).

## Verify the adapters

Use the [matching compiler and library](../../chi-translate/README.md#standalone-native-branch-example)
and run these comparisons from Silicon.

```bash
omega build --offline --compare-tests --build-dir build/provider-tests tools/chi-provider/build.omg
omega build --offline --compare-tests --build-dir build/translate-tests tools/chi-translate/build.omg
```

Then build and run the [native branches](../../chi-translate/README.md#standalone-native-branch-example)
and [VR4300 cluster](../../chi-translate/README.md#installing-a-vr4300-cluster)
applications. They bind the installed calls and check retirement.
The nested native package has no test group of its own. Omega
`b1ab54eb47a` reports overlapping source roots when that package is
the direct target of `--compare-tests`.
