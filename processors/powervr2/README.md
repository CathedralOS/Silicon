# PowerVR2

Start at [the tile accelerator](ta/ta.omg) for geometry or [the display generator](display/display.omg) for framebuffer fetch and timing. The caller selects the register port or polygon FIFO, supplies reset state and owns video memory. The package depends only on Silicon core and Omega. It has no CPU, physical address map, interrupt controller or host display dependency.

## Video memory writes

[Banked VRAM](vram.omg) accepts a 32-byte word burst or a whole number of bursts in increasing byte order. For texture writes supply the offsets of the first two words in display order. The two spans must fit before either bank changes. [Bank tests](vram_tests.omg) compare the paths on the same data and exercise short backing.

## Register selection

Start at [the graphics register file](pvr.omg). After selecting the device, pass the low 16 bits to `mapped` for general registers, TA, ISP, converter, fog and palette RAM. Route the display bank and render-start strobe separately. The register file does not decode CPU aliases or system-bus DMA registers. Narrow writes fault before any state change. TA reset cancels the current parser and converter input without erasing the palette.

The [register tests](pvr_tests.omg) cover bus faults, reset, texture stride and all four palette interpretations.

## Display generator

After selecting the display port, use [the register interface](display/registers.omg) for word transactions. Supply initial register values and timestamps in 5 ns ticks. The [scan clock](display/scan_clock.omg) keeps fractional phase through 27 and 13.5 MHz rate changes. Use `next_scan` to schedule a sample. `advance_events` reports the three comparator outputs over the elapsed interval. Interrupt enables, pending bits and acknowledgements belong to the caller.

[Scanout](display/scanout.omg) reads the selected field into a caller-provided ARGB buffer without advancing time. Validate the field size before allocating output. The [display tests](display/tests.omg) exercise edge sampling, interlaced half-lines, register rejection and field preflight.

## Tile accelerator

- Program the TA with `write` and inspect latched setup through `read`. List initialization checks the fixed blocks and parameter range before accepting polygons. The current memory profile is 8 MiB.
- After address decoding, pass one 32-byte packet to `burst`. [Packet decoding](ta/ta_packets.omg) retains partial strips and clip state. `required_words` reports which input lanes the current packet needs. The caller must consume each returned primitive before the next packet.
- [Object lists](ta/ta_objects.omg) encode tile-local triangle selections and validate previously written entries against strip boundaries. Stage a fresh bin when restoring a list. Discard the staged bin if validation fails.
- [Textured triangle output](ta/ta_mesh.omg) writes Skip 3 parameters and pointers. The caller supplies the clipped tile rectangle and the tile count from the active layout. A fixed block must include its end link. Overflow allocation is unsupported.

## Parameter and object output

Each fixed block reserves its last word for a link. A 32, 64 or 128 byte block can therefore hold 7, 15 or 31 pointers. Both triangles of a textured strip can share one pointer. The four-bit length field for a triangle array still encodes at most 16 triangles. The writer stages an entire DMA list and rejects overflow before publishing parameters or pointers.

Use [the output writer](ta/ta_output.omg) to stage the parser and publish VRAM together. Use `submit` for a single 32-byte FIFO packet or `transfer` for a complete list of up to 2,048 packets. Supply the exact source slice. One end marker can close a previously queued list. An idle end is accepted without a completion event. Use the returned list number only when `completed` is true.

The caller owns DMA source validation, interrupt routing and readback of the VRAM backing. Save that backing together with the unit to resume a partial list. A rejected batch leaves the earlier list and tile records intact.

For a complete punch-through DMA list the writer accepts untextured strip code 3 triangles and pairs. The first global parameter selects the object blocks and completion event even if a replacement header names another list. The [TA tests](ta/tests.omg) check end-marker retry and list isolation. The renderer still rejects a nonempty punch-through pointer in a type 2 region.

Opaque submissions and complete translucent DMA lists can carry untextured axis-aligned sprites at constant depth with strip code 3. Each uses the same pair record as a flat rectangle. The global base color applies to all four corners. UV precision and the texture-alpha switch have no effect without a texture. Visible sprites with user clipping, varying depth or skewed edges remain unsupported on this path.

## Composed output

