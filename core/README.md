# `silicon_core`

Foundational, statically crash-free (`reaches none`) primitives shared across every processor, memory device, interconnect, and console machine in the `CathedralOS` hardware ecosystem.

This directory is a flat **primitive catalog** — each file owns one orthogonal hardware-modeling primitive with no cross-package dependencies.

## Module Catalog

| File | Responsibility |
| --- | --- |
| `domains.omg` | Refined integer domains (`PowerOfTwo`, `NonZero`, `ArmReg`, `PpcReg`, `GbaScanline`, `GcPort`, `PageAligned`) used to eliminate repetitive `requires` clauses across the workspace. |
| `clock.omg` | Deterministic cycle timestamps (`CycleTimestamp`), clock ratios, and rational multi-domain cycle scaling without floating-point drift. |
| `fault.omg` | Structured `GuestHardwareFault`, `FaultDomain`, `FaultSeverity`, `FaultKind`, and `FaultPolicy` — every hardware error is captured cleanly as data so a guest crash never takes down the host or sibling consoles. |
| `pins.omg` | Digital signal levels, edge detection, IRQ/RESET/BUSREQ pin lines, and physical bus wiring helpers. |
| `bus.omg` | Target-neutral memory bus access sizes, read/write transaction results, and aligned/unaligned access descriptors. |
| `event_wheel.omg` | Fixed-capacity deterministic priority event wheel for O(1) next-deadline inspection and event-horizon catch-up scheduling. |
| `binary_codec.omg` | Zero-allocation, bounds-checked `BinaryCursor` little/big-endian reader/writer and FNV-1a 64-bit hashing shared by savestates, TAS movies, and disc parsers. |
| `tests.omg` | `SiliconCoreTests` suite (verified with `omega build --compare-tests core/build.omg`). |

## Verification

```powershell
omega build --compare-tests core/build.omg
```
