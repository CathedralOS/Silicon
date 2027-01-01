# Sega 16-bit video display processor

Import `{silicon_vdp16}` from a plan with a dependency on
`Silicon/video/vdp16`. One [Vdp](vdp.omg) holds a device's registers,
VRAM, queue, DMA progress, interrupt latches and beam position.
Copy it at a transaction boundary to fork the device.

## Ports and time

* Select data or control on `write` and `read`. A [read result](pins.omg)
  carries a validity bit and a full word. Decode addresses and select
  byte lanes on the board. A status read can clear pending state.
* Supply master ticks and the region pin to `advance`. [Timing](timing.omg)
  and [beam counters](counters.omg) account for line mode and field
  length. [Requests](interrupts.omg) expose pin levels, pending flags
  and acknowledgement. The host CPU decides when to accept a request.
* [FIFO](fifo.omg) models data port occupancy. [Transfer](transfer.omg)
  describes external DMA progress. The board grants the bus and reads
  the source. [Fill and copy](vram_fill.omg) operate on local storage.
  The [VRAM wiring](vram.omg) models a single 64 KiB chip.
* [Planes](planes.omg) and [sprites](sprites.omg) sample Mode 5 rows.
  Preserve fetch order and the latched scroll values when advancing in
  slices. A row snapshot cannot recover earlier writes within that row.

A translated caller must preserve port side effects, FIFO waits, interrupt
edges and the time at which DMA sees memory. The model approximates
scroll fetch timing. It does not model every dot's external bus activity.

Run `omega build --offline --compare-tests video/vdp16/build.omg`.
The [port tests](tests/vdp.omg) cover command latches, memory modes,
counter transitions, fill and copy. [Interrupt](tests/interrupts.omg),
[transfer](tests/transfer.omg), [queue](tests/fifo.omg),
[plane](tests/planes.omg) and [sprite](tests/sprites.omg) tests exercise
the device without a host CPU.

Adapted from [Nostalgia's video core](https://github.com/CathedralOS/Nostalgia/tree/b19a67b0/consoles/genesis/core/video).
See the [timing references and assumptions](https://github.com/CathedralOS/Nostalgia/blob/b19a67b0/consoles/genesis/core/video/VDP.md)
and [source notes](https://github.com/CathedralOS/Nostalgia/blob/b19a67b0/consoles/genesis/PROVENANCE.md).
