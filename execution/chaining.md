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
