# GD-ROM packet interface

[The drive](gd_spi.omg) accepts offsets within a selected 256-byte register page. Save the entire `Drive` between accesses, including partial packet words, PIO cursor, mode, interrupt latch and mask. The caller supplies the current IRQ level through `InterruptLines`. Only `irq_asserted` can change. The board routes that output and supplies the media status byte.

Provide a contiguous window of whole 2048-byte user sectors and the first frame address (FAD). The packet port accepts six little-endian halfwords. A rejected final word can be retried with a different window. For DMA, `source` returns the byte offset into the supplied window or its length if the request is unavailable. Call `complete` after the attached controller accepts all requested bytes.

The model is synchronous. It supports the read, ready and mode operations in [the packet state machine](gd_spi.omg). It does not simulate optical motion, disc identification or transfer latency. [Tests](tests.omg) supply synthetic sectors and inspect the drive and pins without a bus controller.
