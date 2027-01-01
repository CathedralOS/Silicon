# RSP 128-Bit Vector Unit Helpers

Implementation modules for the Reality Signal Processor 8-lane 16-bit SIMD vector unit (COP2 / VU), dispatched from [`../vu.omg`](../vu.omg).

- [`lanes.omg`](lanes.omg) — 16-bit signed/unsigned lane extraction, clamp/saturation, and 48-bit accumulator read/write helpers.
- [`operands.omg`](operands.omg) — Element swizzle / broadcast operand selection (`e = 0..15`).
- [`loads.omg`](loads.omg) & [`stores.omg`](stores.omg) — `LBV`/`LSV`/`LLV`/`LDV`/`LQV`/`LRV`/`LPV`/`LUV`/`LHV`/`LFV`/`LTV` and matching vector stores over 4 KiB DMEM.
- [`direct.omg`](direct.omg), [`broadcast.omg`](broadcast.omg), [`half_broadcast.omg`](half_broadcast.omg), [`general.omg`](general.omg) — Vector arithmetic, MAC (`VMULF`/`VMULU`/`VMACF`/`VMACU`/`VMUD*`/`VMAD*`), and logical/select ops (`VCH`/`VCL`/`VCR`/`VMRG`).
- [`reciprocal.omg`](reciprocal.omg) — Hardware 512-entry ROM lookup tables for `VRCP`/`VRCPL`/`VRCPH`/`VRSQ`/`VRSQL`/`VRSQH`.
