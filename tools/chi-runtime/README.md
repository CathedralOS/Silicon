# In-process Chi runtime

[The runtime](runtime.omg) owns a compiled x86-64 or VR4300 interval on
a Linux x86-64 host. It pairs [the JIT plan](../chi-translate/README.md#compiling-frames-at-runtime)
with the matching [native adapter](../chi-provider/README.md) and
executable placement. Only the two preparation paths can issue a
`Translation::Prepared` result.
The CPU packages have no dependency on the compiler or executable
memory services.

## Board integration

1. Open a compiler session for Linux x86-64 using a trusted matching
   Omega build. Keep one `Owner` per cache. Its serial starts at zero
   and must survive eviction and replacement while tickets can exist.
2. Call `prepare` with the complete instruction bytes and current
   dispatch key, including mapping and image identity. Supply
   `Prediction::None` unless a stack return has a guarded target.
   Use the ticket of a `Ready` result in this cache only. Keep the
   previous translation on rejection. Never turn a failed installation
   into a cache hit. A cleanup failure needs host error handling.
   For an already readable window, `prepare_prefix` takes a step budget
   and [selects an interval](../chi-translate/README.md#selecting-a-native-prefix).
   Save `length(@translation)` on success. Supply exactly that many
   current bytes to `request` and `run`. A rejected result has length zero.
3. Before entry, check executable mapping and permissions, interrupt
   state, debugger constraints and available clock budget. Convert
   event deadlines to instruction grants on the board. `request` checks
   the live key, PC, ticket, instruction bytes, register count and grant.
   It returns the step count, read width and address, and possible
   store width. A zero read width requires no sample.
4. For a read, check the live translation, access rights, alignment and
   RAM extent. Supply a fresh guest-order sample from side-effect-free
   memory. Decline MMIO and uncertain accesses. Keep the mapping, source
   bytes, grant and CPU state stable until the synchronous call returns.
   The destination callback must validate a write before committing it
   and leave memory unchanged on refusal.
5. Pass the current PC and flags in `Control` and exclusive scratch to
   `run`. A positive result commits that many guest steps and updates
   `Control.next`. Charge clocks and process events on the board. A zero
   result commits no instruction. Resume the existing execution tier
   at the same PC. The runtime never executes guest bytes directly.
6. Stop issuing calls and wait for all users to finish. Move each result
   into `retire` exactly once, including rejected attempts. Handle false
   as a cleanup failure. Remove cached references on invalidation and
   never retain entry addresses after retirement.

## Check the host

Follow the [Omega compiler setup](../chi-translate/README.md#standalone-native-branch-example)
with an optimized CLI and matching compiler library. From Silicon's root
run the following.

```sh
ulimit -s 131072
omega build --offline --build-dir build/chi-runtime tools/chi-runtime/example/build.omg
build/chi-runtime/runtime_example
```

[The example](example/main.omg) exits zero on success. Exit 1 covers
the compiler session and unpredicted return rejection. Exits 2–6 check
x86 subtraction and branch, comparison and branch, packed flags, a wide
frame and a predicted return. Exits 7–11 check VR4300 branch delay,
register, sampled load, packed pair and store. Exit 12 checks an x86
copy. Each installed example tests a short grant, a stale ticket and
changed code before a valid call. Reads also test a wrong address.

With Omega `b1ab54eb47a`, a separate smoke test installed and ran 124
intervals from Alpine boot and file captures, LZ77, N64NICCC and Cube.
It used the first four available cases of each compact kind per capture
and the eight frame samples from the planner comparison. It supplied
synthetic registers and RAM values and checked step counts and store
widths. This tests runtime coverage independently of board timing.
