# Measured region selection

Use hot PCs to discover candidates. Use a separate, matched replay to
decide which whole regions to compile. A region is a pair of adjacent
spans on x86-64 or an ordered cluster of up to eight blocks on VR4300.
Selection is offline. No host clock enters the simulated machines.

## Trial protocol

1. Freeze the input profile, mappings, guest bytes, starting state and
   event horizon. Measure one candidate at a time. Start its counters
   at zero. Keep one trial per candidate per workload.
2. In the observation build record entry attempts, retired steps,
   completed continuations and guard exits. A continuation means a
   fully retired block after the entry block. A guard can follow useful
   work. Ordinary control flow out of the region earns no guard penalty.
3. Rebuild without the counters. Compare elapsed time on the same host
   against a build with the candidate disabled. Use the same amount of
   guest work, confirm the ending state, interleave the two builds and
   use medians. Pass both times in the same unit. For a very long replay
   choose a coarser unit to stay below the input limit.
4. Rank trials, generate the selected build and verify on fresh input.
   The measurements cover the whole replay, including dispatch, guard
   checks, retries and lost opportunities to run other code. They do
   not measure time inside a single invocation. Independently measured
   savings may overlap when several regions are enabled together.

[The shared score](region_rank.omg) uses integer division at each step.

```text
saved_ppm = (baseline - elapsed) * 1,000,000 / baseline
score = saved_ppm * continuations / (attempts + continuations + guards)
```

The second factor rewards sustained execution. One guard costs another
entry in the denominator. This heuristic makes no estimate
of how many nanoseconds a guard costs. A higher score wins. An equal or
slower run, zero times, no completed continuations, inconsistent counters,
or a time or count above 10^12 gets zero. Live validation remains mandatory
even for a matching profile signature. Keep measurements separate for
different guest images, compiler builds and host configurations.

