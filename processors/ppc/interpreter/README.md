# PowerPC 750 Tier 0 Interpreter Units (`processors/ppc/interpreter/`)

Modular Tier 0 execution units invoked by [`../gekko_broadway.omg`](../gekko_broadway.omg) after instruction fetch and [`../decode.omg`](../decode.omg). Every machine in this directory is statically crash-free (`reaches none`) and operates over static `HardwareBus<Board>` contracts and refined architectural index domains from [`../registers.omg`](../registers.omg).

| File | Responsibility |
| --- | --- |
| [`int.omg`](int.omg) | Integer ALU, signed/unsigned multiply & divide, arithmetic/logical shifts & rotates (`rlwinm`/`rlwimi`/`sraw`), signed/unsigned compares, and Condition Register logical/field ops (`mtcrf`, `crand`, etc.). |
| [`mem.omg`](mem.omg) | Big-endian integer & floating-point loads/stores (with optional update & byte-reverse), `lmw`/`stmw`, `lswi`/`stswi`, `dcbz`/`dcbz_l`, `lwarx`/`stwcx.` reservations, and Gekko quantized Paired-Singles `psq_l`/`psq_st`. |
| [`system.omg`](system.omg) | Branches (`b`/`bc`/`bclr`/`bcctr`), SPR/MSR/SR transfers (`mfspr`/`mtspr`/`mfmsr`/`mtmsr`/`mfsr`/`mtsr`), `rfi`, `sc`, privilege helpers, and PowerPC 750 exception/double-fault delivery (`raise_ppc_exception_with_dsisr`). |

## Tracing a memory instruction

Start with the opcode entry in [mem.omg](mem.omg). It selects the base
and offset and handles reservations, byte reversal and cache-line zeroing.
For other transfers follow the unit that controls the order of bus accesses.

- [Scalar](memory/scalar.omg) translates single accesses and owns `maybe_update_ra`. Update forms write the base register only after success.
- [Multiple and string](memory/multiple.omg) commits one register or byte at a time. A later fault leaves earlier transfers visible.
- [Floating point](memory/floating.omg) handles single values and accesses the high word of a double before the low word.
- [Paired singles](memory/paired.omg) decodes quantization and lane count, then accesses each required lane in order.
