# PowerPC 750 Tier 1 Superblocks & Tier 2 Omega Emitters (`processors/ppc/tiers/`)

Internal Tier 1 micro-op lifting/execution engines and Tier 2 proven-equal Omega source emitters. External callers (such as `Starlet` and `tools/tier2_bench`) should import the unified facade [`../lifter.omg`](../lifter.omg) rather than reaching directly into individual files here. All machines are statically crash-free (`reaches none`) and use `{silicon_core}/domains.omg` (`NonZero`) for cache and code-page capacities.

| File | Tier | Responsibility |
| --- | --- | --- |
| [`tier1_alu.omg`](tier1_alu.omg) | Tier 1 | Integer ALU / shift / compare basic-block & counted `bdnz`/conditional backward-loop superblock lifter, SMC-guarded executor, and architectural state checksummer. |
| [`tier1_mem_lifter.omg`](tier1_mem_lifter.omg) | Tier 1 | Extended superblock lifter covering retail GameCube/Wii MEM1 loads/stores, IEEE-754 single/double FPU, and Gekko Paired-Singles micro-ops. |
| [`tier1_mem_exec.omg`](tier1_mem_exec.omg) | Tier 1 | Flat-MEM1 bounds-checked, SMC generation- and code-page-write-guarded executor for lifted memory + FPU + Paired-Singles superblocks. |
| [`tier2_alu_emitter.omg`](tier2_alu_emitter.omg) | Tier 2 | Emits zero-dependency, `reaches none` Omega modules for integer basic blocks and counted-loop superblocks (`emit_ppc_superblock_omega_module`). |
| [`tier2_mem_preamble.omg`](tier2_mem_preamble.omg) | Tier 2 | Shared standalone preamble (`PpcTier2State`, big-endian MEM1 helpers, GQR quantizers) and FPU/Paired-Singles op codegen helpers for `tier2_mem_emitter.omg`. |
| [`tier2_mem_emitter.omg`](tier2_mem_emitter.omg) | Tier 2 | Emits zero-dependency, `reaches none` Omega modules for MEM1 + FPU + Paired-Singles superblocks with explicit bounds and SMC write traps (`emit_ppc_mem_superblock_omega_module`). |

## Tracing a Tier 1 memory block

Start at [execute_ppc_mem_superblock](tier1_mem_exec.omg) for generation
checks, budgets, branches and exits. [Transfers](memory/transfers.omg)
check MEM1 bounds and compiled pages before touching memory. A failed
guard returns to the driver at the faulting PC with completed work counted.
[Register operations](memory/register_ops.omg) handle integer, floating-point
and paired-single arithmetic in the same block. For a backward branch,
follow the [idle probe](memory/idle.omg) to see which iterations can be
skipped and how the driver preserves a partial final iteration.