See [x86-64 generation](../processors/x86-translate/README.md#measured-pairs)
and [VR4300 generation](../processors/mips/README.md#measured-clusters).

## Charging for a new installation

For a warm trial, call `including_setup(@trial, setup, replays)`
before handing the result to either selector. Measure the **incremental**
cost of lowering, compiling, verifying and installing this region in
the same unit as the two warm times. Use the number of equivalent
replays expected before retirement or invalidation. Keep the original
trial if its elapsed time already includes those costs.

The returned trial uses `baseline * replays` and
`elapsed * replays + setup`. Its identity and counters still describe
one observed replay. Scaling all counters equally would cancel in the
score. Zero replays or missing warm times give a zero score. Saturating
arithmetic keeps excessive totals above the scoring limit. Choose a
coarser unit if either projected total would exceed 10¹².

For example, a pair saving 20 microseconds per matched replay needs
more than two replays to recover 40 microseconds of setup. Two give
a tie and four save 10% before weighting by continuations and guards.
Use the ordinary runner as the baseline for an installation decision.
Withholding entries after compilation measures only the value of
dispatch. For a shared placement, time the group and charge its
common costs once.

## Replay observations

These trials used the [previous chaining workloads](chaining.md) with
Omega `67a11e155d7`, Silicon starting at `661f227`, OsEmu starting at
`39c7f33` and the private Nostalgia `25e83656` harness. Timings include
process startup on one pinned Linux x86-64 CPU. Diagnostic builds were
separate from timing builds. Training used only the first Alpine window
and the first 24 N64 calls. The host was shared.

### Alpine ISO decompression

The same 144 sample rows produced two adjacent candidates. Build each
with the [OsEmu reader](https://github.com/CathedralOS/OsEmu/tree/main/tools/read-profile)
and use the profile from a single 50,000,007-step replay. Each row counts
only the work of the indicated pair, excluding any fallback retry.

| Start step | Source row | Attempts | Steps | Continuations | Guards |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 120,000,000 | 3 | 805,131 | 3,425,647 | 248,048 | 76,662 |
| 120,000,000 | 4 | 597,920 | 3,854,690 | 550,670 | 47,250 |
| 171,000,010 | 3 | 860,822 | 3,566,510 | 246,073 | 82,107 |
| 171,000,010 | 4 | 587,096 | 3,781,449 | 540,207 | 46,889 |

Row 3 attracted more entries. Row 4 completed more than twice as many
continuations. Row 3 often took its first branch, which counts as a normal early
exit.

For training, rotate the three builds and reverse their order for
twelve launches each. The linked baseline (`--train-trial=8`) and row 3
both took a median of 934.5 ms. Row 4 took 931 ms. With these medians in
microseconds, row 3 scored zero and row 4 scored 1,724. The generated
source for `--train-ranked=1` matched row 4 alone byte for byte. With a
budget of zero the source matched the linked baseline.

Freeze the selection before replaying the second window at step
171,000,010. Each timed run covered 50,000,007 steps without profiling
or checkpoint output. Alternate forward and reverse order for ten
launches per build. In separate checks, the end snapshots for both
windows matched the reference byte for byte.

| Held-out build | Median elapsed |
| --- | ---: |
| Previous unprofiled runner | 1,034 ms |
| Rebuilt unprofiled runner | 1,014 ms |
| Independent links | 953.5 ms |
| Both fusions (`--train-chain`) | 944.5 ms |
| Selected row 4 | 943.5 ms |

The selected pair took 1.0% less time than independent links. The
difference from both fusions was only 1 ms. Individual launches varied
by much more than either difference. Most of the improvement over the
unprofiled runner was already present with independent links.

### N64NICCC

Train after the first frame and replay from power-on through 24 calls
as [before](chaining.md#vr4300). Freeze each ordered cluster from the
same snapshot. In a separate build record the change in dispatches
and the exit after each pack attempt. The first timing pass reused the
previous binaries. A second pass refreshed the arithmetic and dense
byte-load packs with the current guard code. Both ordered the same
memory root first. Each pass used twelve timed launches per build.
Use the second medians, in microseconds, for the final selection.

| Root | Attempts | Steps | Continuations | Guards | First median | Refreshed median |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Tier 1 | — | — | — | — | 472.5 ms | 496 ms |
| `80001e60` | 3,523 | 103,738 | 8,638 | 857 | 477 ms | 503 ms |
| `8000158c` | 2,766 | 28,945 | 5,197 | 144 | 455.5 ms | 488 ms |
| `800016e0` | 1,632 | 38,259 | 4,769 | 215 | 473 ms | 498 ms |

The selector chose `8000158c` despite its smaller instruction count.
All candidates matched the per-call checks, final GPRs and 8 MiB RDRAM.
For validation, keep the selected pack fixed and extend the replay to
64 calls from boot, including the original 24. This added 40 unseen
frames. Both runs ended after 59 frames, 25,132,992 steps and 131,199,628
cycles. All 64 call checkpoints, final GPRs and full RDRAM matched.
These checks do not cover every device latch, hidden memory or pixels.

The selected region executed 58,550 steps, 0.23% of the longer run.
Over twelve launches each, median elapsed time was 1,154.5 ms with the
region and 1,145 ms for Tier 1. The small advantage in training did
not persist. Keep Tier 1 as the default.

### VR4300 device polling

Use the [N64NICCC replay](chaining.md#nostalgia) with the
same private core, Omega `67a11e155d7` and Silicon `b6e3ead` as the
baseline. Run the normal console loop from power-on without a Tier 2
pack. Keep the 3,000,000-step limit per call. Record steps, PC, total
cycles and completed frames after each call. At exit compare all 32
GPRs, the 32 hot Tier 1 PCs and all 8 MiB of RDRAM. These checks leave
pixels, hidden memory and some device state unobserved.

The console repeatedly returns from Tier 1 to read devices. Each read
still goes to the board. A kernel KSEG0 instruction fetch can use the
I-cache directly, and a KSEG1 load without watches can use the ordinary
uncached bus helper after its alignment check. In the two-cycle mode
the interpreter can extract LW operands directly. Single-cycle mode
keeps its pipeline interlock.

After validating a Tier 1 block, check for a leading LW that needs the
bus and for a taken backward BEQ or BNE with a NOP slot. The latter
can debit two steps and continue through normal lookup. A one-step
grant must still leave the delay slot pending. Recheck the effective
load address on every entry, including any active read watches.

The 64-call run ended at 59 completed frames, 25,132,992 steps and
131,199,628 cycles. Callgrind counted host instructions separately
from timing. Compare twelve timed launches per build pinned to one
Linux x86-64 CPU, alternating forward and reverse order. Times include
process startup and final output. Other builds used the shared host.

| Build | Host instructions | Median |
| --- | ---: | ---: |
| Baseline | 15,479,673,134 | 1,144.5 ms |
| Shorter interpreter path | 11,995,590,620 | 829 ms |
| Plus Tier 1 entry checks | 11,034,938,242 | 783.5 ms |

For a longer check, freeze the code before extending both replays
to 256 calls from power-on. Both covered 251 frames, 53,596,096 steps
and 430,608,165 cycles. The recorded state matched. Eight launches
per build in forward then reverse pairs took a median of 5,409.5 ms
before and 4,029.5 ms after (1.34×). This interval includes the first
64 calls. It measures the whole console, including rendering. This
workload polls frequently and the gains may differ for other guests.

#### First-instruction bus exits

On a new burst, a cached KSEG0 entry at the current I-cache generation
can identify a leading uncached LW before entering the dispatch loop.
Charge the cache hit, return zero executed steps and let the board issue
the real read. Changes in translation mode, generation or a relevant
read watch require the full path. The hit shortcut never supplies data
or advances cycles.

Using the same replay and compiler, compare Silicon `79d1ed9` with
the shortcut. Alternate the builds with an experimental branch-pair
variant in forward and reverse order. For 64 calls, eight launches
per build gave medians of 801.5 and 731 ms. Callgrind counted
11,034,938,242 and 10,654,675,604 host instructions respectively.
A second set of eight launches gave 828.5 and 762 ms.

For 256 calls, rotate through all six orders twice, including a trial
that also specialized the word read. Twelve launches per build gave
4,131 ms before and 4,017 ms after. The extra specialization took
4,018 ms and was omitted. Every recorded checkpoint and final output
matched the original replay. These are shared-host measurements.

A separate build counted 41,564,126 instructions executed by Tier 1
out of 53,596,096 (77.55%). Of 11,977,806 zero-step returns from
the dispatcher or shortcut, 11,929,650 used the shortcut. Exclude
those reads from Tier 1 coverage. The counter measures lifted
operations. Native JIT coverage requires separate measurement.

### Alpine table reads

The default read loop can now reuse a validated RAM view for a byte
stream and one for a lookup table. See the [guard conditions](../processors/x86/README.md#read-only-loops).
This trial used OsEmu `288e4c6`, Omega `67a11e155d7` and a baseline
of Silicon `b6e3ead`. Neither binary used a generated profile.

Start from the [Alpine shell](https://github.com/CathedralOS/OsEmu/blob/main/docs/seabios.md#replay-a-checksum-from-the-stock-live-shell).
Concatenate eight copies of `/bin/busybox` into `/tmp/bench` and
save at the marker before `cksum /tmp/bench`. Replay the same snapshot
with `--ram=512 --load --steps=50000007 --map-iso build/bench/alpine.iso`.
Alternate ABBA and BAAB twice on CPU 4. The medians include startup
and restore. In separate runs, compare the bytes from `--save-at`
and check the final diagnostics. All three snapshots matched.

| Workload | Starting step | Steps | Baseline | Table reduction |
| --- | ---: | ---: | ---: | ---: |
| File checksum | 7,388,809,914 | 50,000,007 | 1,385.5 ms | 1,266 ms |
| Kernel module startup | 2,170,000,007 | 20,000,003 | 1,805 ms | 1,687 ms |
| ISO decompression | 171,000,010 | 50,000,007 | 1,199.5 ms | 1,200.5 ms |

On the checksum interval, Callgrind counted 9,728,112,243 host
instructions before and 8,270,647,792 after, a 15.0% reduction.
Both counts include 1.24 billion instructions restoring the snapshot.
The shared host also ran compiler jobs. Treat timing changes on the
two unrelated intervals as noise until independently reproduced.

A separate cold run of [the file benchmark](https://github.com/CathedralOS/OsEmu/tree/main/tools/boot-bench#repeated-file-checksum)
with DMA reached stage 14 and returned all six checksums. The five
warm intervals had a median of 1,276.0 ms versus 1,682.7 ms before.
The shell took 354.45 seconds versus 312.95 seconds. Compiler load
varied during the runs. Replaying five additional startup snapshots
twice each for 20,000,003 steps gave matching end diagnostics and
13.38 versus 13.72 seconds total elapsed, but 11.65 versus 11.39
seconds of user CPU. The effect on cold boot remains uncertain.
For context, two QEMU TCG 10.0.13 runs around the baseline took
21.08 and 22.80 seconds to reach the shell, with warm medians of
68.1 and 93.2 ms.

### VR4300 stable device reads

Nostalgia synchronizes VI between CPU chunks. Within a chunk the
VI_CURRENT word is stable and reading it has no side effects. After
servicing the bus, the board can offer that word for the remainder
of the grant. Silicon checks the [three-instruction loop](../processors/mips/README.md#repeated-word-polls)
and the Count/Compare horizon before advancing any complete trips.
The next chunk starts without a sample.

Use N64NICCC as above with Omega `67a11e155d7`, Silicon `7f311bc`
and Nostalgia `f2ea5b0` as the control. Compare the helper and the
corresponding console change together. Alternate ABBA and BAAB three
times each on CPU 4. The host also ran compiler jobs.

| Calls | Control wall | Poll wall | Control user CPU | Poll user CPU |
| ---: | ---: | ---: | ---: | ---: |
| 64 | 903.5 ms | 508.5 ms | 726.5 ms | 394.5 ms |
| 256 | 4,772.5 ms | 2,924.5 ms | 3,822 ms | 2,315.5 ms |

Callgrind counted 10,654,675,604 and 5,933,933,011 host instructions
for 64 calls, a 44.3% reduction. Separate counters on the longer run
recorded 18,649,088 ordinary Tier 1 steps and 34,372,557 steps in
repeated polls out of 53,596,096 total. The combined 98.9% describes
this workload only. Neither path emits native code.

A separate 256-call comparison also recorded the GPRs, COP0 registers,
timer half tick, pending branch and delay state, VI origin, line,
field and last sync, MI interrupt bits, device clock, block hits and
lifts at each checkpoint. Those observations and final RDRAM, hidden
memory, SRAM and hot PC list matched byte for byte. This comparison
does not check every device latch or displayed pixel.

### Eight-instruction NOP blocks

A profile of the 64-call replay showed three frequent blocks of
eight NOPs. Once the existing code and budget guards pass, Tier 1
can advance across eight verified NOPs in one operation. A shorter
budget uses the ordinary executor.

Using Nostalgia `9e2f223`, the same Omega, and the MIPS code from
Silicon `6d4ae6b` as control, alternate ABBA and BAAB three times each
on CPU 1 for the short replay and twice each on CPU 0 for the longer
replay. The longer run included the additional observations above.
Both sets matched. Medians on the shared host were

| Calls | Control wall | Eight NOPs wall | Control user CPU | Eight NOPs user CPU |
| ---: | ---: | ---: | ---: | ---: |
| 64 | 360.5 ms | 339 ms | 339 ms | 322 ms |
| 256 | 1,843 ms | 1,800.5 ms | 1,782 ms | 1,755 ms |

Callgrind reported 5,346,829,251 and 4,948,561,610 host instructions
on the short replay. The smaller elapsed change on the longer run
is close to the variation between runs.

### Combined N64 replay

A separate comparison on CPU 0 measured the combined CPU and board
changes **before** the eight-NOP optimization. Compare Silicon
`b6e3ead` and Nostalgia `f2ea5b0` with Silicon `49ff5e0` and
Nostalgia `9e2f223`. Use eight launches per build at each length,
alternating ABBA and BAAB. Per-call steps, PC, cycles and completed
frame counts, plus final GPRs, hot PCs and RDRAM matched.

| Calls | Earlier wall | Later wall | Speedup | Earlier user CPU | Later user CPU |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 1,137 ms | 352.5 ms | 3.23× | 1,100 ms | 340 ms |
| 256 | 5,396.5 ms | 1,801 ms | 3.00× | 5,284 ms | 1,762 ms |

Both lengths use N64NICCC. This measures one demo, including its
device polling and RDP work. Other programs may spend their time
elsewhere.

### Cached x86-64 branches across pages

The [quiet RAM window](../processors/x86/README.md) can follow a
branch to another page if that page passes the entry checks, including
a positive fetch translation and an ordinary RAM frame. Recompute
the decode bank key before checking the new instruction bytes. A miss
returns the retired prefix with RIP at the destination. There is no
speculative page walk.

Use the RAM path from OsEmu `55abb24`, Omega `67a11e155d7` and Silicon `38a1ad9` as
control. Restore the Alpine checkpoints with 512 MiB and the mapped
ISO, without training. The starting steps in table order are
171,000,010, 1,220,000,007, 2,170,000,007, 7,388,809,914 and
6,870,000,007. Alternate ABBA and BAAB twice each on CPU 4.
The table gives medians in milliseconds, including restore. Other
jobs shared the host.

| Interval | Guest steps | Control wall | Cross-page wall | Control user CPU | Cross-page user CPU |
| --- | ---: | ---: | ---: | ---: | ---: |
| Decompression | 50,000,007 | 927.5 | 910 | 856 | 843 |
| Before module loading | 30,000,007 | 1,185.5 | 1,161.5 | 1,088.5 | 1,043.5 |
| Module startup | 20,000,003 | 1,366 | 1,338.5 | 1,210 | 1,199 |
| File replay | 50,000,007 | 1,167 | 1,094.5 | 986 | 943.5 |
| Services | 30,000,007 | 1,933 | 1,901 | 1,724 | 1,705.5 |

Separate profiled saves of the first four inputs and another 1,000,003
steps from each save matched byte for byte, including logs. Use
50,000,007 steps for the initial save before module loading. Callgrind
on 10,000,007 steps from that checkpoint counted 4,432,189,659 and
4,324,329,685 host instructions. Four other startup checkpoints each
showed less than 0.4% savings at that length. Treat the small elapsed
differences as provisional.

### Long instructions in x86 quiet windows

At the decompression checkpoint, a diagnostic run found 297,992 exits
from 303,035 quiet grants at the decode or fetch check. The optional
decode bank now retains longer completed instructions. A second RAM
probe lets a quiet window continue through a matching long instruction.
The first 5,000,000 steps took 1,815,960,696 host instructions under
Callgrind before this change and 1,631,148,735 after it. Both counts
include 680,066,828 instructions restoring the checkpoint.

Repeat the preceding comparison against Silicon `7b91c08` on CPU 2.
All eight profiled checkpoints and their logs agreed. Medians in
milliseconds for eight launches each were

| Interval | Control wall | Two probes wall | Control user CPU | Two probes user CPU |
| --- | ---: | ---: | ---: | ---: |
| Decompression | 942.5 | 745 | 855 | 694.5 |
| Before module loading | 1,137 | 1,144.5 | 1,046 | 1,034.5 |
| Module startup | 1,351.5 | 1,349.5 | 1,206.5 | 1,216.5 |
| File replay | 1,113 | 1,116 | 959.5 | 945.5 |
| Services | 1,919 | 1,897.5 | 1,697.5 | 1,706 |

Only decompression shows a clear improvement. Other intervals moved
in both directions on a shared host.

A separate cold Alpine boot on CPU 4 reached the shell in 313.08 s
and returned all six checksums. Its five warm intervals had a median
of 1,333.6 ms. The preceding control run reached the shell in 296.11 s
and had a warm median of 1,310.6 ms. The host recorded 1,058 and 69
additional throttled periods respectively. QEMU TCG runs surrounding
the candidate reached the shell in 20.63 and 23.38 s with warm medians
of 70.9 and 67.7 ms. These runs do not establish a cold boot gain.

### Other N64 workloads and masked polls

Two more public-domain programs from Peter Lemon's
[N64 collection](https://github.com/PeterLemon/N64/tree/7085543e4a19d8c539fc9e0a4d2869e788b4ed4b)
use the same memory sizes and call cap as N64NICCC.

| Program | SHA-256 of the big-endian image |
| --- | --- |
| [Cube](https://github.com/PeterLemon/N64/tree/7085543e4a19d8c539fc9e0a4d2869e788b4ed4b/RDP/16BPP/Triangle/Cube/FillTriangle320x240) | `884a256638e0932ea560ca085df946d6502ee56e64e6e0eadfd3899b66326259` |
| [LZ77](https://github.com/PeterLemon/N64/tree/7085543e4a19d8c539fc9e0a4d2869e788b4ed4b/Compress/LZ77/LZ77Decode) | `6486e2f7973f28244bfe329edc2bcf2256a40918af5865af0da7b0f884f6f0f9` |

Compare Silicon `b6e3ead` and Nostalgia `f2ea5b0` with the MIPS code
from Silicon `459f273` and Nostalgia `9e2f223`. Use release Omega
`67a11e155d7`. Alternate ABBA and BAAB twice each on CPU 0 for 64
calls and three times each on CPU 1 for eight calls. The checkpoints
and final data described under Combined N64 replay matched.

| Workload | Earlier wall | Later wall | Earlier user CPU | Later user CPU |
| --- | ---: | ---: | ---: | ---: |
| Cube, 64 calls | 1,293.5 ms | 481.5 ms | 1,276.5 ms | 462.5 ms |
| LZ77, 64 calls | 309.5 ms | 269.5 ms | 297 ms | 253 ms |
| LZ77, eight calls | 223.5 ms | 179 ms | 212.5 ms | 165 ms |

Cube completed 59 frames. LZ77 reaches a terminal spin by the ninth
checkpoint and reports no completed frames. Use eight calls to measure
startup and active decoding, including cartridge DMA.

In a separate experiment during higher host load, enable
[masked polls](../processors/mips/README.md#repeated-word-polls)
and grant PI_STATUS in the console only while DMA is pending and
the I/O busy interval has expired. Alternate ABBA and BAAB three times
each on CPU 0. For eight LZ77 calls the median fell from 376 to 261 ms
wall and 347 to 231.5 ms user CPU. Callgrind recorded 3,048,881,782
and 2,118,582,466 host instructions. Separate 256-call observations
on Cube, LZ77 and N64NICCC matched byte for byte, including CPU and
device clocks, cache hit and lift counts, RDRAM, hidden memory and SRAM.

### Long instructions in clocked windows

Extend the quiet-window suffix check to the ordinary clocked window.
Use the preceding setup with OsEmu #7. The guest snapshot, log and
resumed snapshot comparisons passed for decompression, pre-module
startup, module startup and file replay. The secondary cache test also
checks reuse with an empty primary entry followed by a suffix change.

Compare the x86 code at `9b59bda` with the extension on CPU 4. Alternate
ABBA and BAAB twice each, including restore. All timed terminal output
and diagnostics agreed. Median wall times in milliseconds follow.

| Interval | Steps | Quiet only | Both |
| --- | ---: | ---: | ---: |
| Decompression | 50,000,007 | 763.5 | 703.5 |
| Before modules | 30,000,007 | 1,153.5 | 1,115.5 |
| Module startup | 20,000,003 | 1,379 | 1,435 |
| Module startup | 100,000,007 | 5,319 | 5,093.5 |
| File replay | 50,000,007 | 1,102.5 | 1,141 |
| Services | 30,000,007 | 1,924.5 | 1,796 |

Short timings were mixed. Callgrind host instruction counts over
10,000,007 steps including restore fell from 4,235,397,381 to
4,198,638,501 before modules, 5,541,257,575 to 5,425,629,337 during
module startup and 5,365,448,259 to 5,236,383,244 in services.
Decompression barely changed at 1,631,148,735 vs 1,631,197,797
over five million steps.

For four consecutive checksums from the Alpine file checkpoint,
include `7b91c08` as a third control without either suffix check.
Run all six permutations. All 72 checksums and all logs agreed.
There were no additional cgroup throttles in this comparison.

| Median seconds | Control | Quiet only | Both |
| --- | ---: | ---: | ---: |
| Wall | 5.728 | 5.764 | 5.4635 |
| User CPU | 5.3485 | 5.4965 | 5.171 |

A separate cold run in the order QEMU TCG, control, both, QEMU TCG
reached the shell in 19.67, 300.61, 286.64 and 20.88 seconds.
The five warm checksum medians were 70.2, 1,309.3, 1,523.3 and
71.0 ms respectively. All 24 checksums agreed. The two OsEmu runs
moved in opposite directions for boot and warm checksums. Treat
single boots on this shared host as observations only.

### Repeated cached byte copies

Use [Nostalgia's Linux replay](https://github.com/CathedralOS/Nostalgia/tree/1996215/tools/n64_replay)
from `1996215` and release Omega `67a11e155d7`. Compare the VR4300
code in `209e583` with [cached copies](../processors/mips/README.md#cached-byte-copies).
For the eight-call LZ77 input, Callgrind with instruction collection
reported 2,118,816,992 vs 1,618,263,743 host instructions, down 23.6%.
The block executor alone went from 1,068,163,130 to 765,694,744.
These counts include initialization and output.

For a cumulative comparison copy the same replay tool into Nostalgia
`f2ea5b0` beside Silicon `b6e3ead`. Use CPU 1 and tmpfs, alternating
ABBA and BAAB twice each. All 48 timed outputs agreed. The candidate
also matched the earlier 64-call LZ77 record and all three 256-call
audits including hit and lift counts. Median times in milliseconds on
a shared host with other builds running follow.

| Input | Calls | Earlier elapsed | Later elapsed | Earlier user CPU | Later user CPU |
| --- | ---: | ---: | ---: | ---: | ---: |
| LZ77 | 8 | 452.5 | 189.5 | 418 | 169.5 |
| Cube | 64 | 2,511 | 766.5 | 2,446 | 739.5 |
| N64NICCC | 64 | 2,191.5 | 525.5 | 2,128.5 | 481.5 |

These are whole-replay changes including boot and device polling.
Only LZ77 measures the copy loop directly. The other programs check
for regressions outside this instruction sequence. The timings do
not measure complete game performance or host graphics presentation.

A separate comparison against just the preceding PI board used the
same replay tool and CPU. In eight launches per build LZ77 elapsed
fell from 126.5 to 107.5 ms. N64NICCC stayed at 288.5 ms. Cube elapsed
rose from 432 to 464 ms and a 16-launch repeat rose from 842.5 to
881 ms. Both experiments saw cgroup throttling. Cube instruction
counts differed by 0.024% (6,340,802,966 vs 6,342,326,630). On a further
16-launch repeat with the test workers sharing one CPU and the replay
on its own CPU, Cube measured 761 vs 757.5 ms. Treat the change on
Cube as inconclusive.

### Page checks in a quiet x86 run

Both quiet-window entry paths validate the first qword with
`fast_window`. Check subsequent offsets on the continuation edge,
before reading the next instruction. Offsets 4089–4095 stop the run
even when the board can supply the bytes and the decode bank matches.
A target on a different page needs its own translation check.

Compare with the x86 code at `c6d6c5d` using the same setup as the
clocked-window comparison. All four pairs of Alpine checkpoints,
resume images and logs matched. The unprofiled decompression save also
matched. All 430 native and Psi comparisons agreed. Host instruction
counts include restore.

| Interval | Guest steps | Prior Ir | Candidate Ir |
| --- | ---: | ---: | ---: |
| Decompression | 5,000,000 | 1,631,197,797 | 1,606,340,181 |
| Before modules | 10,000,007 | 4,198,638,501 | 4,176,734,796 |
| Modules | 10,000,007 | 5,425,629,337 | 5,410,037,680 |
| Services | 10,000,007 | 5,236,383,244 | 5,231,106,236 |

Use CPU 4, the longer timed intervals below and eight runs per build
per pass in alternating ABBA and BAAB groups. In the second pass,
start with file replay and services, then test the other intervals.
The host saw 74 and 502 additional throttled periods respectively.
A compiler shared CPU 4 during part of the first file replay.
Median wall times in milliseconds follow.

| Interval | Guest steps | Prior | Changed | Repeat prior | Repeat changed |
| --- | ---: | ---: | ---: | ---: | ---: |
| Decompression | 50,000,007 | 766.5 | 683.5 | 872.5 | 800 |
| Before modules | 30,000,007 | 1,236 | 1,178 | 1,333.5 | 1,231.5 |
| Modules | 20,000,003 | 1,417.5 | 1,354.5 | 1,676.5 | 1,650.5 |
| File replay | 50,000,007 | 1,311 | 1,205.5 | 1,084.5 | 1,076.5 |
| Services | 30,000,007 | 1,942.5 | 1,939.5 | 1,906 | 1,923.5 |

The strongest results were in decompression and before module loading.
File replay and services were inconclusive. A separate trial folding a
short conditional branch after a register ALU operation raised the
decompression count to 1,708,965,307 and was discarded.

### Cumulative replay after page checks

The following runs use the ordinary processor packages at Silicon
`f2c99ed`. They exclude the experimental Chi exporter. Keep the
same Omega release, `67a11e155d7`, for both sides of the comparison.

#### Alpine

Use the [repeated file checksum](https://github.com/CathedralOS/OsEmu/tree/55abb24/tools/boot-bench#repeated-file-checksum)
on CPU 4 with the stock Alpine 3.22.2 virtual ISO. Use the OsEmu
`55abb24` harness throughout. Run TCG, the earlier DMA runner
(Silicon `b6e3ead`, OsEmu `288e4c6`), the later DMA runner
(OsEmu `55abb24`) and TCG again. All four boots reached stage 14
and all 24 checksums matched. The shell time is stage 6. The warm
median uses the five differences ending at stages 9–13.

| Runner | Shell seconds | Warm median ms |
| --- | ---: | ---: |
| TCG first | 26.611 | 68.788 |
| Earlier DMA | 315.585 | 1,541.945 |
| Later DMA | 287.288 | 1,249.128 |
| TCG last | 20.094 | 68.172 |

The two DMA runs saw 313 and 12 additional throttled periods respectively.
The compiler was active during the first part of this trial. A single
boot each cannot isolate the effect of a particular change. The later
runner still took about 11–14 times as long to reach the shell and
18 times as long for a warm checksum as these TCG runs.

#### N64

Repeat the cumulative [cached copy comparison](#repeated-cached-byte-copies)
after compiler activity subsides. Use the same two binaries and eight
runs each, pinned to CPU 1. Compare each binary output to the saved
reference before proceeding. All 48 records matched. Times below are
process medians in milliseconds, including startup and output.

| Input | Calls | Earlier wall | Later wall | Earlier user | Later user | Wall speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| LZ77 | 8 | 223 | 103.5 | 208 | 87.5 | 2.15× |
| Cube | 64 | 1,386.5 | 474 | 1,330.5 | 418.5 | 2.93× |
| N64NICCC | 64 | 1,113.5 | 284 | 1,073 | 265.5 | 3.92× |

Each call ends at a frame boundary or a step limit. This comparison
covers three public-domain programs in the console core. It does not
measure presentation or general game compatibility.

##### Where the N64 steps went

Use Nostalgia `1996215` and the same Silicon processor as the later
runner. For this separate coverage pass, add three counters to the
console in a private build of `tools/n64_replay`. In `step_one_inner`
count the steps returned by `run_vr4300_tier1_burst`. In `slow_bus_step`
count `repeated` as poll steps and count the initiating bus step once
unless a read watchpoint stopped it. Sum the first little-endian u64 in
each replay record to check the total independently. Short records are
32 bytes each and the 256-call records are 656 bytes each. Compare the
normal output before any appended counters with the reference replay.

| Input | Calls | Tier 1 steps | Repeated poll steps | Bus steps | Total steps |
| --- | ---: | ---: | ---: | ---: | ---: |
| LZ77 | 8 | 14,910,074 | 9,032,067 | 57,859 | 24,000,000 |
| Cube | 64 | 7,879,801 | 16,979,982 | 94,521 | 24,954,304 |
| N64NICCC | 64 | 8,116,643 | 16,895,721 | 120,628 | 25,132,992 |
| LZ77 | 256 | 756,006,400 | 9,032,067 | 2,961,533 | 768,000,000 |
| Cube | 256 | 11,417,068 | 43,273,893 | 234,543 | 54,925,504 |
| N64NICCC | 256 | 9,890,720 | 43,404,624 | 300,752 | 53,596,096 |

All six sums and replay outputs agreed. Tier 1 and poll repetition
together handled 99.44–99.76% of the steps. Repeated polls alone
accounted for more than two thirds of the steps in both graphics
programs. The long LZ77 run mostly measured a terminal spin loop.
Use the eight-call run for decompression. These counts describe
scheduler paths. They cannot establish native Chi coverage or the
fraction of host time spent on each path.

### Integer operations in VR4300 blocks and delay slots

Repeat the short [N64 replays](#n64) with Nostalgia `2bf731c` and
Omega `67a11e155d7`. The ordinary runner uses Silicon `37c78a2`. The
changes through `3922eb3` add optional frame adapters and tests without
changing this runner. Compare direct execution in `run_straight_in_block`
only, direct execution in `run_delay_slot` only, and both together.
Use the standard console with no native provider.

In a separate instrumented runner, count the low byte of the packed
operation at `run_delay_slot`. The eight-call LZ77 input executed
522,244 ADDU, 399,269 ADDIU and 261,107 OR delay slots. In straight
execution the same run saw 786,436 XOR, 524,288 SLTU and 262,144 each
of SUBU, SLLV and SRLV. Use fresh builds without the counters for
the measurements below.

Pin to CPU 0. Let A, B, C and D denote ordinary, straight only, delay
only and both. Repeat ABCD BDAC DCBA CADB three times per input.
Times are median elapsed / user CPU milliseconds over twelve launches,
including startup and output.

| Input | Ordinary | Straight only | Delay only | Both |
| --- | ---: | ---: | ---: | ---: |
| LZ77, 8 calls | 107 / 89.5 | 101 / 86.5 | 99 / 83.5 | 98 / 83.5 |
| N64NICCC, 64 calls | 290.5 / 270.5 | 286.5 / 268 | 287 / 267 | 287 / 268 |
| Cube, 64 calls | 444 / 423 | 446.5 / 420 | 459.5 / 426.5 | 440.5 / 414.5 |

There were 329 throttled periods. Callgrind counted 1,627,435,100,
1,548,443,733, 1,539,413,103 and 1,460,072,535 host instructions on
LZ77 in the same column order. Every variant matched all seven full
records including hot PCs, cache counters and RAM. This includes 64
and 256 calls on all three inputs plus eight calls on LZ77.

A second pass on CPU 4 saw 15 throttled periods. LZ77 took 106 / 90 ms
originally and 98.5 / 86 ms with both changes. The corresponding
N64NICCC times were 300 / 282 and 297.5 / 277 ms, and Cube took
451.5 / 433.5 and 447.5 / 426.5 ms. The clearest gain was on LZ77.

For a cumulative comparison repeat the [cached copy baseline](#repeated-cached-byte-copies)
against both changes together on CPU 4. Run ABBA BAAB twice per
input, checking the reference output each time. This run saw 227
throttled periods. These speedups include the intervening console
and processor changes.

| Input | Original wall / user ms | Updated wall / user ms | Wall speedup |
| --- | ---: | ---: | ---: |
| LZ77 | 238 / 220 | 102.5 / 85.5 | 2.32× |
| N64NICCC | 1,175 / 1,152.5 | 316 / 280 | 3.72× |
| Cube | 1,416.5 / 1,368.5 | 461.5 / 432.5 | 3.07× |

### Mask and variable shifts in a VR4300 block

Repeat the three [short replays](#n64) with Nostalgia `2bf731c`
and Omega `67a11e155d7`. In a separate profiling build, count
adjacent straight-line operations within the same block. LZ77 saw
261,118 ANDI to SUBU transitions and 261,109 SUBU to SRLV transitions.
The same pattern occurred during startup on the other two inputs.

After an ANDI, check for SUBU, SRLV and SLLV within the current
lift and budget. These word operations cannot fault. Apply each
write in order, restore r0 between operations and charge all four
instructions. A short grant still stops at any instruction. The
delay-slot path never looks ahead.

Compare the ordinary path through `07f9b72` with the grouped path.
The intervening optional Chi tools do not run in these replays.
Callgrind counted 1,460,072,535 and 1,385,119,249 host instructions
on LZ77, a reduction of 5.1%. The seven standard output files
matched byte for byte, including longer 256-call replays.

Pin to CPU 4 and run ABBA BAAB five times per input, comparing the
complete output each time. Median elapsed / user CPU milliseconds
over twenty launches per build include startup and output. There
were no throttled periods.

| Input | Ordinary | Grouped |
| --- | ---: | ---: |
| LZ77, 8 calls | 109 / 94 | 103 / 87.5 |
| N64NICCC, 64 calls | 308.5 / 284 | 310.5 / 284.5 |
| Cube, 64 calls | 472 / 449.5 | 478.5 / 434 |

In a separate twelve-launch comparison with a third candidate
interleaved, LZ77 took 100.5 / 86.5 and 101 / 83 ms, N64NICCC took
290 / 275.5 and 290 / 278 ms, and Cube took 456.5 / 436 and
445.5 / 428 ms. The reduction in host work is clearest on LZ77.
There is no consistent elapsed-time gain on the longer replays.

### A native branch inside a VR4300 block

Use the three short replays with Nostalgia `2bf731c`, Silicon
`7fbfc48` and release Omega `67a11e155d7`. This experiment used a
private replay host with native execution authority. The standard CPU
and console have no probe. The [frame adapter](../processors/mips/vr4300/README.md#calling-a-register-only-chi-entry)
is available separately.

Extract ten big-endian words from the running guest at
`0xffffffff80000148`, through the delay slot at `0xffffffff8000016c`.
Use [emit_guest](../tools/chi-translate/README.md) with `mips ffffffff80000148`
on Omega `ceac1c1f222` and compile the module with the native driver
on `f5c43d11c34`. Load it once per replay. In `jump_in_self` of the
experimental host, screen on the first packed operation and room for
ten operations. Check the whole sequence before entering the image.
On success, account for the first eight operations and finish the
branch and delay slot through `finish_ds_ok`.

Compare the ordinary runner, a prototype calling the shared frame
checks on every visit, and the adapter validating the register layout
at installation. Run all six orders twice on CPU 4. The table shows
median elapsed / user CPU milliseconds including process launch and
excluding compilation. The host recorded 26 throttled periods.

| Input | Native visits per trial | Ordinary | General checks | Prepared layout |
| --- | ---: | ---: | ---: | ---: |
| LZ77 | 215,603 | 107.5 / 95.5 | 117.5 / 103 | 111.5 / 95.5 |
| N64NICCC | 200,534 | 297 / 281.5 | 315 / 299 | 303 / 288.5 |
| Cube | 248,042 | 458 / 439 | 497.5 / 466 | 462.5 / 440 |

Removing the visit counter left identical replay bytes on these
three cuts, 64 calls of LZ77 and all three 256-call runs. Each
visit accounts for ten guest instructions, or 8.0–9.9% of the short
runs. Callgrind counted 1,627,435,100 host instructions for ordinary
LZ77, 1,713,671,141 with general checks and 1,622,960,389 with a
prepared layout. Moving validation saved instructions relative to the
prototype. None of the three programs showed an elapsed-time win over
ordinary execution.

### Guarding a taken VR4300 path

Repeat the preceding experiment with the adapter in Silicon `32e414d`,
the same Nostalgia and Omega revisions and a private host. Capture
19 words at the same start, through the slot at `0xffffffff80000190`.
Use [emit_guest taken](../tools/chi-translate/README.md#vr4300-taken-paths).
The first BEQ skips three words on a hit. The frame includes both
delay slots and returns the second branch's destination. An unaligned
result of 1 discards the entire tentative frame. Fall back without
debiting a step. Keep the packed operation index separate from time
when resuming at the second branch. The index advances by 17 while
the clock advances by 14 before normal branch completion.

The 4,754-byte module compiled to a 704-byte entry. Omega `77866a57abc`
reproduced the native library byte for byte. A separate 65,536-case
native check compared the computed registers, two final successors
and unchanged state on a rejected first branch.

Use a reusable 67-word buffer in all three experimental builds.
The checked build uses `prepare_taken`, `stage_taken` and `commit_taken`
and compares both lifted slices on every visit. The other two are
local trials. The cached trial checks the packed operations when
filling the Tier 1 cache and retains the entry index only for that
immutable lift and provider. The specialized trial additionally uses
constant register masks to select transfers in groups of eight.
Keep the normal live block, cache and grant checks in all builds.

Alternate the four builds on CPU 4 with each occupying each position
three times. Use 8 replay calls for LZ77 and 64 for the other two.
These are median elapsed / user CPU milliseconds over 12 launches
per build, excluding compilation. There were three throttled periods.

| Input | Visits committed | Ordinary | Checked | Cached | Specialized |
| --- | ---: | ---: | ---: | ---: | ---: |
| LZ77 | 207,984 | 108 / 95.5 | 105 / 87.5 | 102 / 88.5 | 101.5 / 83 |
| N64NICCC | 171,870 | 311 / 289 | 300.5 / 280 | 297.5 / 275 | 306 / 277.5 |
| Cube | 240,995 | 468 / 444.5 | 450 / 429.5 | 457 / 435 | 455 / 428.5 |

Every visit committed 16 instructions. All three variants matched
the ordinary replay bytes after removing the added visit counter,
including the longer cuts listed above. The LZ77 count represents
3,327,744 of 24,000,000 guest steps (13.9%). Callgrind counted
1,627,435,100 host instructions for ordinary LZ77, 1,505,151,422
checked, 1,435,079,074 cached and 1,364,450,900 specialized.

An earlier round under heavier load substituted the specialized
ten-word image for the cached build. It saw 284 throttled periods.
Ordinary, checked and specialized two-branch medians respectively
were 108, 105.5 and 98 ms on LZ77, 305, 304.5 and 319.5 ms on
N64NICCC and 459, 455 and 447.5 ms on Cube. Only LZ77 consistently
benefited from specialization over the checked build. The standard
console still uses ordinary execution. Neither the experimental
loader nor a native image ships with the adapter.

### Generated spans inside reserved RAM intervals

Use OsEmu `55abb24`, Omega `67a11e155d7` and the same Alpine checkpoints
as the cross-page test. Compare the default runner at Silicon `f2c99ed`
with the updated default and a private build of the updated CPU using
[the 144-record chain profile](chaining.md#osemu). Regenerate the module
with the updated emitter. Train only on the earlier decompression window.
For each interval run all six orders twice on CPU 4. The table gives
process medians in milliseconds including restore, with profiling off.

| Interval | Steps | Earlier wall | Default wall | Profile wall | Earlier user | Default user | Profile user |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Decompression | 50,000,007 | 682.5 | 668.5 | 621 | 622 | 620.5 | 574 |
| Module startup | 20,000,003 | 1,404.5 | 1,440.5 | 1,399 | 1,207.5 | 1,224.5 | 1,219 |
| File replay | 50,000,007 | 1,163.5 | 1,131.5 | 1,161 | 969.5 | 960 | 983 |

The updated profile ran the held-out decompression interval about 7%
faster than the updated default. Across the other intervals the small
differences changed direction. Two throttled periods were recorded,
and individual runs had large outliers on this shared host.

For coverage, compare separate instrumented builds with the same training
data before and after the change. The earlier chain executed 117,379
steps in 17,374 entries. Reusing the reservation raised this to 26,550,145
steps in 3,096,157 entries (53.1% of the interval). The code was compiled
offline. These counters do not measure runtime Chi compilation.

All timed serial output and ending diagnostics agreed. Separately save
and compare full checkpoints after each interval and another 1,000,003
steps. Include two additional intervals of 20,000,003 steps each at the
before-module and services checkpoints. All ten comparisons against the
earlier default agreed for each updated runner. Callgrind on the first
five million decompression steps counted 1,606,340,181 host instructions
before and 1,606,339,488 after in the default build, including restore.

### Reusing the decode key on a clocked page

Compare the default Silicon `be12a99` CPU with the page-key change,
using OsEmu `55abb24` and Omega `67a11e155d7` on Linux x86-64. Use
the preceding replay procedure without a generated profile. A third
build changed only the key calculation. Repeat all six orders twice
on CPU 4. There were no throttled periods during these replays.

| Alpine interval | Steps | Earlier wall ms | Later wall ms | Earlier user ms | Later user ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Decompression | 50,000,007 | 691 | 680.5 | 625.5 | 629 |
| Module startup | 20,000,003 | 1,313.5 | 1,345 | 1,176 | 1,178 |
| File replay | 50,000,007 | 1,091 | 1,079 | 936 | 926.5 |
| Services | 20,000,003 | 1,325.5 | 1,280 | 1,126 | 1,106 |

The services replay used the clocked path heavily. Callgrind counted
5,230,843,456 and 5,147,294,392 host instructions respectively over its
first 10,000,007 steps including restore. The reduction was 1.6%.
Short timings on the other workloads were mixed. Full checkpoints and
continuations matched for these four intervals and the before-module
interval.

Repeat the cold Alpine DMA boot and six checksums twice, reversing
the order. Both runs of each binary passed the live marker and checksum
checks. CPU time covers the whole benchmark through the final marker.

| Order | Earlier shell s | Later shell s | Earlier user s | Later user s |
| --- | ---: | ---: | ---: | ---: |
| Earlier first | 292.314 | 319.697 | 297.828 | 289.536 |
| Later first | 293.571 | 288.569 | 303.778 | 296.413 |

Concurrent builds caused 1,151 and 2,997 throttled periods in the
first pair and 1,559 and 1,375 respectively in the second. User CPU
time fell in both comparisons. The shell timings changed direction.

### Indexed loads and one deferred store

Repeat the 144-record training experiment on OsEmu `55abb24` with
Omega `67a11e155d7`. Use plain `--train` with eight rows for both
profiles. Compare against the unprofiled CPU. All three builds use
the CPU before the page-key change. The new profile includes the
[19-byte word copy](../processors/x86-translate/README.md#compiling-straight-line-spans).
Use all six orders twice on CPU 4 with profiling off. Times are
process medians in milliseconds including restore. There were 904
throttled periods during the comparison.

| Alpine interval | Default wall | Earlier profile wall | New profile wall | Default user | Earlier profile user | New profile user |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Decompression | 669 | 608 | 579.5 | 611.5 | 566.5 | 524.5 |
| Before modules | 931 | 998.5 | 970.5 | 776.5 | 833 | 826 |
| Module startup | 1,368.5 | 1,390 | 1,414.5 | 1,198 | 1,214.5 | 1,219 |
| File replay | 1,070 | 1,079 | 1,075 | 924.5 | 924 | 923 |
| Services | 1,344 | 1,407.5 | 1,335.5 | 1,168 | 1,226.5 | 1,165.5 |

In separate profiling runs the compiled share of the 50,000,007
decompression steps rose from 53.1% to 56.6%. Over the first five
million steps, Callgrind counted 1,606,339,488 host instructions by
default, 1,393,753,913 with the earlier profile and 1,362,635,656
with the new one, including restore. Before modules the share rose
from 8.7% to 10.6% of 20,000,003 steps. Dispatch still cost more than
it saved there. Neither profile recorded hits in the other timed
intervals. Keep profiles opt-in.

Each profile matched the default checkpoint byte for byte at all five
cuts and after another 1,000,003 steps. The same checks passed on a
sixth interval of 20,000,003 steps from the after-module checkpoint.

### Direct selection by first word

Use the earlier 144-record training set with a sixteen-row cap and
one row per first word. This produced fifteen rows. Compare the three
runners from the same pre-page-key CPU on CPU 3 using the preceding
procedure. All five timed outputs and diagnostics agreed in every run.
All six checkpoints and their continuations agreed byte for byte.
There were 952 throttled periods, with particularly slow services runs.
Treat the small timing differences cautiously.

| Alpine interval | Default wall ms | Eight rows wall ms | Direct wall ms | Default user ms | Eight rows user ms | Direct user ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Decompression | 683.5 | 600.5 | 585.5 | 635.5 | 546 | 523 |
| Before modules | 910 | 958 | 944.5 | 796.5 | 849.5 | 815 |
| Module startup | 1,482 | 1,447.5 | 1,436.5 | 1,316.5 | 1,285 | 1,266 |
| File replay | 1,108.5 | 1,150.5 | 1,123.5 | 946 | 970 | 959 |
| Services | 2,122.5 | 2,157 | 2,121.5 | 1,851.5 | 1,866 | 1,817 |

The wider profile covered 33,477,168 of 50,000,007 decompression
steps and 3,599,297 of 20,000,003 steps before modules. It recorded
no hits at the other four cuts. On the first five million decompression
steps Callgrind counted 1,362,635,656 host instructions with eight
rows, 1,335,153,203 with fifteen sequential checks and 1,309,041,133
with direct selection, including the same restore. The two fifteen-row
runs executed the same spans. Dispatch itself accounted for 84,088,727
and 57,976,657 host instructions respectively.

### Byte tests and immediate register moves

Use Silicon `6743784`, OsEmu `24a9eca` and Omega `67a11e155d7`.
Regenerate the direct profile above with and without support for MOV
with a four-byte immediate and TEST on low registers. Keep the runner
fixed. Both profiles have fifteen rows. The newer one can compute a
table address after a stack load, read three fields, test a bit of one
of them and branch in one twelve-instruction span.

On CPU 4, balance twelve trials of each build in groups of four. A
fourth local build also reused the code check for a backward branch
inside a reserved interval. The times below include restore and
exclude sampling and compilation. There were three throttled periods.

| Profile | Decompression steps in spans | Decompression wall / user ms | Before modules steps in spans | Before modules wall / user ms |
| --- | ---: | ---: | ---: | ---: |
| Default | 0 | 728.5 / 656 | 0 | 875.5 / 771 |
| Earlier direct | 33,477,168 | 615 / 540.5 | 3,599,297 | 910.5 / 802.5 |
| Extended direct | 35,950,192 | 594 / 512.5 | 3,181,578 | 953 / 829.5 |
| Local repeated loop | 35,950,192 | 556.5 / 495.5 | 3,181,578 | 956.5 / 827 |

All builds agreed on output and ending diagnostics in the timed runs.
All six checkpoints and their continuations matched byte for byte.
The other four cuts had no span hits. On five million decompression
steps, Callgrind counted 1,576,679,776, 1,316,468,508, 1,275,658,089
and 1,263,496,324 host instructions respectively. On the full
20,000,003-step pre-module cut the counts were 7,205,469,412,
7,626,001,760, 7,721,163,355 and 7,691,323,022. Longer spans can
lose matches when code changes between phases. Keep a separate
baseline for each phase. The default runner uses no generated profile.

### Screening keyed spans at decode publication

Use [OsEmu's alternate entry trainer](https://github.com/CathedralOS/OsEmu/blob/b6c9a76/tools/read-profile/README.md#keep-branch-targets-inside-a-longer-span)
with the same 144 records. Generate a separate module for each
emitter. Compare Silicon `ecb6417` with its ordinary profile, its
sixteen-row profile, and the same rows with the full code check
at cache insertion. Use the same reset application as above. This
trial includes the register loop reorganization in Silicon `a19fb96`.
Run all six orders twice on CPU 4. The table reports median wall /
user CPU milliseconds including restore. There were no throttled
periods.

| Replay | Default | First word | Whole row |
| --- | ---: | ---: | ---: |
| Decompression | 742 / 649 | 512.5 / 457 | 517 / 465 |
| Before modules | 974 / 775.5 | 968.5 / 833.5 | 910 / 785 |

The two generated profiles retired the same number of compiled steps.
They covered 40,651,442 of 50,000,007 during decompression and
3,136,144 of 20,000,003 before modules. No other cut recorded a hit.
Timed outputs and ending diagnostics agreed. All six complete
checkpoints and continuations agreed with the ordinary runner.

Before modules, screening out repeated prefix matches cut Callgrind
host instructions from 7,864,625,997 to 7,454,347,585. The ordinary
build still used fewer at 7,205,469,412. The same screening cost
33,329 extra instructions on the first five million decompression
steps, from 1,206,060,738 to 1,206,094,067. The ordinary build used
1,576,679,776. The gain depends on how often code shares a prefix
with a selected row but differs later.

Run the repeated file benchmark above with these same default and
whole-row builds between two TCG launches. All four cold boots
reached stage 14 and all 24 file checksums matched. Report stage 6
after checking the guest architecture and version. Take the warm
median over the five intervals ending at stages 9 through 13.

| Runner | Shell seconds | Warm median ms | Throttled periods |
| --- | ---: | ---: | ---: |
| TCG first | 21.840 | 77.995 | 148 |
| Default | 293.112 | 1,359.168 | 1,352 |
| Whole row | 317.317 | 1,203.915 | 1,813 |
| TCG last | 20.951 | 71.392 | 70 |

Other compiler jobs ran concurrently. The default took 13.4–14.0
times as long to reach this prompt as TCG. The generated build took
longer still. These single runs do not establish a boot improvement.
The file replay recorded no span hits, so the warm timings cannot
establish a benefit from translating these rows either.

The final implementation (`1f152ee`) also screens shared prefixes
and linked rows. It examines the fetch context before a cold decode
can change the address space. Repeating the six-order experiment
twice with this build instead of the initial whole-row build gave
the following results. This set saw 138 throttled periods.

| Replay | Default | First word | Whole row |
| --- | ---: | ---: | ---: |
| Decompression | 667 / 612.5 | 507 / 454 | 546 / 476.5 |
| Before modules | 928 / 789 | 979.5 / 836.5 | 976.5 / 828 |

Callgrind counted 1,206,014,891 host instructions on the five-million
step cut and 7,427,010,179 before modules. The six checkpoints and
continuations still matched. The reduction in pre-module work is
repeatable in instruction counts. Elapsed time shows no consistent
advantage over first-word screening.

### Cached prefixes and accessed page tables

Compare Silicon `6b9b75d`, the same CPU with a trailing-zero count for
matching instruction prefixes, and both that guard and the shorter
page walk. Use OsEmu `24a9eca`, Omega `67a11e155d7`, default reset builds
without a profile, and the Alpine inputs above. On CPU 4 run all six
orders twice for short intervals and once for the complete file test.
The table gives median wall / user CPU milliseconds, including restore.

| Replay | Original | Prefix | Both |
| --- | ---: | ---: | ---: |
| Decompression, 50,000,007 steps | 687 / 606 | 700 / 608.5 | 678.5 / 602 |
| File, 50,000,007 steps | 1,057 / 861.5 | 1,056.5 / 883.5 | 990 / 846.5 |
| Modules, 20,000,003 steps | 1,550.5 / 1,254 | 1,424 / 1,190 | 1,392.5 / 1,202 |
| Services, 20,000,003 steps | 1,368 / 1,163.5 | 1,301.5 / 1,127 | 1,282 / 1,109 |
| Four file checksums | 4,994.5 / 4,556.5 | 4,897 / 4,541 | 4,824 / 4,473.5 |

For the last row continue after the first checksum at the RUN-72 marker.
Run `cksum /tmp/bench` three more times and stop at END-72. All 72
checksums were `2739676990 6469696 /tmp/bench`. All serial output and
ending diagnostics agreed. Each change also matched all six checkpoint
pairs, including before and after modules, at the cut and after another
1,000,003 steps. The short runs saw 171 throttled periods and the long
ones saw one. Timing alone cannot resolve the small changes reliably.

Callgrind on five million decompression steps counted 1,586,780,757
host instructions originally and 1,576,679,776 with either updated
build. On the short file interval the counts were 6,757,610,672,
6,736,425,400 and 6,696,229,132. The last change reduced instructions
in the 64-bit page walker from 352,494,225 to 312,297,957. It still
reads each entry and reports missing or malformed descendants before
ancestor permission failures. These are local replay measurements.

### Cached register operations on Alpine

Use OsEmu `b6c9a76`, Omega `67a11e155d7`, and default reset builds with
no generated profile. With the same inputs as the prefix measurements
above, compare the read-variant guard at Silicon `9225795` with the new
register dispatch. These Callgrind totals include restoring the guest.

| Replay | Steps | Original host instructions | Register shortcuts |
| --- | ---: | ---: | ---: |
| Decompression | 5,000,000 | 1,576,681,347 | 1,570,036,235 |
| Before modules | 20,000,003 | 7,205,807,258 | 7,162,591,183 |
| Services | 20,000,003 | 8,851,756,846 | 8,775,784,779 |

For elapsed time use the earlier `1f152ee` baseline, which also predates
the explicit read-variant guards. Pin each run to CPU 4 and repeat
ABBA BAAB three times per interval. Times are median wall / user CPU
milliseconds including restore, without instrumentation.

| Replay | Original | Register shortcuts |
| --- | ---: | ---: |
| Decompression, 50,000,007 steps | 713.5 / 648 | 670 / 608.5 |
| Before modules, 20,000,003 steps | 947 / 787 | 923 / 791.5 |
| Modules, 20,000,003 steps | 1,326.5 / 1,195.5 | 1,334 / 1,216.5 |
| Services, 20,000,003 steps | 1,454 / 1,208.5 | 1,397.5 / 1,183 |
| File, 50,000,007 steps | 1,066 / 901.5 | 1,046.5 / 873.5 |

There were 258 throttled periods. The shorter host instruction sequences
are repeatable on these inputs. Elapsed time varies with the interval.
All timed serial output and ending diagnostics matched. The five full
checkpoints plus one after modules matched byte for byte at the cut
and after another 1,000,003 steps.

For a full boot use the same two timing builds and the repeated
file checksum procedure on CPU 4. Bracket them with QEMU TCG. Use
stage 6 for shell time and the five differences ending at stages
9 through 13 for the warm median. All four launches reached stage
14 and all 24 checksums matched.

| Runner | Shell seconds | Warm median ms | Throttled periods |
| --- | ---: | ---: | ---: |
| TCG first | 20.666 | 71.961 | 156 |
| Original | 288.051 | 1,122.412 | 1,738 |
| Register shortcuts | 280.268 | 1,110.935 | 2,508 |
| TCG last | 21.957 | 71.249 | 172 |

The updated runner took 12.8–13.6 times as long as TCG to reach this
prompt. These single boots with concurrent compiler jobs do not
establish how much of the difference between OsEmu runs came from
the register changes.

### Cumulative comparisons with the original builds

Use release Omega `67a11e155d7` on both sides. These tests include
board and processor changes. They measure the default builds without a
private profile or a Chi provider.

#### Alpine boot and file checksums

Repeat the [Alpine comparison](#alpine) on CPU 4 with the same stock
ISO and six checksums per boot. The earlier runner uses Silicon
`b6e3ead` and OsEmu `288e4c6`. The later runner uses Silicon
`a957506` and OsEmu `b6c9a76`. Use the same boot harness for all
four trials. All four reached stage 14 and all 24 checksums matched.

| Runner | Shell seconds | Warm median ms | Throttled periods |
| --- | ---: | ---: | ---: |
| TCG first | 27.478 | 71.766 | 149 |
| Earlier | 322.967 | 1,481.443 | 237 |
| Later | 312.670 | 1,182.513 | 718 |
| TCG last | 21.356 | 72.582 | 26 |

The warm median improved by 1.25×. The later runner still took
16.3–16.5 times as long as TCG for the warm checksums and 11.4–14.6
times as long to reach the shell. The two TCG boots varied more than
the difference between OsEmu boots. One boot per OsEmu build on this
shared host cannot establish a cold-start speedup.

#### Reversing the order on newer default builds

Keep the earlier build above and compare Silicon `0257c6f` with
OsEmu `60cc7db` against it. Use release Omega `67a11e155d7` for both,
without a profile or JIT. Follow the [repeated file procedure](https://github.com/CathedralOS/OsEmu/tree/60cc7db/tools/boot-bench#repeated-file-checksum)
with `--file-dma` for both OsEmu binaries and `--file-tcg` for QEMU
10.0.13. Pin each launch to CPU 4. Boot a fresh guest for each row
in order. All eight guests reached stage 14 and all 48 checksums
matched.

Shell time ends at the first root prompt (stage 2). Exclude the
first checksum, then take the five intervals ending at stages 9–13.
User CPU covers the whole invocation. Throttling counts cover the
shared cgroup, which also ran compiler jobs.

| Run | Runner | Shell s | Five warm intervals in order, ms | Median ms | User CPU s | Throttled periods |
| --- | --- | ---: | --- | ---: | ---: | ---: |
| 1 | TCG | 21.446 | 73.794, 72.689, 109.322, 75.450, 77.280 | 75.450 | 21.270 | 114 |
| 1 | Earlier | 319.808 | 1427.894, 1360.664, 1535.792, 1438.903, 1475.808 | 1438.903 | 327.841 | 1249 |
| 1 | Current | 273.728 | 997.987, 1004.724, 1011.132, 999.205, 1047.650 | 1004.724 | 278.830 | 1797 |
| 1 | TCG | 20.311 | 67.285, 68.978, 66.216, 67.360, 65.296 | 67.285 | 19.770 | 134 |
| 2 | TCG | 21.012 | 83.099, 73.573, 70.606, 67.534, 72.236 | 72.236 | 20.198 | 159 |
| 2 | Current | 346.517 | 2499.919, 1116.713, 1467.430, 1182.786, 1299.847 | 1299.847 | 354.167 | 2548 |
| 2 | Earlier | 370.875 | 1576.483, 1502.491, 1653.916, 1543.961, 1561.052 | 1561.052 | 356.290 | 3247 |
| 2 | TCG | 21.633 | 71.659, 76.600, 74.199, 73.477, 75.052 | 74.199 | 20.757 | 190 |

The warm median improved by 1.43× in the first run and 1.20× in
the second. Relative to the two surrounding TCG medians, the current
build took 13.3–14.9× as long in the first run and 17.5–18.0× in
the second. It reached the prompt sooner than the earlier build in
both orders. Whole-process user CPU differed by only 2.1 seconds
between OsEmu builds in the second run. These runs leave the size
of any boot improvement uncertain.

#### Console replays

Repeat the [N64 comparison](#n64) with the same earlier binary at
Silicon `b6e3ead` and Nostalgia `f2ea5b0`. Compare with Silicon
`93cc79d` and [Nostalgia `107a469`](https://github.com/CathedralOS/Nostalgia/tree/107a469/tools/n64_replay).
Run on CPU 4 with tmpfs, alternating ABBA and BAAB three times each
for 12 launches per build per input. Compare each record byte for
byte against the saved reference, including the final GPRs and RDRAM. Report
median wall and user CPU times in milliseconds, including startup
and output.

| Program | Calls | Earlier wall | Later wall | Earlier user | Later user | Wall speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| LZ77 | 8 | 235 | 96 | 216 | 82 | 2.45× |
| Cube | 64 | 1,582.5 | 173.5 | 1,436.5 | 142.5 | 9.12× |
| N64NICCC | 64 | 1,274 | 155 | 1,151 | 131 | 8.22× |
| Cube | 256 | 5,740.5 | 485 | 5,432 | 445 | 11.84× |
| N64NICCC | 256 | 5,775 | 445.5 | 5,500 | 421.5 | 12.96× |

The short runs above had no concurrent builds or throttled periods.
The longer audits overlapped compilation and saw 15 throttled periods.
An earlier short comparison during other work gave wall medians of
382.5 to 192 ms for LZ77, 1,477 to 163 ms for Cube and 1,251.5 to
153.5 ms for N64NICCC. The LZ77 ratio was 1.99× under that load.
Keep that test at eight calls to measure startup before the final
spin loop.

All 192 timed records and a separate comparison of all seven records
matched. The graphics results include changes to the console's RDP
renderer. They depend on the programs' rendering modes and exclude
host display time. They cannot isolate the VR4300 speedup or predict
a game's frame rate.

### Completing a cached VR4300 byte copy

Repeat the [console replays](#console-replays) with the same Nostalgia
N64 runner on both sides. Compare the Tier 1 loop in Silicon `5eb6233`
with the version that starts grouping at the load and includes the last
untaken branch and delay slot. Compare the seven records byte for byte,
including the 256-call audits. Collect Callgrind instructions separately
from the CPU 4 timings. Each time below is the median in milliseconds
of 12 launches. All 72 timed records matched, with no concurrent builds
or throttled periods.

| Input | Calls | Earlier host instructions | Later host instructions | Wall ms | User ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| LZ77 | 8 | 1,385,119,249 | 1,310,090,780 | 99.5 → 98 | 87 → 82 |
| N64NICCC | 64 | 1,988,379,095 | 1,979,976,435 | 155 → 151 | 138 → 135.5 |
| Cube | 64 | 2,278,381,517 | 2,268,177,559 | 167 → 169 | 146 → 144 |

LZ77 used 5.4% fewer host instructions. The graphics replays used
about 0.4% fewer. Cube wall time rose by 2 ms while its user time fell
by 2 ms. An earlier run with 56 throttled periods measured 153 → 151.5
ms for Cube. The timings do not establish a change in graphics speed.

### Native VR4300 prefixes on LZ77

A private build of Nostalgia `c50705a4` tried one trusted Chi image
before the normal Tier 1 cases. The host compared the current PC,
checked the lifted words, available steps and cache, staged the frame
and called the compiled operation. Refusals resumed in Tier 1 at the
same PC. Use the [slice adapter](../processors/mips/vr4300/README.md)
for these checks. The experiment used Omega `9d2ca9d19f4` for Chi
compilation and a local native call, excluding compile time.

For each image and a control with no selected PC, compare the seven
usual replays including the longer audits. Exclude just the four
added counters between the records and the final state. All 35
comparisons matched. The following Callgrind totals cover the entire
eight-call LZ77 replay, including the instrumentation. Each row used
one image at the sign-extended address shown.

| PC | Slice | Visits | Retired slices | Guest instructions in native code | Host instructions |
| --- | --- | ---: | ---: | ---: | ---: |
| Default runner | Existing Tier 1 | — | — | 0 | 1,310,091,120 |
| Control | Probe only | — | — | 0 | 1,432,007,349 |
| 80001090 | Byte copy and branch | 1,091,685 | 944,631 | 5,667,786 | 2,140,831,158 |
| 8000106c | Straight load and arithmetic | 64,131 | 59,186 | 295,930 | 1,434,943,114 |
| 80001054 | Load and branch | 86,612 | 80,104 | 240,312 | 1,438,856,733 |
| 80001094 | Store and branch | 151,081 | 4,178 | 20,890 | 1,477,482,438 |

Even the straight prefix cost about 2.9 million more host instructions
than the probe alone. The byte copy displaced a specialized loop that
can complete several iterations together. Keep the default runner
unchanged. A candidate for promotion here needs to amortize the entry
checks and frame traffic across more work.

### Consecutive VR4300 floating-point instructions

Use the default N64 replay runner from Nostalgia `c50705a4` on
Linux x86-64. Compare Silicon `41ab6ba` with `211c231` on release
Omega `67a11e155d7`. The latter shares checks for ADD.S, SUB.S and
MUL.S, then lets the lifter retire consecutive COP1 operations
without returning to general dispatch between them. Both builds
matched all seven reference records, including the 256-call audits.

| Replay | Calls | Earlier host instructions | Later host instructions |
| --- | ---: | ---: | ---: |
| LZ77 | 8 | 1,310,091,120 | 1,309,570,378 |
| N64NICCC | 64 | 1,979,976,435 | 1,979,132,810 |
| Cube | 64 | 2,268,177,559 | 2,244,743,289 |

A private build with just the shared arithmetic checks took
2,259,371,340 instructions on Cube. The full change saved 1.03%
on Cube and less than 0.05% on the other inputs. The default runner
uses no native Chi probe.

The arithmetic check compared destination bits, FCR31 and trap
status on 6,291,456 operations against the previous implementation.
The input pairs included both signs of zero, subnormals, infinities,
cancellation and adjacent values. The lifted test stops inside a
sequence and checks that a divide fault retries once at the right PC.

For longer replays on CPU 2, compare 12 launches per input
and build in alternating ABBA and BAAB order. All 72 outputs matched.
An earlier run with 352 throttled periods measured median wall times
of 409 → 422.5 ms for LZ77, 972 → 935.5 ms for N64NICCC and
987 → 969 ms for Cube. The table uses a second run with fewer
competing jobs and no throttled periods.

| Replay | Calls | Earlier wall ms | Later wall ms | Earlier user ms | Later user ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| LZ77 | 64 | 379 | 360.5 | 342.5 | 331.5 |
| N64NICCC | 256 | 955 | 917 | 864 | 861.5 |
| Cube | 256 | 952 | 976.5 | 911.5 | 910 |

All user time medians fell slightly. LZ77 and Cube changed direction
between runs on wall time. Callgrind counted fewer host instructions
on Cube. The timings leave its elapsed speed uncertain.

### Accumulating page permission failures

Repeat the Alpine replays above with the later default build from
the cumulative comparison and the walker that accumulates permission
mismatches. Use Omega `67a11e155d7`, Silicon `096e2fd` with the
walker change and OsEmu `c1f0039`. Only the page walker changed in
the x86 runtime. Callgrind counts include checkpoint restore.

| Replay | Original host instructions | Accumulated permissions |
| --- | ---: | ---: |
| Before modules, 20,000,003 steps | 7,162,591,183 | 7,119,306,483 |
| Services, 20,000,003 steps | 8,775,784,779 | 8,724,576,427 |
| File, 90,000,007 steps | 10,535,492,973 | 10,453,532,248 |
| Decompression, 5,000,000 steps | 1,570,036,235 | 1,570,036,235 |

The 64-bit walker itself fell from 341,768,721 to 291,115,422 host
instructions on services and from 545,609,566 to 464,564,236 on file.
Both saves and resumes matched for all six checkpoints. A separate
comparison of 1,048,576 walks matched the translation, faults,
page-table effects and timing.

The first 256 timed runs saw 4,193 throttled periods. Repeat on CPU 1
with less contention, four ABBA BAAB cycles per workload. These 128
runs saw 51 throttled periods. Median wall / user CPU milliseconds
include restore. The file timing uses a shorter interval than the
instruction count.

| Replay | Original | Accumulated permissions |
| --- | ---: | ---: |
| Before modules, 20,000,003 steps | 1,233 / 984.5 | 1,092.5 / 929 |
| Modules, 20,000,003 steps | 1,797 / 1,517 | 1,786 / 1,506.5 |
| Services, 20,000,003 steps | 1,912 / 1,502 | 1,841.5 / 1,520.5 |
| File, 50,000,007 steps | 1,333.5 / 1,068 | 1,330 / 1,070 |

Whole-replay instruction savings stayed below one percent. User CPU
times moved in both directions, so a wall-time speedup remains
unconfirmed.

### Branches with an integer delay slot

Repeat the [console replays](#console-replays) with Nostalgia
`1ff8d1e1`, Omega `67a11e155d7` and the VR4300 core at Silicon
`e0f731e`. This includes the KSEG0 data watch fix. The CPU code
matches `74e121e`. Compare two ways to run the
instructions at a conditional branch.

First, try a [mixed result](../tools/chi-provider/delay.omg)
with a single register and a branch decision. A private replay
runner loaded one trusted Chi image compiled by Omega `5d17b5137d5`
before executing the guest. The runner checked the PC inside the
Tier 1 block loop, checked the live words and remaining grant, staged
the operands and invoked native code directly. A refusal continued
in Tier 1 at the same instruction. This measures a direct native
call, excluding compilation and provider dispatch. Use a separate
probe control with no matching PC to measure the instrumentation.

Each mode matched seven reference outputs, including the long state
audits, after removing the four added counters. Count host instructions
with Callgrind. For time, interleave 12 runs of each of the four modes
per replay on CPU 2. These 96 runs saw no throttled periods. PCs below
are sign extended. Times are medians in milliseconds.

| Replay | Mode | Accepted / visits | Guest instructions in native code | Host instructions | Wall / user CPU |
| --- | --- | ---: | ---: | ---: | ---: |
| LZ77, 8 calls | Default | — | 0 | 1,314,516,624 | 192.5 / 164.5 |
| | Probe | — | 0 | 1,425,800,772 | 210.5 / 187.5 |
| | 80001044 | 97,053 / 97,481 | 194,106 | 1,451,214,540 | 223 / 196 |
| | 800010a0 | 142,606 / 212,135 | 285,212 | 1,496,302,117 | 234 / 202.5 |
| N64NICCC, 64 calls | Default | — | 0 | 1,984,995,024 | 302.5 / 257 |
| | Probe | — | 0 | 2,076,609,792 | 316 / 293.5 |
| | 80001e74 | 8,659 / 8,752 | 25,977 | 2,078,764,380 | 314 / 281 |
| | 80001e50 | 8,662 / 8,729 | 25,986 | 2,078,736,729 | 317.5 / 287 |

Even the first LZ77 branch, with 99.6% acceptance, cost an extra
25.4 million host instructions over the probe. Leave these short
branches in Tier 1.

Second, handle AND, XOR and SRL directly in Tier 1 after resolving
the branch. Separate the frequent ADDU and OR cases so neither
needs the immediate selection or the other operation's writeback.
Keep the same fallback and completion paths. The seven reference
outputs matched again.

| Replay | Calls | Original host instructions | Direct delay slots | Reduction |
| --- | ---: | ---: | ---: | ---: |
| LZ77 | 8 | 1,314,516,624 | 1,284,112,790 | 2.31% |
| N64NICCC | 64 | 1,984,995,024 | 1,971,503,081 | 0.68% |
| Cube | 64 | 2,249,068,540 | 2,243,891,898 | 0.23% |

Time the longer replays on CPU 2 with six ABBA BAAB cycles per
workload. These 144 runs saw no throttled periods. The direct
layout ran only in the private build.

| Replay | Original wall / user CPU ms | Direct wall / user CPU ms |
| --- | ---: | ---: |
| LZ77, 64 calls | 398.5 / 369.5 | 399 / 370 |
| N64NICCC, 256 calls | 952 / 901 | 958.5 / 887.5 |
| Cube, 256 calls | 947.5 / 898 | 979 / 902 |

Only N64NICCC used less CPU time, and none of the wall medians
fell. Keep the original Tier 1 layout. Compare times only within
each experiment. CPU time on this host varied substantially between
benchmark sessions.

### A short native x86 branch during Alpine decompression

Repeat the [Alpine replays](#alpine) with OsEmu `c1f0039`, Silicon
`2a8015b` and Omega `67a11e155d7`. Use the unmodified page walker
benchmark build above as the default. A private host build linked
the trusted native entry from the [mixed ADD, CMP and JNE test](../tools/chi-provider/README.md#cost-of-retiring-a-short-x86-block)
as an ELF dependency. Omega `5d17b5137d5` compiled the Chi image
before the run. Only the host selects the entry. The guest supplies
two scalar operands. The host applies the arithmetic flags and
uses the branch decision to choose between the two checked PCs.

Use the generated span hook on the current executable page. Match
the nine live bytes, check the backward destination and require
three available steps. Inside an existing reservation, charge the
retired count to that reservation. Otherwise require two additional
clocks before writeback. Count successful spans separately with
`--profile`. Compare against a build that selects an absent address
space and a variant that shares the first instruction fetch with
the fallback in the quiet loop.

All three private builds matched the six default checkpoints, their
million-step resumes and their diagnostic logs byte for byte.

Each active build retired 873,956 spans, covering 2,621,868 of
50,000,007 guest steps (5.24%). Callgrind counted 78,165 direct
calls in the first five million steps, at 208 host instructions per
call inside the shared object. Include restore and the dynamic
loader in the totals. Use `host_cost --dynamic` to separate shared
objects from the main executable.

| Build | Total host instructions | Inside run_quiet | Inside the native entry |
| --- | ---: | ---: | ---: |
| Default | 1,570,036,235 | 504,728,248 | 0 |
| No match | 1,744,677,887 | 678,762,488 | 0 |
| Mixed entry | 1,737,838,310 | 658,481,184 | 16,258,320 |
| Shared fetch | 1,736,776,237 | 657,415,975 | 16,258,320 |

Interleave 12 runs per build and workload on CPU 3. The 96 runs
had no throttled periods. Times are median wall / user CPU ms.
The timed decompression interval is longer than the Callgrind one.

| Replay | Default | No match | Mixed entry | Shared fetch |
| --- | ---: | ---: | ---: | ---: |
| Decompression, 50,000,007 steps | 777.5 / 690.5 | 901.5 / 834 | 937 / 839 | 932.5 / 841.5 |
| Services, 20,000,003 steps | 1,593 / 1,380.5 | 1,608.5 / 1,421 | 1,613.5 / 1,394 | 1,643.5 / 1,465 |

Selecting the native entry saved 6.84 million instructions relative
to the no-match build. Checking for spans and handling their variable
step counts added about 175 million instructions before a single
match. A positive result for an isolated block does not justify
enabling it across the emulator.

### Running the table recurrence in a standalone Chi provider

Use the [Alpine table replay](#alpine-table-reads) at 90,000,007
steps, including startup and checkpoint restore. The control already
batches the loop in [guarded.omg](../processors/x86/windows/guarded.omg).
Use private builds from Silicon `2a8015b`, OsEmu `c1f0039` and Omega
`1eae9b3c090` on Linux x86-64. Build the provider once with the
[standalone example](../tools/chi-translate/README.md#a-native-table-loop)
and include the trusted ELF and description in the executable.
Verify and install at startup in both cases. Exclude offline compilation.

For the experiment, pass the verified entry down the resumed read
trace path. At the existing call to `fold_table`, supply the first
`byte_count` bytes, the 1,028-byte table and the previous accumulator.
Use the returned low word and key only when the result fits 40 bits.
Otherwise run the existing worker. Withhold the entry in the control.
Keep all code, page, clock and exit checks in the emulator. Leave the
first back edge on the original path.

In a separate profiled run, 92,982 calls covered 66,146,927 guest
steps (73.5%). Sampling clips the grants. In Callgrind without
sampling the native entry ran 93,141 times. All six checkpoints,
their 1,000,003-step resumes and diagnostic logs matched the ordinary
runner with the provider enabled and disabled.

| Host instructions | Control | Provider |
| --- | ---: | ---: |
| Guarded lookup, exclusive | 141,417,098 | 35,500,517 |
| Installed code, exclusive | 0 | 504,718,671 |
| Entire replay | 11,165,243,023 | 11,564,185,478 |

The provider increased the total by 3.57%. Its loop reads four
separate bytes and reconstructs each word. On this build the native
loop body took 83 host instructions per input byte, with 6,013,617
iterations. The control uses a little-endian word load. The remaining
work includes 2.06 billion instructions in cached dispatch alone.

Alternate ABBA and BAAB three times on CPU 4 for 12 runs per
configuration per trial. Compare terminal output and diagnostics
on every pair. The first trial had 140 throttled periods. The
second had none. Both shared the host with compiler jobs.

| Trial | Control wall / user ms | Provider wall / user ms |
| --- | ---: | ---: |
| First | 1,739 / 1,526.5 | 1,780.5 / 1,536.5 |
| Second | 1,814 / 1,546.5 | 1,699.5 / 1,471.5 |

The medians changed direction. There is no consistent speedup here.
The standalone example exercises the translation without changing
the emulator defaults.

### Standalone native calls during Alpine decompression

Use the same private revisions and verified startup installation as
the table replay. Replace the operation with the ADD, CMP and JNE
from [the earlier branch trial](#a-short-native-x86-branch-during-alpine-decompression).
Try it only in reserved RAM intervals. Share the first eight fetched
bytes with normal dispatch and check the ninth using a second peek.
Use an entry compiled at a fixed base and translate the two permitted
successors back to guest addresses.

- For the scalar entry, increment RCX in the host and send its new
  value, R8 and zero to the native CMP and JNE.
- For the frame entry, send both original registers and execute all
  three instructions in the provider. Check the completion token,
  arithmetic flags and successor before publishing RCX, flags and RIP.

These probes use fixed register slots and the enclosing emulator's
guards. They measure the call and transfer with those checks. They
predate the [general frame adapter](../tools/chi-provider/README.md#running-a-standalone-native-frame).
Each control installs the same entry as its paired probe and withholds
it from dispatch. Neither timed case includes compilation.

All six checkpoint pairs and diagnostic logs matched the ordinary
runner with each entry enabled and disabled. In separate profiled
runs each entry executed 866,761 times for 2,600,283 of 50,000,007
steps. Count host instructions over the first five million steps.
For timing use 50,000,007 steps and alternate ABBA and BAAB three
times on CPU 4. Include startup and checkpoint restore.

| Entry | Control instructions | Active instructions | Control wall / user ms | Active wall / user ms | Throttled periods |
| --- | ---: | ---: | ---: | ---: | ---: |
| Scalar | 1,726,943,834 | 1,705,703,887 | 799 / 719 | 855 / 745 | 0 |
| Frame | 1,725,062,212 | 1,759,921,746 | 800.5 / 720 | 887.5 / 762 | 2 |

The scalar entry saved 1.23% of the instructions but both entries
lost elapsed time in this run. For such a short region, even fixed
slots provide little room for extra guard and transfer work.

### Supplying two register inputs to a native VR4300 branch

Return to [the integer delay slots](#branches-with-an-integer-delay-slot).
Use Nostalgia `1ff8d1e1`, Silicon `2a8015b` and Omega `1eae9b3c090`
for the private replay host and the standalone compiler. Install one
trusted provider at startup and call it through `invoke_u64_3`. Exclude
compilation from replay time. Use a control in each binary that installs
the same image but never matches the entry PC.

Try three ways to handle the same two inputs. All three check the
entry PC and first operation before trying a native call.

1. Pack the input mask into six slots on each call and pass the first
   three values. Use the regular block matcher.
2. Check the mask and save two register indices at installation. Read
   those two GPRs directly and pass zero in the third slot. Keep the
   regular block matcher.
3. Use the saved indices and compare the remaining one or two operations
   directly, checking image identity and block bounds.

Each host matched all seven ordinary replay records in each of four
modes after removing the four diagnostic counters. The counter records
agreed with the previous private runner. LZ77 accepted 142,606 of
146,800 probes at `800010a0` for 285,212 guest instructions. N64NICCC
accepted 8,659 of 8,729 at `80001e74` and 8,662 of 8,729 at `80001e50`
for 25,977 and 25,986 instructions. The probe runs only after the
initial operation check, so the denominator differs from the earlier
PC-only trial.

Count host instructions over eight LZ77 calls and 64 N64NICCC calls.
Compare each active count with the control in its own row. The
three hosts differ in generated code even on the control path.

| Input handling | LZ77 control | 800010a0 | N64NICCC control | 80001e74 | 80001e50 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pack at call | 1,455,297,748 | 1,483,458,170 | 2,147,793,930 | 2,148,626,636 | 2,148,654,283 |
| Save indices | 1,541,513,369 | 1,557,558,693 | 2,218,289,354 | 2,218,281,577 | 2,218,306,238 |
| Save indices and compare directly | 1,482,748,435 | 1,487,727,037 | 2,168,629,787 | 2,168,012,758 | 2,168,031,334 |

For each PC separately, alternate ABBA and BAAB three times on CPU 4.
Compare all 216 records including counters. Report median wall and
user CPU milliseconds over 12 launches per configuration. The three
rows saw one, zero and two throttled periods, respectively.

| Input handling | LZ77 control → active | N64NICCC 80001e74 control → active | N64NICCC 80001e50 control → active |
| --- | ---: | ---: | ---: |
| Pack at call | 104.5 / 91.5 → 109 / 95 | 163.5 / 142.5 → 160 / 141.5 | 162.5 / 148.5 → 169 / 143 |
| Save indices | 116 / 98.5 → 118.5 / 103.5 | 169 / 145.5 → 165.5 / 152 | 200.5 / 183 → 170.5 / 152.5 |
| Save indices and compare directly | 117.5 / 94 → 109.5 / 93.5 | 177.5 / 155.5 → 163.5 / 147 | 172 / 155 → 183.5 / 163.5 |

The incremental cost on LZ77 fell from 1.94% to 1.04% to 0.34% of
each control. The last two hosts still executed more total instructions
than the first on LZ77. On N64NICCC the largest saving was below
0.03%. Timings varied more than those changes. Leave the short branches
in Tier 1.

### Compiling at replay startup

Use Omega `b1ab54eb47a` on Linux x86-64 and the same private replay
inputs as the [two-register trial](#supplying-two-register-inputs-to-a-native-vr4300-branch)
and [table trial](#running-the-table-recurrence-in-a-standalone-chi-provider).
Link one replay executable per emulator to `libomega_compiler.so`.
Build the library twice from that checkout with
`cargo build --offline --release -p omega-compiler-cabi`. For the
first build set `CARGO_PROFILE_RELEASE_OPT_LEVEL=0`,
`CARGO_PROFILE_RELEASE_CODEGEN_UNITS=64` and `CARGO_PROFILE_RELEASE_LTO=off`.
For the second use the stock release profile. Select the library
through `LD_LIBRARY_PATH` and check the resolution with `ldd`.

#### VR4300 compilation and installation

In the private Nostalgia replay use the
[native delay adapter](../tools/chi-provider/native/delay.omg) from
Silicon `b8d7984` with the same three candidate intervals. For the
saved mode read the trusted ELF and description from the two-register
trial. For the dynamic mode open a compiler session, lower the complete
branch with `encode_native_branch` and pass the result to
[prepare](../tools/chi-provider/compile.omg). In both modes install,
resolve, run and close one placement per launch.

For each compiler build, compare all seven replay records in each
of four configurations (control and three candidates) with both
sources of code. All 56 records matched the unmodified guest results
and all counters matched the earlier trial. The active entries ran
142,606, 8,659 and 8,662 times respectively in the timed workloads.

On CPU 4 interleave saved and dynamic launches with their controls
in both orders. For each workload repeat the 16-launch sequence
`ABCD DCBA CDAB BADC` three times. A and B disable calls, C and D
enable calls. A and C use saved images. In the dynamic control the
compiler always lowers the LZ77 branch. Compare C with D to hold
the active kernel fixed. Check every output and report medians in
milliseconds for 12 launches per mode. The first set had 327
throttled periods, the second 35.

| Workload and entry | Compiler | Saved wall / user | Dynamic wall / user | Extra user ms |
| --- | --- | ---: | ---: | ---: |
| LZ77, 8 calls, 800010a0 | Level 0 | 124 / 99 | 397 / 338 | 239 |
| N64NICCC, 64 calls, 80001e74 | Level 0 | 185.5 / 159 | 493 / 413 | 254 |
| N64NICCC, 64 calls, 80001e50 | Level 0 | 178 / 144 | 492 / 422 | 278 |
| LZ77, 8 calls, 800010a0 | Release | 113 / 96 | 209 / 154.5 | 58.5 |
| N64NICCC, 64 calls, 80001e74 | Release | 165 / 142.5 | 253.5 / 204 | 61.5 |
| N64NICCC, 64 calls, 80001e50 | Release | 174 / 147.5 | 246.5 / 205 | 57.5 |

The difference includes session setup and lowering and replaces two
file reads. It measures a fresh process with one compilation. It
cannot estimate the cost of another block in an open session.

#### x86-64 table replay

In the private OsEmu reset host, after restoring the checkpoint,
lower the [table loop](../tools/chi-translate/lookup.omg) and compile
it in memory. Confirm the description, install and resolve the entry
before resuming. Withhold the entry from the loop in the control.
Both sides pay for compilation. Keep the same fallback and
`--steps=90000007` as in the earlier table trial.

The profile with calls enabled matched the saved-image profile,
including all 92,982 calls and 66,146,927 covered steps. With either
library all six checkpoints, their 1,000,003-step resumes and logs
matched the ordinary runner with calls enabled and disabled.

Alternate ABBA and BAAB three times on CPU 4, checking serial output
and diagnostics for every pair. Include compilation, checkpoint
restore and startup. Report medians of 12 launches in milliseconds.

| Compiler | Disabled wall / user | Enabled wall / user | Throttled periods |
| --- | ---: | ---: | ---: |
| Level 0 | 2,371 / 1,830 | 2,548.5 / 1,850.5 | 497 |
| Release | 1,680.5 / 1,447.5 | 1,708 / 1,438.5 | 0 |

The release trial saved nine milliseconds of median user CPU time
but took 27.5 milliseconds longer in elapsed time. There is still
no consistent speedup from calling this provider.

### Reading adjacent fields during Alpine decompression

Use the release compiler and private OsEmu harness from the startup
trial above with the Chi translator from Silicon `c1b604c`. Compile a
nine-instruction block at startup. The block extracts three
[adjacent fields](../tools/chi-translate/README.md#adjacent-x86-fields),
shifts a register by CL, subtracts a count, zero extends two values,
tests a register and branches. It occurs twice with different branch
displacements. Validate all 29 code bytes, the clock reservation and
one ordinary RAM sample before calling the provider. Guard both
permitted successors and apply the displacement for the current site.
Keep the addresses, guest bytes and checkpoints local.

Start at the earlier decompression checkpoint and again 930,000,003
steps later. Profile 50,000,007 steps separately. On the earlier
cut the provider handled 864,688 calls and 7,782,192 steps. On the
later cut it handled 339,350 calls and 3,054,150 steps. In the
control, compile and install the same entry but withhold it from
dispatch. In a third build, use the same guards and perform the
register operations in the host. The first provider reads the RAM
sample from the frame once per field.

Time 120,000,003 steps from each checkpoint. Balance all three paths
on CPU 4, with 12 launches each. Include startup, compilation and
restore. These are median wall and user CPU milliseconds. No periods
were throttled.

| Cut | Control | Native frame | Direct host operations |
| --- | ---: | ---: | ---: |
| Early | 2,110 / 1,879 | 2,307.5 / 2,040.5 | 2,131 / 1,868 |
| Later | 4,367 / 4,064.5 | 4,429 / 4,100 | 4,313 / 4,054.5 |

Now share the sample expression across the three fields. Count
instructions with Callgrind over the first five million early steps.
Divide the exclusive counts in the three installed machines by the
89,987 provider invocations. Each reader call costs 79 instructions
and each writer call costs 86.

| Sample expression | Entry | Reader | Writer | Total per invocation |
| --- | ---: | ---: | ---: | ---: |
| Per field | 161 | 395 | 688 | 1,244 |
| Shared | 155 | 237 | 688 | 1,080 |

The installed code used 13.2% fewer instructions. Total process
instructions **including compilation** rose from 2,782,706,832 to
2,828,075,418 on this short replay. The measurement includes the
compiler's work to assign a local to the shared sample.

For a longer comparison run 100,000,003 early steps per launch,
including compilation and restore. Alternate ABBA and BAAB three
times on CPU 4, with 12 launches per version and no throttled periods.
Median wall time fell from 1,820 to 1,771 ms and user CPU time fell
from 1,654 to 1,622.5 ms. Both versions called the installed entry.
This comparison isolates sharing the sample. It does not establish a
gain over ordinary dispatch.

Compare saves, logs and 1,000,003-step resumes with the ordinary
OsEmu runner at `04c38a0`. Both providers and the direct host path
matched at all seven cuts, including both decompression checkpoints.
The emulator defaults are unchanged.

### Passing the same fields in a word array

Use the same nine-instruction guest projection, compiler, guards and
private replay host as above. Select `guest::encode` and bind the
[fixed word frame](../tools/chi-provider/README.md#installing-a-fixed-word-frame).
Stage the same three inputs and one RAM operand in fixed slots. Count
the instructions in the installed image, including its entry wrapper.
The sample uses the emulator's own validation and retirement. It
does not measure the overhead of a general slot lookup.

| Five million early steps | Byte frame | Word frame |
| --- | ---: | ---: |
| Calls | 89,987 | 89,987 |
| Installed instructions | 98,445,778 | 9,502,024 |
| Mean per call | 1,094 | 105.59 |
| Whole process with compilation | 2,828,075,418 | 2,442,653,022 |

The byte count includes the 14 instructions per call in the outer
wrapper omitted from the three-machine breakdown above. Saves,
logs and resumes still matched on all seven cuts. The profiled early
run still counted 864,688 calls in 50,000,007 steps.

Time 100,000,003 steps including restore and compilation. Run the
byte entry, the word entry and a control that compiles the word entry
and withholds it from dispatch. Use 12 launches per case on CPU 4.
Check output and logs on every launch. Medians are wall / user CPU
milliseconds. The throttle count applies to the entire trial.

| Trial and cut | Byte | Word | Withheld | Throttled periods |
| --- | ---: | ---: | ---: | ---: |
| First, early | 1,900 / 1,726 | 1,748 / 1,596.5 | 1,794.5 / 1,623 | 85 |
| Second, early | 1,951.5 / 1,777 | 1,796 / 1,607 | 1,778 / 1,595 | 175 |
| Second, later | 4,094 / 3,772 | 4,075 / 3,742 | 3,937 / 3,667.5 | 175 |

Removing byte transfers helped the installed code. The difference
against withholding the call changed sign on the early replay. The
later replay also spent longer in the active configuration. Keep the
entry opt-in while investigating larger regions.

### Chaining a comparison, refill and dependent reads

Extend the private Alpine field probe above back to the comparison
that chooses whether to refill its input. Bind all 77 bytes and
reserve 24 instructions. Use the [comparison guard](../tools/chi-translate/README.md#comparing-before-a-conditional-exit)
and select either three or four word frames. Both paths compute an
indexed address from a stack read before the final field extraction.
The longer path also reads two input bytes. Validate translated
ordinary RAM for each read, use private register slots and publish only
after checking the final edge. Preserve the ordinary path on any miss.

The private host uses fixed input and output slots and shares the
entry across two checked sites with different displacements. It
compiles four distinct modules in one session. The public `jump`
and `fall` selectors emitted the same modules byte for byte when
given the earlier capture. Only the longer path invokes the refill
module. This experiment measures the four installed providers with
a dedicated caller. It excludes general profile selection costs.

Compare three configurations on 100,000,003 steps per launch. One
computes the prefix in the host and calls only the final nine-step
provider. Another uses installed code for all 14 or 24 instructions.
The last compiles all four entries and withholds them from dispatch.
Restore and compilation are timed in each case. The first configuration
only pays to compile one module. Use 12 launches per case and cut,
balanced on CPU 4. There were 49 throttled periods across 72 launches.
The table reports wall / user CPU medians in milliseconds.

| Cut | Host prefix | Four compiled parts | Withheld |
| --- | ---: | ---: | ---: |
| Early | 1,398 / 1,269.5 | 1,660 / 1,507 | 1,870 / 1,755 |
| Later | 3,695.5 / 3,403 | 3,944 / 3,668.5 | 3,969.5 / 3,657 |

In a separate profiled run from the early cut, 860,708 region entries
covered 17,252,712 of 50,000,007 steps (34.5%). Only 7,746,372 ran
inside installed code with a host prefix. All 17,252,712 ran there
with four compiled parts. Each variant matched the ordinary runner
on seven saves, diagnostic logs and 1,000,003-step resumes. The early
gain over withholding calls did not persist on the later cut. The
cost of compiling the extra entries matters on short replays.

### Sharing a placement across four x86-64 entries

Use the two cuts and 77-byte capture from the previous comparison.
Compile the same four intervals in one [word-frame group](../tools/chi-translate/group.omg).
The caller still invokes three or four entries depending on the
refill decision. Keep the guest-specific caller private. All seven
checkpoint files, diagnostics and 1,000,003-step resumes matched
the ordinary runner, including after switching to the reusable
[installation helper](../tools/chi-provider/native/installation.omg).

With the shared release compiler at Omega `b1ab54eb47a`, a file and
mapping trace over 50,000,007 early steps showed one load of
`libomega_compiler.so` in each process. Image staging files and
provider installations each fell from four to one. See the
[linkage checks](../tools/chi-provider/native/README.md#check-compiler-linkage-separately-from-provider-installation).
Exclude tracing from timing. Report median wall / user CPU milliseconds
from interleaved launches on this shared host.

| Work per process | Separate | Grouped | Grouped, calls disabled |
| --- | ---: | ---: | ---: |
| Compile only, first run | 409 / 380 | 391.5 / 357 | |
| Compile only, repeat | 385 / 348 | 353.5 / 321.5 | |
| Early restore and one step | 571.5 / 478.5 | 516 / 440.5 | |
| Early 100,000,003 steps | 2,257 / 1,985.5 | 2,274 / 2,016 | 2,664.5 / 2,353.5 |
| Later 100,000,003 steps | 4,307.5 / 4,057 | 4,275 / 4,002.5 | 4,092 / 3,789.5 |

Use one compiler session per process. The first two rows include
startup, projection and compilation without installation, with 24
launches per configuration on CPU 4. The cgroup recorded ten and
zero throttled periods respectively. For the one-step comparison use
12 launches per configuration on CPU 0, with one throttled period.
For the last two rows include startup, restore, compilation and
installation with 12 launches per configuration and cut on CPU 4.
There were six throttled periods across these 72 launches.

The smaller setup cost did not produce a consistent change across
long replays. Enabling calls helped on the early cut and cost time
on the later cut. Keep the path opt-in.

### Extending the x86 group through a loop back edge

Use the two Alpine cuts above, the same shared release compiler and
the [group encoder](../tools/chi-translate/group.omg). Check the
77-byte interval with one bounded view. For the six-entry image add
two guards comparing a pointer with a limit read from the stack. For
seven, include the preceding byte store. Check its translation, rule
out aliases with the code and stack pages, then write only after the
two branches succeed. Continue straight into the original group when
the remaining grant and page allow it. For eight, also compile the
[indexed word copy](../processors/x86-translate/README.md#compiling-straight-line-spans).

These are private callers with known projections and live byte
checks. They measure dispatch into installed code with a specialized
caller. The [general series adapter](../tools/chi-translate/native/series_check.omg)
has separate tests. Keep captures, PCs and board-specific guards out
of the library. All four configurations matched the ordinary runner
on the seven checkpoints, diagnostics and 1,000,003-step resumes.

Count instructions retired through installed code in a separate
50,000,007-step profiling run. For host work use Callgrind on five
million early steps from a fresh process. Report the inclusive cost
of `omega_compiler_compile_chi_to_provider` with
`callgrind_annotate --inclusive=yes`. Each run made one compilation
call. The session opener cost 2,400 host instructions. Restore cost
693,940,530. The total column includes both and the compilation.

| Entries | Early steps | Later steps | Compile call, host instructions | Total host instructions |
| ---: | ---: | ---: | ---: | ---: |
| 4 | 17,252,712 | 5,804,718 | 2,068,810,600 | 3,646,883,571 |
| 6 | 21,377,224 | 7,589,326 | 2,682,527,285 | 4,260,235,014 |
| 7 | 21,981,840 | 7,847,110 | 2,687,208,761 | 4,232,983,900 |
| 8 | 26,313,235 | 8,932,745 | 3,147,932,983 | 4,688,923,432 |

Use CPU 4 and interleave 100,000,003-step processes. Report median
wall / user CPU milliseconds including compilation and restore.
Withholding entry points still pays for all seven exports.

| Cut | 4 | 6 | 7 | 7 withheld |
| --- | ---: | ---: | ---: | ---: |
| Early | 1,560.5 / 1,444.5 | 1,831.5 / 1,672 | 1,737.5 / 1,586.5 | 2,012 / 1,829 |
| Later | 3,782.5 / 3,473 | 3,873 / 3,634.5 | 3,918.5 / 3,654.5 | 3,893 / 3,666 |

Use eight launches per cell. This repeat had one throttled period.
A first run with 12 launches per cell had 104 throttled periods.
The four-entry group was fastest on both cuts in both runs. In a
separate one-step run on CPU 4 with 12 launches per cell and no
throttling, median wall time rose from 552.5 ms for four entries to
675.5 ms for seven. The early savings from chaining two groups did
not cover setup. Coverage alone would have ranked the groups poorly.

In a separate eight-launch comparison of four, seven and eight
entries, early wall / user medians were 1,648 / 1,507.5,
1,759.5 / 1,637 and 1,845.5 / 1,701.5 ms. Later medians were
3,690 / 3,472, 3,829.5 / 3,625 and 3,967.5 / 3,777 ms. This run
had 349 throttled periods. The eight-entry case reached 52.6% early
coverage and 17.9% later. Leave all these paths opt-in.

### Rechecking installed x86 entries after the timer change

Use the [eight-entry group](#extending-the-x86-group-through-a-loop-back-edge)
with one reusable staging area per grant. Keep the same guest code,
host entries, live byte checks and Alpine cuts. Change the board's
timer test as in [OsEmu #16](https://github.com/CathedralOS/OsEmu/pull/16).
The LAPIC counter measures divider ticks. Include the current phase
when computing the number of processor clocks before expiry.

Profile 50,000,007 steps separately from timing. In the last row
also try 512, 256 and 128 clocks when a longer reservation fails
with entries available. Recheck every timer on each attempt.

| Reservation | Early installed steps | Later installed steps |
| --- | ---: | ---: |
| Counter as clocks | 26,313,235 | 8,932,745 |
| Divided expiry | 26,313,235 | 11,418,613 |
| Divided expiry and retries | 26,316,475 | 11,508,790 |

The later cut rose from 17.9% to 22.8% on the timer change alone.
Retries added only 90,177 steps there. Both changes matched the
ordinary runner on all seven checkpoints, their 1,000,003-step
resumes and diagnostics.

Build all hosts with Omega `b1ab54eb47a` and use its release
[shared compiler](../tools/chi-provider/native/README.md#check-compiler-linkage-separately-from-provider-installation)
for installed entries. Check the dependency with `readelf -d`.
Withholding entries still compiles and installs the full group.
The ordinary host has no compiler dependency.

On CPU 4 interleave eight launches per cell. Use one early step to
sample startup and restore, then report the two 100,000,003-step
cuts separately. Each cell gives median wall / user CPU milliseconds
for the whole process. The host recorded 31 throttled periods.

| Steps | Counter as clocks | Divided expiry | Divided, entries withheld | Ordinary, divided |
| --- | ---: | ---: | ---: | ---: |
| One | 1,180 / 922.5 | 1,269 / 996 | 1,176 / 956.5 | 256 / 185 |
| Early | 2,450.5 / 2,204.5 | 2,540.5 / 2,267 | 3,083 / 2,753 | 1,801 / 1,663.5 |
| Later | 6,099.5 / 5,734.5 | 5,809.5 / 5,438.5 | 6,378.5 / 5,940 | 4,699.5 / 4,428.5 |

Calling the installed entries saved about half a second of median
user CPU time on either cut compared with withholding them. The
ordinary runner finished first on both. The one-step measurement
includes lowering, compilation, installation and restore for both
installed cases. It cannot isolate the cost of the shared library.

### Installing a saved eight-entry image

Compile the same group twice outside the timed process. Check that
both outputs match byte for byte. In a private runner, embed the
132,272-byte Linux x86-64 ELF image and its 9,571-byte description
from this trusted build. Keep the matching layouts and guest byte
checks. Omit the compiler service from the runner. Both runners
verify the image, install the eight entries together, resolve them
against that placement and retire it after all calls return.

Trace files and mappings over five million early steps. The saved
runner had no dynamic section in `readelf -d`, no compiler load and
no temporary image. The runtime compiler used one shared library
load and one temporary image. Both made the 135,168-byte placement
read-execute. The runtime compilation trace also showed a separate
8 MiB mapping made writable and executable. Keep that distinction
when auditing the host. The saved runner contains **no compiler**.
This experiment removes compilation from the run. It cannot measure
a switch from shared to static compiler linkage.

Repeat the preceding profiles. The installed counts were identical
to those with divided expiry and compilation at startup. The saved
runner also matched the ordinary host on all seven checkpoints,
resumes and diagnostics. For timing,
interleave four processes on CPU 4, eight launches per cell. Withhold
the saved entries only after successful installation. In the repeat,
reverse the order of the workloads and change the order of the four
processes. The first run had 19 throttled periods and the repeat had
10. Report median wall / user CPU milliseconds in each run.

| Run and cut | Ordinary | Compile at startup | Saved | Saved, withheld |
| --- | ---: | ---: | ---: | ---: |
| First, one step | 315 / 221.5 | 1,329.5 / 1,108 | 295 / 226.5 | 323 / 236 |
| First, early | 1,781.5 / 1,597 | 2,288 / 2,087 | 1,531.5 / 1,375 | 2,160.5 / 2,001.5 |
| First, later | 3,844.5 / 3,634.5 | 4,925 / 4,627.5 | 4,048 / 3,831.5 | 4,189.5 / 3,940.5 |
| Repeat, one step | 198.5 / 149 | 745.5 / 632.5 | 201.5 / 157 | 243.5 / 167.5 |
| Repeat, early | 1,239.5 / 1,152.5 | 1,600.5 / 1,439.5 | 1,125.5 / 1,026 | 1,573.5 / 1,469 |
| Repeat, later | 3,165 / 2,985 | 3,950 / 3,605 | 3,186 / 2,986.5 | 3,392.5 / 3,243.5 |

Against the ordinary runner, the saved group reduced early elapsed
time by 14.0% and 9.2%. It took 5.3% and 0.7% longer on the later
cut. The withheld control includes the costs of a different dispatch
loop and probes. It overstates the benefit of replacing the ordinary
runner.

Use Callgrind on five million steps including startup. The ordinary
and saved hosts executed 1,617,639,355 and 1,417,929,114 instructions
early, then 2,702,926,928 and 2,752,087,816 later. Both spent
693,940,530 instructions on early restore and 918,345,000 on later
restore. Keep the specialized runner private and the ordinary path
as the default.

### Dispatching a VR4300 pool after warmup

Use Nostalgia's N64 core at `a774a8be`, Silicon `398692d` or
later and the [pool adapter](../tools/chi-provider/native/cluster.omg).
The private replay uses Omega `b1ab54eb47a` with the shared release
compiler. Run six headless calls, measure the next call's block
activity and collect 32 hot seeds. Emit one cluster of four blocks,
two disjoint clusters of four or one of eight. Exclude the first
cluster's PCs before collecting the second. Install each verified
entry separately. The board owns the shared state buffer, cache
checks, yield bits and slot retirement. Keep the default retirement
policy. Compare with the same four-block compilation but no
registration, yield bits or installed calls.

Time only call eight for the busy LZ77 interval. Each variant
executed 3,000,000 steps. Setup includes selection, emission,
compilation and installation. Use eight interleaved launches per
case on CPU 4. The cgroup saw no throttled periods. Times are
monotonic medians in milliseconds.

| Cluster blocks | Setup | Call eight | Installed instructions | Positive calls | State imports |
| --- | ---: | ---: | ---: | ---: | ---: |
| 4 withheld | 1,366.5 | 12.22 | 0 | 0 | 0 |
| 4 | 1,396.5 | 42.30 | 2,538,741 | 388,848 | 32,044 |
| 4 + 4 | 1,925.5 | 46.34 | 2,749,141 | 483,756 | 42,833 |
| 8 | 1,464.9 | 42.12 | 2,556,600 | 392,165 | 32,366 |

The two-image run covered 91.6% of this interval. It averaged 5.7
guest instructions per positive call. The eight-block image retired
different slots and covered less work. All active cases ran slower
than withholding the entries. Keep pool dispatch opt-in.

Separately replay 256 calls with LZ77, Cube and N64NICCC. The
18 comparisons include a control, four blocks, both eight-block
configurations and two retirement stress runs per workload. After
each positive call the stress runs reset the first cluster’s counter
at the requested local slot, even when the second cluster ran. Only
the default policy contributes to the timings. Compare the first
640 bytes of each 656-byte
record and final GPRs, RDRAM, hidden memory and SRAM against the
unregistered run. All matched. Exclude the two cache counters,
hot list and host timing and dispatch measurements. The busy LZ77
interval alone does not represent coverage over a full replay.

### Continuing within a VR4300 clock grant

Repeat the one- and two-image LZ77 comparison above with four
blocks per image. Use [continuation](../tools/chi-provider/native/continuation.omg)
to try successive installed calls inside one board grant. The
private caller uses the N64 hook's exact PC lookup, valid and
retired masks and minimum block lengths. Update the current slot on
each accepted edge. Return on the first dirty RDRAM page, fault,
budget boundary or unavailable successor.

Each row executes 3,000,000 guest steps on call eight. Count
positive returns to the board's commit helper. Multiple native calls
can share one such return. The number of imports into the state
buffer did not change. The 12 separate 256-call replays matched
the unregistered control on the same checks as above.

| Images | Installed instructions | State imports | Ordinary returns | Chained returns |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 2,538,741 | 32,044 | 388,848 | 51,762 |
| 2 | 2,749,141 | 42,833 | 483,756 | 64,664 |

Use eight interleaved launches per cell on CPU 4 with the shared
release compiler at Omega `b1ab54eb47a`. Report median milliseconds
for call eight, excluding setup. The first run had 76 throttled
periods and the repeat had none. Both used the Linux x86-64 adapter
on top of Silicon `5c1bf3e` and the same N64 core as above.

| Images | Run | Ordinary | Chained |
| ---: | --- | ---: | ---: |
| 1 | First | 42.79 | 41.54 |
| 2 | First | 46.96 | 39.38 |
| 1 | Repeat | 44.10 | 38.99 |
| 2 | Repeat | 45.29 | 40.16 |

The repeat saved about 5 ms either way. Setup still cost 1.32 to
1.96 seconds per process. The unregistered control in the preceding
experiment took 12.22 ms for call eight. Leave chaining opt-in.

### Revisiting a cached VR4300 loop

Repeat the preceding LZ77 test using one four-block image. Compare the
unmodified emitter in Silicon `aeba85b` against the
[ranked emitter](../processors/mips/tiers/README.md#repeating-a-cached-byte-loop)
with the first block eligible for an additional cache-only body. Use
the same shared release compiler, private N64 runner, PC ranking
and CPU 4. Each cell is the median of eight interleaved launches in
milliseconds. Separate setup from the 3,000,000-step interval. The
first run overlapped builds and replay checks and had 220 throttled
periods. The repeat had seven.

| Board calls | Emitter | Positive returns | First setup | First interval | Repeat setup | Repeat interval |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Ordinary | Compact | 388,848 | 1,298 | 39.72 | 1,329 | 42.25 |
| Ordinary | Ranked | 93,048 | 1,636 | 29.08 | 1,653 | 29.70 |
| Chained | Compact | 51,762 | 1,255 | 36.33 | 1,255 | 37.84 |
| Chained | Ranked | 51,762 | 1,715 | 28.70 | 1,651 | 29.39 |

Each configuration retired 2,538,741 guest instructions through
installed code and imported state 32,044 times. Chaining already
groups calls under one grant. The number of positive board returns
therefore stayed constant in the last two rows even though one
installed invocation could now retire multiple iterations.

The 12 separate 256-call replays with one and two images agreed with
the unregistered control on the same architectural and memory checks
as above. A synthetic installed test also crossed a cache line on a
store, retried the iteration, and evicted a dirty line on a load.

Setup still outweighs the savings on this short run. Even excluding
setup, the best interval still trails the 12.22 ms control. Use the
compact emitter by default.

### Grouping counted VR4300 copies

Use the same ranked LZ77 replay on CPU 4 with Silicon `f3769ed` and
Nostalgia `cd48dc79`. The board now visits only changed cache lines
during synchronization. Enable one four-block image in both runs.
Compare the preceding byte loop with the
[counted copy](../processors/mips/tiers/README.md#repeating-a-cached-byte-loop).
The first trip still uses ordinary memory helpers. Later trips can
transfer several bytes within two resident cache words.

Measure setup separately from the eighth 3,000,000-step call, in
milliseconds. Use eight interleaved launches per cell with the shared
release compiler at Omega `b1ab54eb47a`. The first run overlapped a
board build and had 27 throttled periods. The repeat had one.

| Board calls | Loop | First setup | First interval | Repeat setup | Repeat interval |
| --- | --- | ---: | ---: | ---: | ---: |
| Ordinary | Byte | 1,640 | 27.16 | 1,787 | 28.21 |
| Ordinary | Grouped | 2,257 | 22.57 | 2,365 | 25.23 |
| Chained | Byte | 1,682 | 29.11 | 1,638 | 30.20 |
| Chained | Grouped | 2,302 | 23.82 | 2,369 | 23.63 |

The grouped body did less work inside each call. Both versions
retired 2,538,741 installed instructions and imported state 32,044
times. Each made 93,048 positive returns without chaining or 51,762
with chaining. Even the fastest interval still trails the earlier
12.22 ms unregistered control. Keep the compact emitter as the default.

In an earlier comparison with three throttled periods, computing
the group length inline took 4,141 ms of setup and 23.05 ms of
execution. Emitting a separate scalar helper took 2,227 ms and
22.66 ms. Both used the ordinary board calls. The extra setup is
paid once per process in this experiment.

Repeat the 12 extended checks above on the three workloads, using
one and two images with and without chaining. All architectural and
memory checks matched the unregistered control. The ordinary runner
also matched all seven previous replay outputs byte for byte.

### Checking only the counted copy's code page

Repeat the preceding one-image experiment with the fixed Count grants
in Silicon `9751f9b` and Nostalgia `cd48dc79` with the grant changes
from Nostalgia #1082. Compare the global
writeback check with the check for the decoded page. Only the cached
body of a counted copy uses the narrower check. Both variants still
return before a cache refill and leave the bitmap for the board.

Use eight interleaved launches per cell on CPU 4 and the same shared
release compiler at Omega `b1ab54eb47a`. Record median milliseconds for
the eighth call separately from setup. The host recorded 759 throttled
periods in the first set and 406 in the repeat. Treat small timing
differences with caution.

| Board calls | Check | First interval | Repeat interval | Positive returns |
| --- | --- | ---: | ---: | ---: |
| Ordinary | Global | 24.37 | 23.21 | 93,048 |
| Ordinary | Code page | 21.77 | 22.21 | 75,185 |
| Chained | Global | 24.04 | 22.84 | 51,762 |
| Chained | Code page | 22.89 | 22.23 | 35,030 |

Each configuration retired 2,538,741 instructions in installed code
and imported state 32,044 times. Median setup ranged from 2.34 to
2.59 seconds. Keep the default path unchanged.

Use Callgrind on one fresh eight-call process per check with ordinary
board calls. Attribute the installed entry and the compiler by inclusive
call cost. Both runs completed with Valgrind's brk segment warning.

| Host instructions | Global | Code page |
| --- | ---: | ---: |
| Whole process | 17,000,210,446 | 16,977,093,240 |
| One compiler call | 15,548,183,049 | 15,547,555,675 |
| Installed entry | 127,938,840 | 116,066,565 |

The installed entry saved 11.87 million host instructions. Another
10.59 million came from readiness, preparation, invocation, commit and
the board loop. Compiler work still dominates short runs.

The [installed test](../tools/chi-translate/cluster/main.omg) evicts
a dirty line onto page zero or page 64. These pages share the same
bit position in different bitmap words. Verify the board gets both
notifications and only the second case can repeat. All 12 extended
replays matched the unregistered control on architectural checkpoints,
registers and memory. The seven ordinary replay outputs matched byte
for byte.

### Measuring the VR4300 provider without compilation

Use the same four-block LZ77 group and the code page check above.
With Omega `b1ab54eb47a`, build a private host that emits Chi after
the seventh call, then compile it in two fresh processes. For this
test all three outputs matched byte for byte.

| Trusted build output | Bytes |
| --- | ---: |
| Chi | 29,350 |
| ELF image | 132,272 |
| Description | 47,427 |

Embed the three outputs from the same build in another host. Omit
the compiler invocation service. Check that `readelf -d` reports no
dynamic section. Keep the same board, emitter, layout and live guest
guards. Compare the entire new Chi output against the embedded Chi
before passing the image and description to
[install_main](../tools/chi-provider/native/installation.omg).
Both Demo and Cube failed that comparison as expected. The embedded
bytes are trusted host code. Comparing Chi alone cannot authenticate
a provider or establish compatibility with another toolchain.

Interleave eight launches per case on CPU 4. Withholding entries
still emits, compares, verifies and installs the image. Setup starts
after the seventh call and includes selecting blocks. Execution
measures just the remaining calls. The last column includes startup,
the first seven calls and final output. All times are medians in
milliseconds. The host recorded 108 throttled periods.

| Total calls | Provider | Setup | Execution | Process wall / user |
| ---: | --- | ---: | ---: | ---: |
| 8 | Saved, withheld | 3.57 | 11.13 | 92.5 / 74.5 |
| 8 | Saved, ordinary calls | 3.93 | 20.77 | 110 / 88 |
| 8 | Saved, chained | 3.40 | 21.83 | 115.5 / 93.5 |
| 8 | Compiled after warmup, chained | 2,317.74 | 20.00 | 2,439 / 2,218.5 |
| 256 | Saved, withheld | 3.23 | 427.76 | 516.5 / 493.5 |
| 256 | Saved, ordinary calls | 3.39 | 462.10 | 552.5 / 528 |
| 256 | Saved, chained | 3.41 | 452.85 | 540.5 / 520 |

Check all architectural records, GPRs and memory against the
unregistered reference. For the two active 256-call cases, also
compare with the corresponding runtime compilation, including cache
counters and excluding timing fields. All matched. The installed
group retired 2,538,741 steps in the eighth call and 3,240,550 in
the entire 256-call run. Its initial coverage of 84.6% did not last.

| Eight-call host | Whole process instructions | In generated code |
| --- | ---: | ---: |
| Saved, withheld | 1,274,115,273 | 0 |
| Saved, ordinary calls | 1,362,898,703 | 116,066,565 |
| Saved, chained | 1,351,560,271 | 116,066,565 |

Callgrind counts include the first seven calls. Chaining reduced
board dispatches from 75,185 to 35,030 and saved 11.34 million host
instructions. Both active cases imported state 32,044 times. Neither
recovered its execution cost against the withheld case even with
compilation out of the timed process. Keep this path opt-in.

### Reusing Chi values within a counted copy

A repeated reference to a Chi expression can generate the computation
at each use. For example, a minimum operation compares two values and
then reads the winner. In the [counted copy](../processors/mips/tiers/cluster/cache_loop.omg),
bind the available byte counts, gap and budget to locals. Reuse the
destination index, shift, line and updated counts within the group.
Keep the two cache checks and the overlap and budget limits.

Repeat the saved LZ77 test with each version's own trusted Chi and
compiler outputs. With Omega `b1ab54eb47a` the wire grew from 29,350
to 29,811 bytes. The executable ELF segment shrank from 14,752 to
14,496 bytes. Callgrind counted 116,066,565 then 110,791,819
instructions in the installed code with either dispatch strategy.
Both versions retired 2,538,741 guest instructions there.

Interleave 32 fresh launches per cell on CPU 4 and repeat in a
different order. The first run had no throttled periods and the
second had two. Measure the eighth call separately from setup.
The table gives median elapsed milliseconds.

| Board calls | First, original | First, locals | Repeat, original | Repeat, locals |
| --- | ---: | ---: | ---: | ---: |
| Ordinary | 20.63 | 20.15 | 21.34 | 20.45 |
| Chained | 20.14 | 19.47 | 20.90 | 20.71 |

For the whole process, elapsed changes ranged from 2 ms faster to
0.5 ms slower. The unregistered path remains faster on this interval.
After decompression, LZ77 spends most of the 256-call replay on a
jump to itself with a NOP delay slot. Tier 1 already fast-forwards
this loop. The cluster selector skips it deliberately.

### Ranking VR4300 entries in a single cache scan

Build the N64 replay with Omega `b1ab54eb47a` and Silicon `c9a346d`
before and after the change to
[extract_hot_vr4300_tier1_pcs](../processors/mips/vr4300_lifter.omg).
Keep the same board and the same emitter in both builds.

To measure frequent profiling, take the hit delta for each of the
4,096 slots after each call. Use the current hits if the PC changed
or the count decreased. Rank up to 32 distinct aligned KSEG0 PCs
and pass the ordered list to the four-block Chi selector. Restore
the cumulative counters and record the PCs, weights, selected blocks,
hashes, lengths and wire size alongside the usual checkpoints. Emit
Chi but leave the resulting code uncompiled. Check that the profiles,
checkpoints and final machine output match byte for byte over all 256
calls on each input.

On CPU 4, interleave 12 launches of each build per input. All 72
outputs matched, with no throttled periods. Values are median wall /
user CPU milliseconds for the full process.

| Input | Scan per selection | One scan |
| --- | ---: | ---: |
| LZ77 | 548 / 521.5 | 535 / 502.5 |
| Demo | 487.5 / 454.5 | 399 / 378 |
| Cube | 506.5 / 490 | 429.5 / 399.5 |

The ordinary runner extracts its list once at the end. In an
eight-call LZ77 run, Callgrind counted 4,680,410 host instructions
in the repeated search. The single scan, insertion and displacement
used 83,820, 11,686 and 15,434 respectively. Whole-process counts
fell from 1,191,090,400 to 1,186,521,837. All seven ordinary outputs
matched. For ordinary timing, interleave 24 launches of each build
on the same CPU. All 240 outputs matched. There was one throttled
period. The table reports median elapsed milliseconds.

| Input | Calls | Scan per selection | One scan |
| --- | ---: | ---: | ---: |
| LZ77 | 8 | 90.5 | 91 |
| LZ77 | 64 | 202 | 198.5 |
| LZ77 | 256 | 503 | 509 |
| Demo | 256 | 371.5 | 381 |
| Cube | 256 | 373 | 372.5 |

The ordinary results show no consistent speedup. The benefit grows
when the caller takes profiles frequently.

Use these weights to propose candidates. A repeated device poll
can credit both a load and a branch, including visits that yield to
the board. For example, in the eighth Demo call the top entry had
a weight of 401,859 while the whole call retired 166,656 instructions.
Measure retirement directly to report coverage.

### Resuming a cached delay slot between VR4300 grants

Use the ordinary N64 replay with Silicon `c93ba25`, Nostalgia
`1108a53c` and Omega `b1ab54eb47a`. Rebuild with the change to
[the Tier 1 burst](../processors/mips/vr4300_lifter.omg), keeping
the board, clock and 256-instruction grants fixed. Neither build
uses the Chi compiler at runtime.

A grant can stop after the branch of a self jump with a NOP delay
slot. Even when the loop is already lifted, this leaves one pending
instruction at the next entry. The ordinary board path previously
stepped that NOP on the bus and retried the block. Look for time in
`slow_bus_step` as well as in the block loop. Charge the same hit
and execution counters when the pending NOP and the next cached
block can finish the grant together.

Compare the seven replay outputs byte for byte, including the
register and RAM dumps. The 256-call runs also compare the hidden
memory and save RAM. Use Callgrind on separate 256-call launches.

| Replay | Host instructions before / after | Elapsed ms before / after | User ms before / after |
| --- | ---: | ---: | ---: |
| LZ77, 8 calls | — | 86.5 / 87 | 68.5 / 70 |
| LZ77, 64 calls | — | 171.5 / 115 | 154 / 100 |
| LZ77, 256 calls | 7,261,894,532 / 3,356,224,503 | 478.5 / 213.5 | 449 / 195 |
| Demo, 256 calls | 4,689,162,833 / 4,659,679,322 | 330.5 / 337 | 312.5 / 311.5 |
| Cube, 256 calls | 4,767,644,079 / 4,736,394,850 | 349.5 / 350.5 | 327.5 / 321.5 |

These are medians of 24 whole-process launches per cell on one pinned
CPU, alternating ABBA and BAAB. The long LZ77 run spends most of its
time waiting in a self jump after decompression. Its 2.24× speedup
applies to replaying that wait. The active eight-call window shows no
speedup. On Demo and Cube the small instruction savings came with
up to 2% higher median wall time.
