# `silicon_memory`

Statically crash-free (`reaches none`) memory chips and copy-on-write snapshot storage shared across GBA, GameCube, Wii, PS1, and Fabrica boards.

This directory is a **memory-device catalog** — each file models one distinct memory technology or storage allocator.

## Module Catalog

| File | Responsibility |
| --- | --- |
| `page_store.omg` | Copy-on-write 4 KiB page pool (`PageStore`) backing fast TAS savestate branching and deduplicated snapshot history. |
| `ram_bank.omg` | Deterministic byte-addressable RAM/SRAM bank with waitstate accounting and bounds-checked 8/16/32-bit big- and little-endian access. |
| `flash_nand.omg` | Non-volatile Flash state machines (GBA 64/128 KiB Macronix/Sanyo Flash command FSM + Wii SLC NAND page/ECC/spare arrays) with mid-write power-loss tearing fidelity. |
| `eeprom.omg` | Serial EEPROM state machine (GBA 512 B / 8 KiB DMA bitstream protocol + GameCube IPL/memory-card serial helpers). |
| [two_wire_eeprom.omg](two_wire_eeprom.omg) | Edge-driven X24C01, X24C02, 24C02/04/08/16 and 24C65 serial memories. [Pin-level tests](two_wire_tests.omg) cover addressing, ACKs, page writes and sequential reads. |
| [spi_eeprom.omg](spi_eeprom.omg) | 64 KiB SPI EEPROM with page programming, sequential reads, HOLD and block protection. See [pin tests](spi_tests.omg). |
| [mx29l1100.omg](mx29l1100.omg) | Macronix MX29L1100 1 Mbit (128 KiB) parallel FlashRAM command FSM, 128 B page write buffer, sector/chip erase, and Silicon ID/status register. |
| [block_eeprom.omg](block_eeprom.omg) | 4 Kbit / 16 Kbit 8-byte block serial EEPROM storage and device ID helpers. |
| [rdram9.omg](rdram9.omg) | 9-bit Rambus DRAM (`RDRAM18` / `RDRAM36`) hidden-bit pair read/write helpers. |
| `tests.omg` | `SiliconMemoryTests` suite (verified with `omega build --compare-tests memory/build.omg`). |

## SPI EEPROM

Start with a zeroed `Chip`. The caller owns the erased or restored
array of at least `capacity()` bytes. Pass logical select and hold to
`drive` (low pin voltage means true), the clock level and serial data.
Read `sample` with a pull-up on the output. The device latches input on
rising edges and changes the output on falling edges. Copy the chip
and backing array together for an in-flight checkpoint.

The [M95512 data sheet, sections 5 and 6](https://www.st.com/resource/en/datasheet/m95512-w.pdf#page=10)
describes WREN, WRDI, RDSR, WRSR, READ and WRITE. Sequential reads
wrap at 64 KiB. Writes wrap inside a 128-byte page and commit on
deselect at a byte boundary. The model ties /W high and completes
programming immediately, so WIP stays clear. Block protection and
SRWD live in the chip state. A raw array export alone omits these bits.
The optional identification page and electrical timing limits are
outside this model.

## Two-wire EEPROM

Call `power` with the fitted model and supply at least `capacity(model)` bytes of persistent storage on every `drive`. The board owns erased values and pin routing. Release SDA to read the shared line with `sample`. Copy the chip alongside storage when branching mid-transaction. STOP commits pending data immediately. A repeated START discards pending writes and retains the address for random reads.

The model assumes one chip with address pins grounded. It omits write-cycle busy timing and protected regions. See the [Xicor X24C01 addressing sequence](https://nakardo.github.io/emu-docs/Genesis/Datasheets/x24c01.pdf) and the [Microchip 24C65 write cache](https://ww1.microchip.com/downloads/en/DeviceDoc/21073j.pdf#page=11).

## Verification

```powershell
omega build --compare-tests memory/build.omg
```
