# Profile-guided chaining on Linux x86-64

The default builds do not install a profile. These measurements used
Omega `67a11e155d7`, Silicon baseline `1184f55`, and one pinned host CPU.
Compilation and training are offline. Times include process startup.
For each row the order was baseline, second build, third build, then
the reverse. Reported times are medians. Short runs on a shared host
can vary by several percent.

## OsEmu

Use OsEmu `1b7e291` with the updated read-profile tool. Follow the
[Alpine live ISO decompression replay](https://github.com/CathedralOS/OsEmu/blob/1b7e291/docs/seabios.md#replay-kernel-decompression-from-the-live-iso).
Train on the first 50,000,007 steps after the 120,000,000-step checkpoint.
Supply the same 144 records to both modes in separate private checkouts.
Replace only `processors/x86/span_profile.omg` in each specialized build.
See [the emitter](../processors/x86-translate/README.md#linking-sampled-spans).

```sh
sed -n 's/^train //p' "$LOG" | read_profile --train >single.omg
sed -n 's/^train //p' "$LOG" | read_profile --train-chain >linked.omg
```

The chained build selected eight spans and linked two edges. An entry
counts a return from the generated dispatcher, which may execute several
blocks. Reduced entry counts do not establish a throughput improvement.

| Start step | Single entries | Linked entries | Single steps | Linked steps |
| ---: | ---: | ---: | ---: | ---: |
| 120,000,000 | 3,603,866 | 2,805,149 | 21,910,376 | 21,910,381 |
| 171,000,010 | 3,620,288 | 2,834,009 | 21,795,851 | 21,795,856 |

The end checkpoint and its 1,000,003-step restart matched the published
hashes. Another 50,000,007 steps from the restart produced byte-identical
machine snapshots across the three builds. The SHA-256 was
`223e833e85dea45e5a3c28661532591cc6a11bc44149c01603357f833a9dffc0`.
Time the same intervals without profiling or checkpoint output, eight
runs per build. Each should exhaust the same step budget.

| Start step | Default | Single spans | Chained spans |
| ---: | ---: | ---: | ---: |
| 120,000,000 | 1,034 ms | 948 ms | 968 ms |
| 171,000,010 | 1,017 ms | 948 ms | 968.5 ms |

Keep single spans as the first choice on this profile. Chaining saved
about 22% of driver entries while still validating and reserving time
per block. The measured elapsed time was about 2% higher than single
spans in both intervals. Test longer connected paths before promoting
this mode to a default.

## Nostalgia

Use the N64 core at `25e83656` with the public-domain
[N64NICCC demo](https://github.com/PeterLemon/N64/tree/master/N64NICCC).
The big-endian ROM used here has SHA-256
`0f9be3f772137412806a79697946ec09f3b0ed61c9386165f6dbe19fa98b8cb3`.
The trial used a private board harness. No ROM or guest code is included.

* Boot with `boot_n64_from_rom` using 8 MiB RDRAM, 1 MiB hidden memory
  and 128 KiB SRAM. Call `run_n64_until_frame` 24 times with a cap of
  3,000,000 steps per call, starting at power-on. This covers boot and
  19 completed frames, 19,020,224 steps and 68,821,430 cycles.
* Take the hottest 32 Tier 1 PCs at the end of the reference run.
  [Promotion](../processors/mips/README.md#promoting-a-vr4300-cluster)
  selected eight connected blocks rooted at `0xffffffff80001e60`.
  Generate the runtime for page one and compile the pack from the frozen
  snapshot. Use the same ordered descriptors at installation.
* In a private copy of the console, try the pack before the regular
  burst at a member PC. Pass the remaining board budget to both grant
  fields. Use the returned steps once. On a miss keep Tier 1 and the
  full bus path. For early handoff, pass the root as the last constant
  argument to `run_vr4300_tier1_until`.
* Check each call's step count, PC, total cycles and completed frame
  count, then compare all final GPRs and the full RDRAM dump. All
  matched. This is a same-input replay and does not check every device
  latch, hidden memory or video output.

| N64 console build | Median of 12 launches |
| --- | ---: |
| Original Tier 1 | 453.5 ms |
| Updated default Tier 1 | 452.5 ms |
| Cluster with early handoff | 464.0 ms |

A preliminary trial at ordinary burst boundaries executed only 3,233
translated instructions. Early handoff raised that to 103,738 across
3,044 pack entries and 11,682 block dispatches. This still covers
only 0.55% of the run. The profiled harness also reads 8 KiB of frozen
training data and counts pack work. Keep the default scheduler. Before
trying a larger pack, measure time in guard checks and collect profiles
after boot to find more useful entry points.

## Region validation and post-boot memory profiles

This follow-up uses Silicon `111fced` as the prior chained build,
OsEmu `39c7f33`, and the toolchain and ROM above. All generated
specializations are private to these trials. Neither consumer installs
a profile in its default build.

### VR4300

Train once on the same 24 calls. Immediately after call six (the first
completed frame), call `begin_profile` on the live Tier 1 cache. Rank
the remaining 18 calls, keeping the top 32 PCs and final RDRAM image.
Run the resulting pack from power-on with the same handoff as above.
This reuses the training workload. It does not measure generalization
to another ROM or scene.

The first seed, `800010bc`, was a branch with a NOP delay slot in a
polling loop. Allowing a memory successor made it eligible. It needed
805,337 entries to translate 1,610,693 steps. In twelve alternating
launches it took 752.5 ms against 477 ms for Tier 1. Selection now
skips such roots and can still include them as successors. The ordinary
selector returns to the earlier `80001e60` arithmetic root.

`select_memory` on the ranked list picked `8000158c`. A second trial
took rank 25 (`800016e0`) as the seed for a denser group of byte loads.
Addresses here are sign-extended. In a separate diagnostic build of
the latter, counting calls to the generated load helpers and successful
returns gave 11,078 successes in 11,079 attempts. Block totals include
arithmetic, control flow and partially retired blocks. They are not a
count of memory accesses.

The post-boot interval accounts for 2,961,920 of the 19,020,224 steps.
Measured coverage below is for the full replay. The two timing passes
each used twelve launches per build in forward and reverse order. The
first pass included the poll trial. The second used the final selector,
moved COP1 classification to lift time and omitted the rejected poll.
The denser trial used the same binary in both passes.

| Build or seed | Translated steps | Entries | Blocks | First median | Second median |
| --- | ---: | ---: | ---: | ---: | ---: |
| Tier 1 | 0 | 0 | 0 | 477 ms | 482 ms |
| Previous arithmetic pack | 103,738 | 3,044 | 11,682 | 494.5 ms | 528.5 ms |
| Memory root `8000158c` | 28,945 | 2,683 | 7,896 | 495.5 ms | 504 ms |
| Memory root `800016e0` | 38,259 | 1,490 | 6,259 | 521 ms | 474.5 ms |

All three experimental roots, including the rejected poll, matched
the call checkpoints, GPRs and 8 MiB of RDRAM. The memory selector
covers 0.15% of the full run. The denser pack reaches 0.20% and its
timing changed direction across trials. Keep Tier 1 as the default.
The next useful profile would record successful memory operations,
guard exits and retired steps per entry over more completed frames.

### x86-64

Regenerate the same eight rows with `--train-chain`. The two selected
fallthroughs fit contiguous intervals of 33 and 31 bytes. The generated
six-instruction loop in the [fixture](../processors/x86-translate/README.md#linking-sampled-spans)
now reserves five clocks on initial entry and six on its next trip.
Short grants retry the original head. A taken head can retire directly
without probing the successor's data.

A diagnostic build counted successful fallthrough pairs before the
direct taken exit was added. Each such pair replaces two validations
and two accepted clock reservations with one of each. Counts exclude
failed attempts. The final code reproduced the chained dispatch and
step totals above and both full snapshots byte for byte.

| Start step | Successful pairs | Compiled dispatches | Compiled steps |
| ---: | ---: | ---: | ---: |
| 120,000,000 | 798,718 | 2,805,149 | 21,910,381 |
| 171,000,010 | 786,280 | 2,834,009 | 21,795,856 |

Use the same two starting checkpoints and step budgets as above, with
profiling off. Each timing pass used four rounds of the four variants
in table order and then in reverse, eight launches per variant.

| Start step | Default | Single spans | Prior chaining | Regions |
| ---: | ---: | ---: | ---: | ---: |
| 120,000,000 | 1,157 ms | 986.5 ms | 1,056 ms | 997.5 ms |
| 171,000,010 | 1,107 ms | 985.5 ms | 1,017.5 ms | 1,042.5 ms |

Against the prior chained build, elapsed time fell 5.5% on the training
window and rose 2.5% on the held-out one. For comparison, the first
prototype with a retry on every taken head took 1,003.5 and 981 ms
against 1,022 and 993 ms for chaining in a separate run. Timing noise
is large enough to affect the ordering.

For a separate head-to-head check, alternate the two windows over six
rounds. Run chaining, regions, regions, chaining in odd rounds and swap
the order in even rounds. All 48 runs matched the expected budget exit
for their starting checkpoint.

| Start step | Prior chaining, median of 12 | Regions, median of 12 | Elapsed reduction |
| ---: | ---: | ---: | ---: |
| 120,000,000 | 987 ms | 969.5 ms | 1.8% |
| 171,000,010 | 988 ms | 977.5 ms | 1.1% |

The two-block path reduces guard and grant counts. We saw no
consistent end-to-end win over single spans. Keep the mode opt-in and
measure the costs of taken exits and data probes before widening it.
