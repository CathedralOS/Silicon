# Cartridge devices

Import `{silicon_cartridge}` modules from a plan with a path dependency
on `Silicon/cartridge`. The caller identifies the installed wiring and
provides byte addresses, strobes, ROM bytes and a clock order. No
device needs a file format, checksum or host service.

Start at [slot.omg](slot.omg). Populate `Mapping` from the identified
wiring and keep a separate `Sram` value alongside it. Supply byte
addresses within the selected 8 MiB range. On the control page, use
`write_control` for the main port or `write_time` for a direct /TIME
strobe. The caller resolves undriven reads and schedules bus contention.

* The [SVP](svp/svp.omg) couples an [SSP1601](../processors/ssp1601/cpu.omg)
  to the [memory controller](svp/controller.omg). Reset before the first
  fetch. Seven master ticks advance the processor by three clocks.

* [Expansion](expansion.omg) models fixed output pins, latches, shifts,
  bank masks and read-selected pages. The [Realtec](mappers/realtec.omg)
  and [SMW64](mappers/smw64.omg) circuits keep independent state.
* [Page registers](pages.omg), [T-5740](mappers/t5740.omg) and
  [SF](mappers/super_fighter.omg) decode their own selects and data
  lanes. [Stacked cartridges](mappers/stacked.omg) combine a base ROM,
  guest and optional patch. [Split ROM](mappers/split_rom.omg) folds
  undecoded address lines.
* [Parallel RAM](storage/sram.omg) supports one or both byte lanes,
  aliasing and write protection. [Serial wiring](storage/eeprom.omg)
  drives the [two-wire chip](../memory/two_wire_eeprom.omg) and
  [multiplexed pad pins](storage/jcart.omg). The T-5740 uses the
  [SPI chip](../memory/spi_eeprom.omg).

## Transfer ordering

A [read result](pins.omg) carries validity and either a word or a
right-justified byte. The caller decides what an undriven read means.
Translate addresses and sample outputs before applying any read
feedback. Use `slot.read` for a preview and `slot.access` for a transfer.
The latter clocks `expansion.strobe` on a valid read and `t5740.strobe`
on a bus read. Do not apply these strobes a second time.
The read that consumes the last startup count still sees the old map.
A Radica `read_time` itself clocks the address latch.

Preserve these boundaries when translating code. A bank write,
read-selected page or startup strobe can change the meaning of the
next instruction fetch at the same address. A translated caller must
revalidate any cached mapping before it uses that fetch. RAM and
register state are copyable values. Keep them with the caller's
snapshot, including incomplete serial transactions.

Run `omega build --offline --compare-tests cartridge/build.omg` for
[device tests](tests.omg). These cover modeled behavior. Mirroring and
data-lane assumptions for several aftermarket boards still require
physical verification.

These models originated in [Nostalgia's Genesis core](https://github.com/CathedralOS/Nostalgia/tree/9d92fafe/consoles/genesis/core). See its [implementation sources](https://github.com/CathedralOS/Nostalgia/blob/9d92fafe/consoles/genesis/PROVENANCE.md) for hardware references and assumptions.
