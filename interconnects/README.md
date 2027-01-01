# `silicon_interconnects`

Statically crash-free (`reaches none`) wire-level serial and peripheral bus protocols connecting consoles, controllers, memory cards, and link cables.

This directory is a **wire-protocol catalog** — each file models one physical serial interconnect independently of any specific host console.

## Module Catalog

| File | Responsibility |
| --- | --- |
| `serial_link.omg` | GBA SIO wire-level transport (Normal 8/32-bit, 4-player Multi-Play 16-bit daisy chain, and clock-master/slave framing). |
| `spi.omg` | Synchronous SPI shift-register bus primitive (chip-select, CPOL/CPHA clocking, byte-level full-duplex exchange) used by EXI devices and Flash/EEPROM peripherals. |
| `joybus_wire.omg` | Nintendo JOYBUS single-wire open-drain packet transceiver connecting GameCube SI ports to controllers, keyboards, and live GBA link cables (including mid-transfer cable unplugging). |
| `n64_joybus.omg` | Nintendo 64 Joybus 1-wire protocol opcodes, 8-bit LFSR data CRC (poly `0x85`), and Controller Pak 11-bit address decode / CRC-5 helpers. |
| `tests.omg` | `SiliconInterconnectsTests` suite (verified with `omega build --compare-tests interconnects/build.omg`). |

## Verification

```powershell
omega build --compare-tests interconnects/build.omg
```
