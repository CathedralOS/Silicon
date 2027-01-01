# Silicon Video — Reality Video Interface (`VI` DAC & Filter Pipeline)

Pure, crash-free (`reaches none`) hardware implementation of the N64 RCP Video Interface scanout and post-processing pipeline.

## Boundary Contract
- **No motherboard wiring**: consumes only an immutable [`ViScanoutRegisters`](vi_scanout.omg) snapshot (`vi_control`, `vi_origin`, `vi_width`, `vi_v_sync`, `vi_h_start`, `vi_v_start`, `vi_x_scale`, `vi_y_scale`), caller-owned `rdram`, and 9-bit `rdram_hidden` coverage bits, producing RGBA8888 scanlines into `out_rgba`.
- **Hardware filter stages**: NTSC/PAL active window blanking, 16bpp RGBA5551 + 32bpp RGBA8888 fetch, 5×3 coverage-weighted anti-aliasing, 16-bit dedither, 3-pixel divot filter, 2.10 bilinear resampler, and hardware square-root gamma/gamma-dither.

## Verification
```sh
omega build --offline --compare-tests video/vi/build.omg
```
