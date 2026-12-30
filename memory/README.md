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
| `tests.omg` | `SiliconMemoryTests` suite (verified with `omega build --compare-tests memory/build.omg`). |

## Two-wire EEPROM

Call `power` with the fitted model and supply at least `capacity(model)` bytes of persistent storage on every `drive`. The board owns erased values and pin routing. Release SDA to read the shared line with `sample`. Copy the chip alongside storage when branching mid-transaction. STOP commits pending data immediately. A repeated START discards pending writes and retains the address for random reads.

The model assumes one chip with address pins grounded. It omits write-cycle busy timing and protected regions. See the [Xicor X24C01 addressing sequence](https://nakardo.github.io/emu-docs/Genesis/Datasheets/x24c01.pdf) and the [Microchip 24C65 write cache](https://ww1.microchip.com/downloads/en/DeviceDoc/21073j.pdf#page=11).

## Verification

```powershell
omega build --compare-tests memory/build.omg
```
