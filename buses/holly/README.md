# Holly system bus

Start at [holly.omg](holly.omg) for interrupt priority, mask and status words, channel 2 and sort DMA programming. The board supplies a selected 512-byte register window, a master cycle and connected devices. Dispatch a channel 2 start to the selected endpoint. Call `finish_channel2` only after the endpoint accepts the transfer. A sort start arms the first edge one cycle later.

The separate 256-byte [PVR DMA page](pvr_dma.omg) retains its own address, length, control and protection latches. Enabled transfers are unsupported and fault before completion. [Tests](tests.omg) use device offsets and synthetic signals.

Run `omega build --offline --compare-tests buses/holly/build.omg` from the repository root.
