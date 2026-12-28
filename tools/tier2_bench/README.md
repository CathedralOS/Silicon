# Silicon Tier 0 / Tier 1 / Tier 2 Native Benchmark

End-to-end equivalence proof and native throughput benchmark comparing Silicon's three execution tiers on real hot counted-loop workloads for **ARM7TDMI** and **PowerPC 750 (Gekko/Broadway)**:

- **Tier 0** — Cycle-accurate interpreter (`silicon_arm` / `silicon_ppc`).
- **Tier 1** — SMC-guarded micro-op superblock engine (`MicroOpBlockCache`).
- **Tier 2** — Genuine `.omg` superblock modules emitted at runtime by `emit_arm_superblock_omega_module` and `emit_ppc_superblock_omega_module`, compiled directly to native machine code by `omega build`.

## Workloads (`workloads.omg`)

Each architecture runs **2,000,000 loop iterations = 8,000,000 guest instructions**:

- **ARM7TDMI** (`ADD R1, R1, R0` / `EOR R2, R2, R1` / `SUBS R0, R0, #1` / `BNE loop`) — 11,999,998 guest cycles.
- **PowerPC 750** (`add r3, r3, r4` / `xor r5, r5, r3` / `addi r4, r4, 1` / `bdnz loop`) — 8,000,000 guest cycles.

Before timing completes, `bench_runner.omg` asserts **100% bit-exact state equivalence** across all GPRs (16 ARM / 32 PPC), CPSR / CR / XER / LR / CTR, PC, `pipeline_flushed` / `timebase` / `dec`, `total_cycles`, and `ArchitecturalChecksum`. Tier 2 timing executes 10 back-to-back passes (80,000,000 guest instructions) with checksum-sink accumulation to eliminate timer quantization noise and dead-code elimination.

## Files

- [`workloads.omg`](workloads.omg) — Shared `reaches none` guest machine-code words, seeds, and iteration counts.
- [`build.omg`](build.omg) & [`main.omg`](main.omg) — `tier2_emit` CLI (`tier2_emit arm` / `tier2_emit ppc`) that lifts each workload and writes the zero-dependency Tier 2 Omega module to stdout.
- [`bench_runner.omg`](bench_runner.omg) — Native verifier & monotonic-clock benchmark harness linking directly against the emitted `arm_tier2_superblock.omg` and `ppc_tier2_superblock.omg`.
- [`run_bench.ps1`](run_bench.ps1) — Zero-pollution end-to-end script that builds `tier2_emit`, emits both modules into a temporary directory, compiles `bench_runner.omg` natively with `omega build`, runs the benchmark, and cleans up temporary files.

## Running

PowerShell (Windows):

```powershell
.\tools\tier2_bench\run_bench.ps1 -OmegaExe <path-to-omega.exe> -OmegaLibraryRoot <path-to-omega-library>
```

Check `tier2_emit` without writing outputs:

```powershell
omega --check tools/tier2_bench/build.omg
```

## Measured Native Results (`windows_x86_64`)

Observed end-to-end output from `run_bench.ps1` (8,000,000 guest instructions per architecture):

| Architecture | Tier | Elapsed (us) | Throughput (MIPS) | Speedup vs Tier 0 | Speedup vs Tier 1 | Equivalence |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| **ARM7TDMI** | Tier 0 (Interpreter) | 563,653 | 14.19 | 1.00x | — | Reference |
| **ARM7TDMI** | Tier 1 (Superblock IR) | 144,534 | 55.35 | 3.89x | 1.00x | Bit-exact PASS |
| **ARM7TDMI** | Tier 2 (Native Omega) | 5,719 | 1,398.74 | **98.55x** | **25.27x** | Bit-exact PASS |
| **PowerPC 750** | Tier 0 (Interpreter) | 427,931 | 18.69 | 1.00x | — | Reference |
| **PowerPC 750** | Tier 1 (Superblock IR) | 50,329 | 158.95 | 8.50x | 1.00x | Bit-exact PASS |
| **PowerPC 750** | Tier 2 (Native Omega) | 3,684 | 2,171.13 | **116.13x** | **13.65x** | Bit-exact PASS |
