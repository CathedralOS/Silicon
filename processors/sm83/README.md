# SM83 (Sharp LR35902)

Start in [cpu.omg](cpu.omg). The caller supplies a [bus and register state](bus.omg). Each `step` executes one instruction, services one pending interrupt (5 M-cycles), or idles for 1 M-cycle while halted or stopped, returning the exact M-cycles consumed (1 M-cycle = 4 T-cycles, one per `read`, `write`, or `idle` bus call).

Architecture:
- [bus.omg](bus.omg) — `Cpu` register file (`A..L`, `SP`, `PC`, `IME`, `EI` delay, `HALT` / `HALT` bug, `STOP`, M-cycle counter) and the static `Bus<B>` contract (`read`, `write`, `idle`, `irq_flags`, `clear_irq`, `on_stop`).
- [alu.omg](alu.omg) — 8-bit arithmetic/logic, `INC`/`DEC`, hardware-exact `DAA`, accumulator rotates (`RLCA`/`RRCA`/`RLA`/`RRA`), `CPL`/`SCF`/`CCF`, and 16-bit `ADD HL,rr` / `ADD SP,e8` / `LD HL,SP+e8`.
- [cb.omg](cb.omg) — All 256 `0xCB`-prefixed rotate, shift, `SWAP`, `BIT`, `RES`, and `SET` instructions with exact M-cycle timing (`BIT b,(HL)` is 3 M-cycles).
- [cpu.omg](cpu.omg) — Canonical `step` entry point, full 256-opcode decoder, `EI` one-instruction delay, `HALT` wakeup and `HALT` bug, `STOP` with CGB speed-switch hook, and 5 M-cycle prioritized interrupt dispatch.
- [tests.omg](tests.omg) — Unit and integration tests verified under both Psi and native execution.

Run `omega build --compare-tests processors/sm83/build.omg` from Silicon.
