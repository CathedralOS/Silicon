# Reality Display Processor (`silicon_rdp`)

Hardware-accurate, pure `reaches none` Silicon model of the SGI/Nintendo Reality Display Processor (RDP) — the fixed-function rasterizer, texture memory (4 KiB TMEM), 2-cycle color combiner, programmable blender, 9-bit RDRAM coverage/Z-buffer engine, and 64-bit command processor inside the RCP.

## Silicon Boundary
- **Inputs / Outputs**: DP command/status registers (`DP_START`, `DP_END`, `DP_CURRENT`, `DP_STATUS`, `DP_CLOCK`), RDRAM/DMEM command & pixel slices, 9-bit RDRAM hidden-bit slice (`{silicon_memory}/rdram9.omg`), and a narrow `[copy]` `RdpBusInterface` carrying host cycle timing, `DP_CLOCK` origin, DP interrupt signals (`dp_irq_raised` / deferred `dp_sync_pending`), and 32 KiB dirty-chunk notifications.
- **No Board Glue**: Contains zero console motherboard wiring, VI scanout, PI/SI/MI registers, or host GPU API bindings.

## Layout
- `rdp.omg` — Public DP register interface (`read_dp`, `read_dp_timed`, `write_dp`), CPU execution, command packet extraction, state packing, and deterministic packet replay.
- `registers.omg` — `RdpState`, `RdpTile`, `RdpBusInterface`, command length table, and color pack/unpack/dither primitives.
- `tmem.omg` & `tmem/` — 4 KiB 4-bank interleaved TMEM (`load.omg`: `Load_Tile`/`Load_Block`/`Load_TLUT`, `fetch.omg`: tile setup + 9-bit texel fetch, `sample.omg`: YUV `CONVERT` + 3-point bilerp texture filter `TF`).
- `combiner.omg` — Hardware-exact 1-cycle and 2-cycle 9-bit/17-bit Color Combiner (`CC`) and Chroma Key.
- `blender.omg` & `blender/` — Alpha compare, coverage math, 18-bit Z-buffer (`OPA`/`INTER`/`XLU`/`DEC`), 2-cycle blender, and 8/16/32 bpp commit.
- `rects.omg` — `Fill_Rectangle`, `Texture_Rectangle`, `Texture_Rectangle_Flip`, and 4-pixel/clock `Copy` mode.
- `triangle.omg` & `triangle/` — Subpixel 4×4 edge walker, coverage mask, LOD/mipmap evaluator, and span pipelines.
- `commands/` — Command dispatch (`execute.omg`), packet extraction (`extract.omg`), register/TMEM packing (`packing.omg`), replay (`replay.omg`), and shared register updates (`settings.omg`).
- `tests.omg` — Standalone Psi == Native verification tests (`omega build --compare-tests video/rdp/build.omg`).
