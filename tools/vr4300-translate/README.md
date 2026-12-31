# VR4300 generated pack verification

Build the sampled guest loop into a native Tier 2 provider and run it
through [guarded dispatch](../../processors/mips/vr4300/dispatch.omg).
The verifier uses the same instruction bytes for the Tier 1 reference,
the pack emitter and the installed block descriptor. The build selects
the generated provider with `Build::select_provider`.

From the Silicon root with Omega on Linux x86-64, run

```sh
set -e
omega build --offline --build-dir build/vr-emit tools/vr4300-translate/build.omg
mkdir -p build/vr-native
cp tools/vr4300-translate/verify/*.omg tools/vr4300-translate/sample.omg build/vr-native/
build/vr-emit/vr_emit >build/vr-native/runtime.omg
build/vr-emit/vr_emit --pack >build/vr-native/pack.omg
omega build --offline --build-dir build/vr-verify build/vr-native/build.omg
build/vr-verify/vr_verify
```

Two blocks each increment t0, branch to the other block and execute a
NOP in the delay slot. Both tools train on Tier 1 and use its ranked
PCs to choose the cluster. The event limit cuts the grant at 600,000
instructions after 200,000 block entries. The verifier changes each
delay instruction in turn without notifying the page tracker.
Changing the entry block must prevent all progress. Changing only its
successor must preserve exactly one complete trip through the first
block. Finally Tier 1 must yield on returning to the promoted entry.

| Exit | Meaning |
| --- | --- |
| 0 | All checks passed |
| 1 | Tier 1 disagreed with the expected loop count or PC |
| 2 | Selection or installation failed |
| 3 | Pack missed the deadline or retired the wrong count |
| 4 | Changed delay instruction failed to force fallback |
| 5 | Register, PC, pending branch or retirement mismatch |
| 6 | Cycle or COP0 Count mismatch |
| 7 | Stale successor executed or the valid prefix was lost |
| 8 | Tier 1 missed the handoff or made the wrong amount of progress |
