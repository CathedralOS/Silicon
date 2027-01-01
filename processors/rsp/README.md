# Reality Signal Processor (`silicon_rsp`)

Hardware-accurate, pure `reaches none` Silicon model of the SGI/Nintendo Reality Signal Processor (RSP) — a 32-bit MIPS I scalar core with 12-bit IMEM PC and branch delay slots paired with a 128-bit 8-lane Vector Unit (`COP2`, 32×8×16-bit VPRs, 48-bit 8-lane Accumulator, `VCO`/`VCC`/`VCE`, full `LWC2`/`SWC2` vector loads/stores, and `VRCP`/`VRSQ` LUTs), 4 KiB DMEM, 4 KiB IMEM (with IMEM-DMA-invalidated decoded block cache), and 2D strided SP DMA.

## Silicon Boundary
- **Inputs / Outputs**: SP register/PC/DMA interface (`read_sp_reg`, `write_sp_reg`, `read_sp_pc`, `write_sp_pc`), RDRAM/hidden slices, direct COP0 link to `silicon_rdp` (`RdpState`), and a narrow `[copy]` `RspBusInterface` carrying the RDP bus interface plus explicit `sp_irq_set` / `sp_irq_clear` interrupt pins.
- **No Board Glue**: Contains zero console motherboard wiring, VR4300 address map, PI/SI/VI/AI registers, or emulator host dependencies.

## Layout
- `rsp.omg` — Public entry point (`step_rsp`, `run_rsp_steps` cached burst loop, SP DMA/register facades).
- `registers.omg` — `RspState`, `RspBusInterface`, DMEM/IMEM accessors, IMEM uop decoder, and VPR/ACC/flag helpers.
- `scalar.omg` — MIPS I scalar unit, branch delay slots, `BREAK` interrupt pin signaling, and COP0 (`SP`/`DP`) + COP2 dispatch.
- `dma.omg` — 2D strided `RDRAM <-> DMEM/IMEM` SP DMA with exact 4 KiB wrap & `SP_STATUS` read/write semantics.
- `vu.omg`, `vmem.omg`, & `vector/` — Full 128-bit COP2 Vector Unit (`VMACF`/`VMULF`/`VMUD*`/`VMAD*`/`VCL`/`VCH`/`VCR`/`VMRG`/`VSAW`/`VRCP*`/`VRSQ*`, `LBV`..`LTV`, `SBV`..`SWV`).
- `tests.omg` — Standalone Psi == Native verification tests (`omega build --compare-tests processors/rsp/build.omg`).
