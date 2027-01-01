# Holly system bus

Start at [holly.omg](holly.omg) for interrupt priority, mask and status words, channel 2 and sort DMA programming. The board supplies a selected 512-byte register window, a master cycle and connected devices. Dispatch a channel 2 start to the selected endpoint. Call `finish_channel2` only after the endpoint accepts the transfer. A sort start arms the first edge one cycle later.

The separate 256-byte [PVR DMA page](pvr_dma.omg) retains its own address, length, control and protection latches. Enabled transfers are unsupported and fault before completion. [Tests](tests.omg) use device offsets and synthetic signals.

## Sort DMA

At each due tick, resolve the [sort engine](sort_dma.omg)'s `source_base` to the bytes remaining in the current memory window. A table read indexes from that base. A packet starts at its cursor and requires backing for the entire run.

Use `prepare` to inspect the proposed edge. For a valid packet, submit its first 32 bytes to the destination. Commit the edge only after acceptance. Failed reads or rejected packets leave the cursor and tick available for retry. Completion preserves concurrent pending signals. See [the link and retry tests](sort_tests.omg).

Run `omega build --offline --compare-tests buses/holly/build.omg` from the repository root.
