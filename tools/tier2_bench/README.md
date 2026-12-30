# Silicon Tier 0 / Tier 1 / Tier 2 Native Benchmark

End-to-end equivalence proof and native throughput benchmark comparing Silicon's three execution tiers on real hot counted-loop workloads for **ARM7TDMI**, **2 retail-shaped GBA Thumb16/ARM32 fast-RAM loops + `ArmTier2BlockProvider`**, **PowerPC 750 (Gekko/Broadway)**, and **3 retail-shaped GameCube MEM1/FPU/Paired-Singles loops**:

- **Tier 0** — Cycle-accurate interpreter (`silicon_arm` / `silicon_ppc`).
- **Tier 1** — SMC-guarded micro-op superblock engine (`MicroOpBlockCache`) and direct-bus packed-`u64` Thumb16 superblock cache (`ThumbBlockCache`).
- **Tier 2** — Genuine `.omg` superblock & `ArmTier2BlockProvider` modules emitted at runtime by `emit_arm_superblock_omega_module`, `emit_thumb16_mem_superblock_module`, `emit_arm_tier2_provider_module`, `emit_ppc_superblock_omega_module`, and `emit_ppc_mem_superblock_omega_module`, compiled directly to native machine code by `omega build`.

## Workloads (`workloads.omg`)

- **ARM7TDMI** (`ADD R1, R1, R0` / `EOR R2, R2, R1` / `SUBS R0, R0, #1` / `BNE loop`) — 2,000,000 iterations = 8,000,000 guest instructions (11,999,998 guest cycles).
- **GBA Retail #1 — Thumb16 EWRAM/IWRAM Entity Physics** (`LDR`x4 / `ADD`x3 / `STR`x4 / `EOR` / `ADD`/`SUB` / `BNE`, `WAITCNT = 0x4317`) — 512 entities × 500 passes = 4,096,000 guest instructions (16,639,000 guest cycles).
- **GBA Retail #2 — Thumb16 `PUSH`/`POP` + `LDMIA`/`STMIA` Block Copy & Checksum** (EWRAM -> IWRAM burst copy with IWRAM stack spill, `WAITCNT = 0x4317`) — 256 chunks × 1,400 passes = 3,942,400 guest instructions (16,842,000 guest cycles).
- **GBA `ArmTier2BlockProvider` Verification Suite** — Multi-block `(entry_pc, is_thumb)` dispatch wired via `Build::select_provider`, live IWRAM self-page SMC invalidation (`ARM_T2_EXIT_SMC_INVALIDATED`), GBA MMIO (`0x0400_0000`) rollback -> Tier 0 handoff (`ARM_T2_EXIT_MMIO_OR_SLOW_BUS`), and ARM32 fast-RAM `LDRH`/`MUL`/`STRH`/`SUBS`/`BNE` loop parity.
- **PowerPC 750** (`add r3, r3, r4` / `xor r5, r5, r3` / `addi r4, r4, 1` / `bdnz loop`) — 2,000,000 iterations = 8,000,000 guest instructions (8,000,000 guest cycles).
- **GameCube Retail #1 — FFCC Audio Reverb / Mixing** (`lfs` / `fmuls` / `fmadds` / `stfs` / `addi` / `bdnz`) — 4,194,304 guest instructions.
- **GameCube Retail #2 — Super Mario Sunshine `DCFlushRange` + MEM1 Clear** (`stw` / `dcbf` / `addi` / `bdnz`) — 4,300,800 guest instructions.
- **GameCube Retail #3 — 3D Vertex Skinning Paired-Singles** (`psq_l` / `ps_mul` / `ps_madd` / `ps_add` / `psq_st` / `addi` / `bdnz`) — 4,608,000 guest instructions.

Before timing completes, `bench_runner.omg`, `gba_bench_runner.omg`, and `gc_bench_runner.omg` assert **100% bit-exact state equivalence** across all GPRs (16 ARM / 32 PPC), all 32 FPRs (`ps0` & `ps1`), CPSR / CR / XER / LR / CTR, PC, `pipeline_flushed` / `timebase` / `dec`, `total_cycles`, `ArchitecturalChecksum`, full 32 KiB EWRAM + 32 KiB IWRAM FNV-1a checksums, and full 64 KiB MEM1 FNV-1a checksums. Tier 2 timing executes multi-pass loops with checksum-sink accumulation to eliminate timer quantization noise and dead-code elimination.