The translucent rectangle path can walk a full 31-pointer block. For a constant-depth Gouraud rectangle, matching colors along each horizontal edge give both triangles the same vertical color gradient. The [sampler](mesh/sprites.omg) interpolates each channel at pixel centers before modulation. Offset color must remain constant. The flat overlay and shared-plane indexed paths still support up to 16 entries each.

Flat [translucent overlays](mesh/layers.omg) with depth writes disabled can select ALWAYS for either corner order with no culling or small-triangle culling. Pre-sorted lists preserve that comparison. Auto-sort uses GEQUAL against the opaque depth.

Route the selected STARTRENDER word strobe to [write_start](render.omg). It checks access kind, width and reset lines, then walks the region list twice. The first walk validates backing ranges, parameters, object links and supported pass combinations. The second writes the completed samples. Deliver completion only on success. This is a synchronous model with a 2,048-region walk limit.

[Mesh rendering](mesh/mesh_render.omg) combines [object sources](mesh/sources.omg), [indexed geometry](mesh/indexed.omg), [sprites](mesh/sprites.omg) and [translucent layers](mesh/layers.omg). The [composition tests](render_tests.omg) follow an indexed strip through parameter writes and blending to a sampled RGB565 field. They also check late rejection and retry. For a diagnostic opaque-only pass, use `start` on a scratch copy of the backing. Keep that observation separate from normal scanout.

## Rasterization

Start at [the rasterizer](raster/raster.omg). Use `target` with the actual video memory length before requesting tile output. An empty target rejects unsupported packing, invalid clips, short pitch or missing storage. The [ISP](raster/isp.omg) decodes region control and alpha cutoffs. [Depth comparison](raster/depth.omg) treats either signed zero as zero and returns an unknown depth for values outside the supported range.

The [fog table](raster/fog.omg) interpolates coefficients from reciprocal depth bits. Keep [scaler history](raster/scaler.omg) across adjacent source rows and apply packing and optional ordered dithering after interpolation. Dithering is an approximation. See the [raster tests](raster/tests.omg) for sample configuration and edge cases.

## Texture sampling

[Texture decoding and filtering](mesh/texture.omg) use the two VRAM banks and the palette in the register file. Supply the actual memory length and the entire output range when decoding a surface. A zero width rejects the source. Keep the same backing and output range through sampling. Coordinates are unsigned Q16. The current model gives clamp precedence over mirrored repeat, pending comparison with hardware.

Opaque triangles and translucent sprites can sample non-mipmapped PAL4 and PAL8 textures. Each tap reads the live palette before filtering. The [texture tests](mesh/texture_tests.omg) check the last codebook entry, palette bank and nibble selection, mirrored bilinear samples and source overlap. The [composition tests](render_tests.omg) cover both indexed formats through opaque depth testing and scanout.

For these single-level palette rectangles, MipMap D has no effect on the selected image. The [sprite sampler](mesh/sprites.omg) applies optional [ARGB limits](raster/fog.omg) to the tinted sample before source-alpha blending. A reversed channel range rejects a render that uses the limits before painting any tile. Color limits and UV clamping are independent.

For square ARGB1555 and RGB565 mipmaps the opaque mesh path requires neutral bias and constant reciprocal depth. It uses the largest level only when the sum of the absolute U and V derivatives on each screen axis is below two texels per pixel. This conservative bound can reject rotated surfaces that would still fit the [hardware level selection rule](https://segaretro.org/images/7/78/DreamcastDevBoxSystemArchitecture.pdf#page=112). Other levels remain unsupported.

The [VQ layout](https://segaretro.org/images/7/78/DreamcastDevBoxSystemArchitecture.pdf#page=148) shares one codebook across the chain. The first two levels use one index each. Check both banks including the smaller levels and the final partial bank pair before painting.

## Texture upload

The [YUV converter](ta/yuv.omg) shares a single partial block across submissions. Configure the base and control registers, then submit a nonempty multiple of 32 bytes. The converter packs 4:2:0 or 4:2:2 input into UYVY in [banked video memory](vram.omg). Short backing is checked before publishing any row. A completed image raises one completion flag for the call, including when it also starts another image. The caller owns routing and interrupt latches. Conversion is synchronous.

Run `omega build --offline --compare-tests processors/powervr2/build.omg` from the Silicon root. The [packet tests](ta/tests.omg) and [converter tests](ta/yuv_tests.omg) use synthetic input and memory with no console initialization.
