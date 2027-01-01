# Holly system bus

Start at [holly.omg](holly.omg) for interrupt priority, mask and status words, channel 2 and sort DMA programming. The board supplies a selected 512-byte register window, a master cycle and connected devices. On `channel2_start`, check `matches_channel2` against the source burst count before dispatch to the selected endpoint. Call `finish_channel2` only after the endpoint accepts the transfer. A sort start arms the first edge one cycle later.

The separate 256-byte [PVR DMA page](pvr_dma.omg) retains its own address, length, control and protection latches. Enabled transfers are unsupported and fault before completion. [Tests](tests.omg) use device offsets and synthetic signals.

## Sort DMA

At each due tick, resolve the [sort engine](sort_dma.omg)'s `source_base` to the bytes remaining in the current memory window. A table read indexes from that base. A packet starts at its cursor and requires backing for the entire run.

Use `prepare` to inspect the proposed edge. For a valid packet, submit its first 32 bytes to the destination. Commit the edge only after acceptance. Failed reads or rejected packets leave the cursor and tick available for retry. Completion preserves concurrent pending signals. See [the link and retry tests](sort_tests.omg).

## Maple

The [controller](maple/maple.omg) starts with four disconnected ports. Attach a [pad](maple/controller.omg) by setting a port to `neutral()`. Supply a product label, RAM window and input samples. Deliver vertical-out edges while armed and retry a rejected edge before advancing.

The [descriptor engine](maple/maple_dma.omg) validates up to 32 descriptors and stages each response before publishing the batch. Transfers are synchronous. Unsupported orders and automatic delays reject the launch. [Tests](maple/tests.omg) check malformed lists, mirrored replies, disconnected ports, retry and the clear latch.

## G1

The [G1 controller](g1/g1.omg) owns the 256-byte register page, write-only timing latches, address protection and synchronous input DMA. Supply a root RAM window, a byte slice and the attached device's ready state, offset and requested length. Only acknowledge the device on `completed`. Disabled starts and rejected protection checks can consume a write without transferring data.

The [tests](g1/tests.omg) use a 128-byte mirror. A failed copy leaves the request available for retry. Timing registers retain their values without charging wait cycles.

## G2

Start at [G2 registers](g2/g2.omg) for channel selection, protection, trigger and suspend behavior, unanswered cycles and the FIFO request. Channel zero drives [wave DMA](g2/wave_dma.omg). The caller supplies each selected window's base, chip select mask and contiguous low offset bits, along with master ticks per burst. Use the same wiring for programming and advancement.

The model moves 32 bytes per due edge. Backpressure restarts the interval and missing backing preserves the due edge. [Tests](g2/tests.omg) use small mirrored windows and a synthetic service interval. The surrounding bridge decides how to handle absent targets and unsupported reads.

Run `omega build --offline --compare-tests buses/holly/build.omg` from the repository root.
