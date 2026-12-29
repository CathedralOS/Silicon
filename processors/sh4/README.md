# SH-4 integer interpreter

`silicon_sh4` executes a subset of the SH-4 integer ISA one instruction at a time. This package depends only on [Silicon core](../../core). The board supplies a static [HardwareBus](../../core/bus.omg) implementation, the entry point, initial registers and a clock value.

## Integration

1. Add `processors/sh4` and `core` as dependencies of the board. Import `{silicon_sh4}/registers.omg` and `{silicon_sh4}/sh4.omg`.
2. Initialize `registers.create(entry)`. The general registers start at zero. Set the desired stack pointer in R15 and privilege in SR.MD. The on-chip timers start with their reset count and reload values. The constructor does not simulate the hardware reset sequence.
3. Call `|sh4|::step::<Board, BoardBus>(@mutable cpu, @mutable board, tick)`. It requests a 16-bit instruction at PC and at most one data access. The bus receives architectural addresses and returns numeric values in the configured guest byte order. Use its fault field to reject accesses.
4. Inspect `Step.status` after every call. The result includes the fetched opcode, the address of the data transfer or instruction, and accumulated bus wait cycles. Data access starts at `tick + fetch.wait_cycles`. The sequential bus hint stays false. These timestamps are deterministic, with base execution and pipeline timing left to future work.

| Status | Effect |
| --- | --- |
| `Retired` | Exactly one instruction committed. A delayed branch leaves PC at the slot and records the destination. |
| `Unsupported` | An unimplemented or unknown encoding stopped execution at its PC. |
| `SlotIllegal` | A recognized forbidden slot operation stopped execution before a data transfer or register change. |
| `AccessFault` | An alignment, privilege or bus check failed. The CPU preserves PC, pending slot, operands and address registers. The bus must reject faulting writes before changing memory. |

For replay, snapshot the entire [Cpu](registers.omg), including `in_slot` and `target`, together with the board. A branch and its slot are separate calls. Timer interrupts are accepted before the next fetch, after the branch slot has retired. When a vector fetch fails the saved interrupt state remains available for retry.

## Timers and interrupts

After advancing guest time, call `|timer|::advance(@mutable cpu.tmu, pck)` with elapsed peripheral clock ticks. The [three timers](timer.omg) share a continuously running prescaler. They latch underflow on the decrement following zero, reload from TCOR and retain the underflow flag until cleared. The [interrupt controller](interrupt.omg) applies IPRA priority and SR masking, saves SPC, SGR and SSR, selects the privileged bank and vectors to VBR + 0x600. RTE restores the effective bank before its slot executes. The slot fetch remains privileged.

The SH7750 model accepts internal Pck sources. RTC and external timer clocks, input capture, external interrupt requests and NMI transitions are unimplemented. The NMI input is modeled as low. Unsupported timer widths and unsupported clock selections stop execution before committing the transfer. The caller controls Pck timing. No pipeline or interrupt latency is added. See chapters 12 and 19 of the [Renesas SH7750 hardware manual](https://www.renesas.com/en/document/mah/sh7750-sh7750s-sh7750r-group-users-manual-hardware).

## Instruction coverage

- [Control flow](branch.omg) implements BT, BF, BT/S, BF/S, BRA, BSR, BRAF, BSRF, JMP, JSR and RTS. Both outcomes of a delayed conditional branch execute a slot.
- [Memory](memory.omg) handles MOV.B/W/L via register indirect, predecrement, postincrement, indexed, displacement, GBR and PC-relative forms as applicable. It also handles STS.L and LDS.L for PR, MACH, MACL, FPUL and FPSCR. Register updates occur after successful bus completion.
- [Integer operations](integer.omg) include immediate and register MOV, MOVA, MOVT, ADD and SUB with carry/overflow variants, NEG, NEGC, DT, integer comparisons except CMP/STR, TST, AND, OR, XOR, NOT, SWAP, XTRCT, extensions, fixed shifts, rotates, CLRT, SETT, NOP and register transfers for PR, GBR, MACH, MACL, FPUL and FPSCR. Transfers to and from the FPU system registers stop as unsupported when SR.FD is set.
- [Control registers](control.omg) implements register LDC/STC for SR, VBR, SSR, SPC, DBR and the inactive bank. R0–R7 switch banks on SR writes. SH7750 longword CCR accesses use the low 29 address bits with translation disabled. The stored mode flags survive snapshots. Invalidation command bits read back as zero. MMUCR exposes control fields while translation is disabled. The invalidate command reads back as zero. A write enabling translation stops as unsupported before changing CPU state. Cache data, cache RAM mode and update hazards remain unmodeled.
- Future work includes memory forms of privileged instructions, other exceptions and interrupt sources, caches, MMU, variable shifts, multiplication, division, FPU, peripheral registers and cycle timing. Avoid treating an unsupported opcode as a hardware illegal instruction.

## Evidence

The [Renesas SH-4 Software Manual, revision 6.00](https://www.renesas.com/ja/document/mas/sh-4-software-manual?r=1055161) describes control registers in sections 2–4, slot exceptions in section 5 and the instruction tables in section 7. The [tests](tests.omg) use hand-encoded programs and a little-endian bus. They check register and memory expectations, branch targets, retry after faults and replay from inside a copy loop.

```sh
omega build --offline --compare-tests --build-dir build/sh4 processors/sh4/build.omg
```

The tests compare the Omega interpreter and native execution. Physical SH-4 traces and platform firmware remain untested.