## Files

- [`workloads.omg`](workloads.omg) — Shared `reaches none` guest machine-code halfwords/words, seeds, and iteration counts.
- [`build.omg`](build.omg) & [`main.omg`](main.omg) — `tier2_emit` CLI (`tier2_emit <arm|ppc|gc_audio|gc_clear|gc_skin|gba_physics|gba_dma_copy|gba_provider>`) that lifts each workload and writes the standalone Tier 2 Omega module or `ArmTier2BlockProvider` bundle to stdout.
- [`bench_runner.omg`](bench_runner.omg), [`gba_bench_runner.omg`](gba_bench_runner.omg), & [`gc_bench_runner.omg`](gc_bench_runner.omg) — Native verifier & monotonic-clock benchmark harness linking directly against the emitted Tier 2 modules and `ArmTier2BlockProvider`.
- [`run_bench.omg`](run_bench.omg) & [`run_bench_driver.omg`](run_bench_driver.omg) — Pure-Omega, cross-platform `omega run` orchestrator that builds `tier2_emit`, emits all 8 Tier 2 modules into a temporary workspace, compiles `bench_runner.omg` natively with `omega build`, executes the benchmark, and removes all temporary files on exit.

## Running

Run end-to-end directly via `omega run` from the `Silicon` repository root (cross-platform, zero shell wrappers):

```sh
omega run --psi-work-budget 100000000 --run-allow ProgramLaunch \
  --run-directories-readwrite .::/ \
  --run-directories-readonly <path-to-omega-bin-dir>::/omega-bin \
  tools/tier2_bench/run_bench.omg
```

To override the default `/omega-bin/omega` logical compiler path, pass it after `--`:

```sh
omega run --psi-work-budget 100000000 --run-allow ProgramLaunch \
  --run-directories-readwrite .::/ \
  --run-directories-readonly <path-to-omega-bin-dir>::/custom-bin \
  tools/tier2_bench/run_bench.omg -- /custom-bin/omega
```

Check `tier2_emit` and the orchestrator without writing outputs:

```sh
omega --check tools/tier2_bench/build.omg
omega --check tools/tier2_bench/run_bench.omg
```

## Measured Native Results (`windows_x86_64`)

Observed end-to-end output from `omega run ... tools/tier2_bench/run_bench.omg`:

| Workload | Tier | Elapsed (us) | Throughput (MIPS) | Speedup vs Tier 0 | Equivalence |
| --- | --- | ---: | ---: | ---: | --- |
| **ARM7TDMI Hot Loop** | Tier 0 (Interpreter) | 718,544 | 11.13 | 1.00x | Reference |
| **ARM7TDMI Hot Loop** | Tier 1 (Superblock IR) | 160,695 | 49.78 | 4.47x | Bit-exact PASS |
| **ARM7TDMI Hot Loop** | Tier 2 (Native Omega) | 7,243 | 1,104.37 | **99.19x** | Bit-exact PASS |
| **PowerPC 750 Hot Loop** | Tier 0 (Interpreter) | 544,930 | 14.68 | 1.00x | Reference |
| **PowerPC 750 Hot Loop** | Tier 1 (Superblock IR) | 97,763 | 81.83 | 5.57x | Bit-exact PASS |
| **PowerPC 750 Hot Loop** | Tier 2 (Native Omega) | 4,575 | 1,748.50 | **119.10x** | Bit-exact PASS |
| **GC #1: FFCC Audio Reverb** | Tier 0 (Interpreter) | 606,082 | 6.92 | 1.00x | Reference |
| **GC #1: FFCC Audio Reverb** | Tier 2 (Native Omega) | 24,536 | 170.93 | **24.70x** | Bit-exact + MEM1 PASS |
| **GC #2: SMS Clear + DCFlush** | Tier 0 (Interpreter) | 578,004 | 7.44 | 1.00x | Reference |
| **GC #2: SMS Clear + DCFlush** | Tier 2 (Native Omega) | 13,617 | 315.84 | **42.44x** | Bit-exact + MEM1 PASS |
| **GC #3: 3D Vertex Skinning** | Tier 0 (Interpreter) | 979,620 | 4.70 | 1.00x | Reference |
| **GC #3: 3D Vertex Skinning** | Tier 2 (Native Omega) | 36,166 | 127.41 | **27.08x** | Bit-exact + MEM1 PASS |
