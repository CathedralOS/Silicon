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
| `tests.omg` | `SiliconMemoryTests` suite (verified with `omega build --compare-tests memory/build.omg`). |

## Verification

```powershell
omega build --compare-tests memory/build.omg
```
