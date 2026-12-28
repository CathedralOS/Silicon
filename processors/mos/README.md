# MOS processor family

The first target is the binary-arithmetic 6502 in the NTSC Ricoh 2A03.
The D bit survives stack operations, but ADC and SBC ignore it. A stock
NMOS 6502 with decimal arithmetic would require a distinct profile.

Supply a static [Bus](cpu.omg) implementation. Return a zero-extended byte
for every read, including dummy reads. Advance board time by one CPU clock
for each read or write. The stalled callback reports whether RDY extended
the last read. It consumes no clock. Return false for a board without DMA.
The vector callback consumes no cycle. It allows a
board to redirect an IRQ or BRK to a late NMI after the return PC is pushed.

Use power(), then interrupt with vector 0xFFFC and brk false for the
seven-cycle reset sequence. Call step once per instruction. Inspect jammed
before stepping again. The board drives external IRQ, NMI and DMA. The
irq_masked field reflects the instruction poll, including delayed I changes.
short_branch indicates an early interrupt poll on a taken same-page branch.
long_branch signals a page crossing with an additional interrupt poll.
vectoring suppresses a second interrupt until the handler executes.

The decoder covers 256 byte values, including jam encodings. Unstable
unofficial instructions use deterministic approximations. Timing is visible
on the bus, while the public stepping boundary is an instruction.

Run `omega build --compare-tests processors/mos/build.omg` from Silicon.
