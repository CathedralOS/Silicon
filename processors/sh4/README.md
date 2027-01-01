# SH-4 interpreter

Start at [sh4.omg](sh4.omg) for instruction retirement and [registers.omg](registers.omg) for state. Follow [integer operations](execution/integer.omg), [branches](execution/branch.omg), [floating-point dispatch](floating/fpu.omg) or [memory access](memory/memory.omg). [Exceptions](execution/exception.omg) and [interrupts](interrupt.omg) are separate paths. Board-facing peripheral imports stay beside the driver.

`silicon_sh4` executes a subset of the SH-4 ISA one instruction at a time. This package depends only on [Silicon core](../../core). The board supplies a static [HardwareBus](../../core/bus.omg) implementation, the entry point, initial registers and a clock value.

## Integration

1. Add `processors/sh4` and `core` as dependencies of the board. Import `{silicon_sh4}/registers.omg` and `{silicon_sh4}/sh4.omg`.
2. Initialize `registers.create(entry)`. The general registers start at zero. Set the desired stack pointer in R15 and privilege in SR.MD. The on-chip timers start with their reset count and reload values. The constructor does not simulate the hardware reset sequence.
3. Call `|sh4|::step::<Board, BoardBus>(@mutable cpu, @mutable board, tick)`. It requests a 16-bit instruction at PC. Most instructions make at most one data access. TAS.B issues a locked read and write within the same step. The bus receives translated physical addresses for mapped pages and the original addresses for direct segments or disabled translation. It returns numeric values in the configured guest byte order. Use its fault field to reject accesses.
4. Inspect `Step.status` after every call. The result includes the fetched opcode, the address of the data transfer or instruction, and accumulated bus wait cycles. Data access starts at `tick + fetch.wait_cycles`. The sequential bus hint stays false. These timestamps are deterministic, with base execution and pipeline timing left to future work.

| Status | Effect |
| --- | --- |
| `Retired` | One instruction step committed, including any synchronous trap entry. A delayed branch leaves PC at the slot and records the destination. |
| `Unsupported` | An unimplemented or unknown encoding stopped execution at its PC. |
| `SlotIllegal` | A recognized forbidden slot operation stopped execution before a data transfer or register change. |
| `AccessFault` | An alignment, privilege or bus check failed. The CPU preserves PC, pending slot, operands and address registers. The bus must reject faulting writes before changing memory. |

For replay, snapshot the entire [Cpu](registers.omg), including `in_slot` and `target`, together with the board. A branch and its slot are separate calls. Timer, GPIO and DMAC interrupts are accepted before the next fetch, after the branch slot has retired. When a vector fetch fails the saved interrupt state remains available for retry.

## SH7750 exception events

The [event registers](execution/exception.omg) live in each CPU snapshot. Use aligned supervisor longword accesses to the P4 addresses below or their area 7 aliases (low 29 bits). Reads and writes use the same fields. Writing an event code does not invoke a handler.

| Register | P4 address | Mask | Hardware updates |
|---|---|---|---|
| TRA | `FF000020` | `3FC` | TRAPA immediate shifted left two bits |
| EXPEVT | `FF000024` | `FFF` | General exception or reset code |
| INTEVT | `FF000028` | `FFF` | Accepted interrupt code |

The direct-entry constructor starts these fields at zero. TRA and INTEVT have undefined reset values on hardware. EXPEVT reads zero on power-on reset and `0x20` on manual reset. The constructor does not synthesize the boot path or a previous exception.

With SR.BL clear, TRAPA retires at its original address, saves PC + 2 in SPC, SR in SSR and R15 in SGR, and records EXPEVT `0x160` and TRA. The CPU sets MD, RB and BL and selects VBR + `0x100` for the next fetch. It leaves INTEVT intact. Interrupts use the same context save with the current PC and offset `0x600`, leaving TRA and EXPEVT intact. A failed handler fetch retains the saved state.

RTE captures SPC, restores SR and selects the return bank before the delay slot. The slot uses the earlier instruction privilege and the restored data privilege. STC SR observes the restored value. TRAPA and loads into SR are illegal in a slot. A TRAPA with BL already set would require a manual reset of the CPU and peripherals. This interpreter stops as `Unsupported` before changing state in that case. Other faults retain the existing explicit stop behavior.

See the [SH7750 hardware manual](https://www.renesas.com/en/document/mah/sh7750-sh7750s-sh7750r-group-users-manual-hardware) sections 5.2–5.6, especially figure 5.1 and the unconditional trap description, and the [SH-4 Software Manual](https://www.renesas.com/en/document/mas/sh-4-software-manual?language=en) section 7. The [guest instruction tests](tests.omg) exercise a stack-based handler, replay from an RTE slot, fault retries, aliasing, register masks and independent DMA interrupt acceptance.

### Explicit illegal instruction delivery

When a caller identifies an illegal encoding, [exception.illegal_instruction](execution/exception.omg) saves the faulting PC with EXPEVT `0x180` or the delayed branch PC with EXPEVT `0x1A0`. It cancels the pending branch and enters VBR + `0x100`. BL and RTE delay slots refuse delivery without mutation. The caller decides which encodings to deliver. A generic `Unsupported` step can also indicate an unimplemented operation. See [SH-4 Software Manual §5.6.2](https://www.renesas.com/en/document/mas/sh-4-software-manual?r=1055171#page=129) for the limits on undefined encodings.

### FPU disable exceptions

SR.FD enables a decode exception on F-group instructions (except the undefined `0xFFFD`) and LDS, STS, LDS.L and STS.L for FPUL or FPSCR. Both step interfaces check FD after fetching the opcode and before operand translation, alignment checks or FPU side effects. The ordinary exception sets EXPEVT to `0x800` and saves the instruction address. In a delayed branch slot EXPEVT is `0x820` and SPC holds the branch address. The pending target is discarded so a handler can retry the branch.

A successful entry reports a `Retired` step at the instruction address. The CPU saves SR and R15, sets MD, RB and BL, and branches to VBR + `0x100`. TRA and INTEVT are unchanged. FD stays set in SR and SSR. The guest handler is responsible for enabling floating-point execution on return. When BL is set, manual reset is required. An exception in an RTE slot has undefined behavior. Both cases stop as `Unsupported` with the frame intact. The undefined opcode `0xFFFD` retains the ordinary unsupported instruction stop.

See the [Renesas SH-4 Software Manual, revision 6.00](https://www.renesas.com/en/document/mas/sh-4-software-manual#page=131), table 5.2, §5.6.2 (11)–(12), and the RTE restriction on page 117. [Instruction tests](tests.omg) exercise FLDI1, a paired pre-decrement store in a branch slot, register transfers, handler fetch failure and guest retry via RTE.

## SH7750 TLB programming

The [translation lookaside buffers](tlb.omg) live in `cpu.tlb` alongside PTEH, PTEL, TTB, TEA and PTEA. Use aligned supervisor longwords at `FF000000` plus offsets `00`, `04`, `08`, `0C` and `34` respectively. MMUCR is at offset `10`. These registers also use their low 29-bit area 7 aliases. The constructor clears the valid bits and chooses zero for undefined payloads.

The P4 arrays accept aligned supervisor longwords at the following bases. They have no physical aliases. All three views of an entry share the same storage. V occupies bit 8 in the address and first data views. UTLB D occupies address bit 9 and first data bit 2.

| Array | Index | Address | Data 1 | Data 2 |
|---|---|---|---|---|
| ITLB | Bits 9–8, 4 entries | `F2000000` | `F3000000` | `F3800000` |
| UTLB | Bits 13–8, 64 entries | `F6000000` | `F7000000` | `F7800000` |

Setting address bit 7 on a UTLB address write searches both arrays using the supplied virtual page number and PTEH.ASID. Shared pages and privileged single virtual mode ignore ASID. Each valid entry selects its own comparison size of 1 KiB, 4 KiB, 64 KiB or 1 MiB. A UTLB hit updates V and D. An ITLB hit alone updates V. A hit in both arrays refreshes the ITLB from the updated UTLB entry. Multiple matches within either array stop as `Unsupported` before either array changes.

Each successful UTLB array access advances MMUCR.URC once, wrapping at URB. Privileged LDTLB loads PTEH, PTEL and PTEA into the UTLB entry selected by URC without advancing it. MMUCR.TI invalidates every entry in both arrays and reads back as zero.

### Translation and exception entry

Setting MMUCR.AT enables the [SH7750 translator](mmu.omg) from the next access. Ordinary U0/P0 and P3 data requests search all 64 unified entries. Instruction fetches search the four instruction entries first. On a miss the hardware searches the UTLB and refills the least recently used instruction entry, dropping D, WT and PR0. Each UTLB lookup advances URC. ITLB access updates the six LRUI bits. A UTLB replacement by LDTLB leaves an existing ITLB entry intact. A shared page ignores ASID. SV suppresses the ASID check only for a privileged access.

The bus sees the 29-bit physical frame plus the page offset. Uncached mappings to area 7 can reach control registers, including from user mode when PR permits. P1 and P2 keep their direct bus aliases. P4 control accesses remain internal. Scalar and paired transfers retain the virtual address in the step report and in register updates. A physical bus failure still returns `AccessFault` with no register writeback. Lookup counters, LRUI and refills can already reflect that access.

With AT enabled, a recoverable translation or address exception saves the faulting virtual address in TEA and its page number in PTEH while preserving ASID. SPC records the instruction address, or the preceding branch for a slot. The CPU saves SR and R15, switches banks, sets MD, BL and RB and discards an outstanding branch. This committed exception entry consumes one `Retired` step, as for a floating-point trap. The original memory operation does not reach the bus. Guest code supplies the handler, page table and retry policy.

| Event | EXPEVT | Handler |
| --- | --- | --- |
| Miss on fetch or read, write | `040`, `060` | VBR + `400` |
| First permitted write with D clear | `080` | VBR + `100` |
| Protection on fetch or read, write | `0A0`, `0C0` | VBR + `100` |
| Address error on fetch or read, write | `0E0`, `100` | VBR + `100` |

Multiple matches and a blocked exception with BL set require reset. Both stop as `Unsupported` before replacing the saved exception context. The same explicit stop covers prohibited LRUI replacement states, cached control pages, P4 fetches and translated accesses to disabled on-chip RAM. Cache line data, speculative prefetch effects, PCMCIA attributes, translation latency and pipeline hazards are outside this model. AT clear preserves the original direct-access fault contract.

The [Renesas SH7750 hardware manual](https://www.renesas.com/en/document/mah/sh7750-sh7750s-sh7750r-group-users-manual-hardware) sections 3.2–3.6 and 5.6 specify the replacement algorithm, access checks and exception state. The [guest tests](tests.omg) include an SH-4 miss handler executing LDTLB and RTE, re-execution of a faulting branch slot, paired memory transfers, mapped control ports, first writes, user and supervisor mappings and physical bus failures.

See the [SH7750 hardware manual](https://www.renesas.com/en/document/mah/sh7750-sh7750s-sh7750r-group-users-manual-hardware) sections 3.2, 3.4, 3.5.3 and 3.7 and the [SH-4 Software Manual](https://www.renesas.com/en/document/mas/sh-4-software-manual) entry for LDTLB. The [array tests](tlb_tests.omg) check field masks, page comparisons, counter wrap and simultaneous hits. The [guest tests](tests.omg) exercise MOV.L `0x6422` at `0xF6000000`, privilege and width checks, LDTLB, invalidation and precise retry.

## Timers and interrupts

After advancing guest time, call `|timer|::advance(@mutable cpu.tmu, pck)` with elapsed peripheral clock ticks. The [three timers](timer.omg) share a continuously running prescaler. They latch underflow on the decrement following zero, reload from TCOR and retain the underflow flag until cleared. The [interrupt controller](interrupt.omg) applies IPRA and IPRC priorities and SR masking, saves SPC, SGR and SSR, selects the privileged bank and vectors to VBR + 0x600. RTE restores the effective bank before its slot executes. The slot fetch remains privileged.

Call `|interrupt|::drive_irl(@mutable cpu, asserted)` before a step when an external interrupt level changes. Bit n in the low nibble denotes IRLn driven low. Zero releases all four inputs. In encoded mode this mask is the priority (1–15), with INTEVT values from `0x3C0` down to `0x200`. With ICR.IRLM set, independent pins 0–3 have fixed priorities 13, 10, 7 and 4 on the SH7750. Higher priority wins and IRL precedes on-chip sources at a tie. A held request can retrigger after RTE and its slot. The CPU saves both the input state and the diagnostic acceptance count `irl_entries`, which includes entries where the vector fetch subsequently faults.

The SH7750 model accepts internal Pck sources. RTC and external timer clocks, input capture and NMI transitions are unimplemented. The NMI input is modeled as low. Unsupported timer widths and unsupported clock selections stop execution before committing the transfer. The caller controls Pck timing. No pin synchronization, pipeline or interrupt latency is added. See chapters 12 and 19, especially tables 19.3–19.5 of the [Renesas SH7750 hardware manual](https://www.renesas.com/en/document/mah/sh7750-sh7750s-sh7750r-group-users-manual-hardware).

## SH7750 serial interface with FIFO

[SCIF](scif.omg) lives in `cpu.scif`. Alongside the timer call, run `|scif|::advance(@mutable cpu.scif, pck)` with the same elapsed peripheral clocks. Snapshot the whole unit, including the shift register, FIFO cursors, remaining clocks and flag read history. For individual output bytes, sample the 64-bit `sent` counter and `last` byte after each advance of at most 288 clocks, the shortest frame. A larger interval still counts every completed frame but retains only the latest byte.

Use aligned supervisor accesses at `0xFFE80000` or `0x1FE80000` plus these hexadecimal offsets.

| Offset | Register | Access |
|---|---|---|
| 00, 08, 18, 20 | SCSMR2, SCSCR2, SCFCR2, SCSPTR2 | 16-bit read/write |
| 04 | SCBRR2 | 8-bit read/write |
| 0C, 14 | SCFTDR2, SCFRDR2 | 8-bit write only, read only respectively |
| 10, 24 | SCFSR2, SCLSR2 | 16-bit read and write zero after reading set flags |
| 1C | SCFDR2 | 16-bit read only |

The 16-byte transmit FIFO feeds a separate shifter. Each bit lasts `32 × (SCBRR2 + 1) × 4^CKS` clocks. At the first stop bit, the shifter can take the next byte or assert TEND if the FIFO is empty. Output completes after all stop bits. Clearing TE aborts an unfinished frame. The original SH7750 uses transmit triggers 7, 3, 1 and 0. Full FIFO writes are ignored. Reads from an empty receive FIFO yield deterministic zero for undefined data.

Call `|scif|::drive(@mutable cpu.scif, pins)` to set external RTS, CTS and RxD levels in bits 6, 4 and 0. Disconnected inputs default high. SCSPTR2 bit 0 samples RxD independently of the TxD output latch. Hardware flow control honors active-low CTS. Deliver a completed valid byte with `|scif|::receive(@mutable cpu.scif, byte)`. Only explicit input or guest loopback can fill the receive FIFO. Below the receive threshold, DR latches after 15 idle bit periods. Overrun blocks further input until acknowledged. RXI, overrun BRI and TXI share IPRC bits 7–4 and follow timer interrupts on equal priority.

This frame-level model omits line waveforms, sub-bit phase, parity and framing faults, breaks, DMA requests and external clocking. Selecting an external clock stops before modifying SCSCR2. Configure format and baud with TE and RE disabled. See the [Renesas hardware manual, revision 7.02](https://www.renesas.com/en/document/mah/sh7750-sh7750s-sh7750r-group-users-manual-hardware) sections 16.1–16.5 and table 19.5. [Serial tests](scif_tests.omg) exercise 8N1 and 7E2 timing, replay, loopback, overrun and flow control. [Guest tests](tests.omg) include MOV.W `0x2021` at SCSPTR2, access faults and interrupt arbitration.

## SH7750 GPIO

[Port state](gpio.omg) is part of `cpu.gpio`. This direct-entry model assumes the pin mux is configured for GPIO. The board owns the external pin levels. To drive A8 low and A9 high, leaving other pins released, import `{silicon_sh4}/gpio.omg` and call

```omega
|gpio|::drive_a(@mutable cpu.gpio, 0x0300u32, 0x0200u32);
let pins: u32 = |gpio|::read_a(@cpu.gpio);
```

Each call replaces that port's drive mask and levels. `drive_b` and `read_b` use bits 0–3 for pins 16–19. Every two-bit control field selects input (bit 0 clear) or output (bit 0 set). Bit 1 disables the input pull-up. Driven inputs take their external values. A released input reads high with its pull-up enabled and deterministically low if floating. Outputs read back the data latch. Writing data while in input mode updates the latch for a later direction change.

| Register | P4 address | Width | Writable bits |
| --- | --- | --- | --- |
| PCTRA | `FF80002C` | 32 | 31–0 |
| PDTRA | `FF800030` | 16 | 15–0 |
| PCTRB | `FF800040` | 32 | 7–0 |
| PDTRB | `FF800044` | 16 | 3–0 |
| GPIOIC | `FF800048` | 16 | 15–0 |

Area 7 aliases use the low 29 address bits. Guest access requires supervisor mode and the specified width. A new CPU initializes the two hardware-undefined output latches to zero. Calling `gpio.power_on` on existing state resets the controls and GPIOIC to zero while retaining both latches and the external wiring. A manual reset leaves port state intact.

GPIOIC selects active-low input levels on port A. GPIOI uses IPRC bits 15–12 and event `0x620`. It wins ties against TMU channels. Level changes are sampled at instruction boundaries. The model omits electrical contention, pin multiplexing and synchronization latency. See [Renesas SH7750 hardware manual](https://www.renesas.com/en/document/mah/sh7750-sh7750s-sh7750r-group-users-manual-hardware) sections 18.1.4 and 18.2.1–18.2.5 and table 19.5. [Port tests](gpio_tests.omg) cover direction, pull-ups, external drive masks, held levels and reset.

## SH7750 DMA controller

The four-channel [DMAC](dmac.omg) lives in `cpu.dmac`. The guest uses aligned supervisor longword accesses at `0xFFA00000 + channel * 16` or the area 7 alias starting at `0x1FA00000`. The operation register is at `0xFFA00040`. A new CPU starts CHCR and DMAOR at zero and chooses zero for the hardware-undefined source, destination and count. Preserve the complete unit in snapshots, including status-read history and a pending burst.

| Offset within channel | Register | Ordinary writable mask |
|---|---|---|
| 0 | SAR | `FFFFFFFF` |
| 4 | DAR | `FFFFFFFF` |
| 8 | DMATCR | `00FFFFFF` |
| 12 | CHCR0, CHCR1 | `FF0FFFF5` |
| 12 | CHCR2, CHCR3 | `FF0AFFF5` |

DMAOR accepts mask `00008301`. CHCR.TE and DMAOR.AE/NMIF clear only when software writes zero after reading the corresponding flag set. A programmed count of zero encodes 16,777,216 units. The DMAC interrupt group uses IPRC bits 11–8. Pending transfer-end requests require TE and IE. Channels 0 through 3 precede the address-error request within this group.

### Board integration

Import `{silicon_sh4}/dmac.omg`. The API models the SH7750 external single-address channel 0 request with DTR ID 00, MD 01 and SZ 100 (edge-triggered burst of 32-byte units). In on-demand mode CPU stores cannot program channel 0. The device supplies its initial control, direction, count and memory address.

1. `|dmac|::ddt_ready(@cpu.dmac)` checks DDT and master enable, AE/NMIF and whether the channel already has a burst. The request itself supplies DE and clears TE.
2. `|dmac|::request_blocks(@mutable cpu.dmac, address, to_memory, blocks)` accepts 1–255 blocks. Set `to_memory` for device-to-memory traffic. An unaligned or area 7 starting address latches AE. A request crossing into area 7 falls outside this API. Leave unsupported requests stopped. Only bits 28–0 drive the external address bus.
3. Before each block, check `cpu.dmac.bursting` and `|dmac|::enabled(@cpu.dmac, 0u64)`. The board must complete the actual transfer. Only then call `|dmac|::commit_block(@mutable cpu.dmac, address, to_memory)` using the current full SAR0 or DAR0. A mismatched address or direction, suspended channel or duplicate acknowledgement returns false without progress. An accepted block advances the memory address and decrements the count. The last sets TE and preserves DE. The request sets IE to zero.

For DDT requests on software-programmed channels 1–3, `output(@cpu.dmac, channel)` exposes the current SAR and remaining block count. This path supports CHCR `0x12C1` or `0x12C5` with incrementing source, 32-byte bursts to an external device and optional end interrupt. Zero returned blocks means unavailable, including unsupported modes, misalignment, Area 7 and concurrent channel 0 requests. After moving a backed, contiguous span without intervening CPU activity, call `commit_output(@mutable cpu.dmac, channel, original_sar, blocks)`. The commit advances SAR, decrements DMATCR and sets TE on the final block. It rejects an empty, excessive or Area 7 crossing span. DAR is unused. The [worked example](https://segaretro.org/images/7/78/DreamcastDevBoxSystemArchitecture.pdf#page=60) exercises 1,024 blocks starting at `0x0C400000`.

The processor performs no autonomous bus transactions. Guest writes record configuration only. Auto-request transfer execution, other DTR formats, request queues, NMI transitions, peripheral triggers, arbitration and bus timing remain unimplemented. Clearing DME pauses an active burst. Leaving DDT mode abandons it without asserting TE. [Tests](dmac_tests.omg) cover the register file and explicit block accounting. The [instruction tests](tests.omg) cover aliases, faults and interrupt priority. See the [Renesas hardware manual, revision 7.02](https://www.renesas.com/en/document/mah/sh7750-sh7750s-sh7750r-group-users-manual-hardware) sections 14.2, 14.3.1 and 14.5.2–14.5.3, and table 19.5.

## Instruction coverage

- [Control flow](execution/branch.omg) implements BT, BF, BT/S, BF/S, BRA, BSR, BRAF, BSRF, JMP, JSR and RTS. Both outcomes of a delayed conditional branch execute a slot.
- [Memory](memory/memory.omg) handles MOV.B/W/L via register indirect, predecrement, postincrement, indexed, displacement, GBR and PC-relative forms as applicable. It also handles STS.L and LDS.L for PR, MACH, MACL, FPUL and FPSCR. Register updates occur after successful bus completion.
- [Integer operations](execution/integer.omg) include immediate and register MOV, MOVA, MOVT, ADD and SUB with carry/overflow variants, NEG, NEGC, DT, integer comparisons including CMP/STR, TST, AND, OR, XOR, NOT, SWAP, XTRCT, extensions, fixed shifts, SHAD, SHLD, rotates, CLRT, SETT, NOP and register transfers for PR, GBR, MACH, MACL, FPUL and FPSCR.
- [Products and division](execution/arithmetic.omg) support MUL.L, MULS.W, MULU.W, DMULS.L, DMULU.L, CLRMAC, DIV0S, DIV0U and DIV1. Single-width products preserve MACH. DIV1 shifts in T and performs one add or subtract using the previous Q and M, including when both operands use the same register. The guest controls the iteration count and handles exceptional divisors. Tests include a 32-step unsigned quotient and signed carry cases. See the [SH instruction reference](https://shared-ptr.com/sh_insns.html) for the instruction definitions.
- [Control transfers](execution/control.omg) support register and stack forms of LDC and STC for SR, GBR, VBR, SSR, SPC, DBR and the inactive bank. STC and STC.L can also read SGR. A faulting STC.L or LDC.L leaves the stack pointer and target register unchanged. R0–R7 switch banks on SR writes. SH7750 longword CCR accesses use the low 29 address bits with translation disabled. The stored mode flags survive snapshots. Invalidation command bits read back as zero. Cache line data and update hazards remain unmodeled.
- [Floating-point transfers](floating/fpu.omg) implement FRCHG, FSCHG, FLDI0/1, FSTS, FLDS and register FMOV. [Memory](memory/memory.omg) handles 32-bit FMOV.S and optional 64-bit paired FMOV loads and stores with indirect, indexed, postincrement and predecrement addressing. A fault leaves the base register, destination and pending branch intact.
- [Single-precision arithmetic](floating/single.omg) implements FADD, FSUB, FMUL, FDIV, FMAC, FLOAT, FTRC, FCMP/EQ and FCMP/GT. [FPU dispatch](floating/fpu.omg) applies the active register bank and exception settings.
- [FSQRT](floating/root.omg) computes a single- or double-precision square root with integer arithmetic. [FSRRA](floating/reciprocal_root.omg) approximates the reciprocal square root in single precision.
- [Double-precision FADD, FSUB, FMUL and FDIV](floating/binary64.omg) use both words of each DR and round the result once.
- Future work includes other exceptions and interrupt sources, cache data, multiply-accumulate, additional floating-point operations, peripheral registers and cycle timing. Avoid treating an unsupported opcode as a hardware illegal instruction.

### Test and set

[TAS.B @Rn](sh4.omg) checks byte-store permissions once, purges a matching cacheable operand line and reads a byte at Rn. It writes that byte with bit 7 set, even if the byte already had that bit set. A successful write commits T according to whether the entire original byte was zero. Any byte address is aligned. A dirty hit that requires write-back, P4 and modeled on-chip register aliases stop as unsupported. See [Renesas SH-4 Software Manual §9.99](https://www.renesas.com/en/document/mas/sh-4-software-manual#page=422).

The board must give the CPU exclusive access during a step. The interpreter makes consecutive byte callbacks on the same bus, adding the read wait count to the write timestamp. It cannot arbitrate with a master running inside a bus callback or on a second thread. A failed read suppresses the write. A bus fault preserves T, PC and any pending branch. An earlier cache purge or a device read with side effects remains observable. The [tests](tests.omg) include odd addresses, branch-slot retry, MMU permissions, cacheability and both scalar and paired entry points.

### Store queues

[Store queues](store_queue.omg) live in `cpu.queues`. Save both 32-byte lines, their initialized masks and QACR registers with the rest of the CPU. The [SH7750 hardware manual §§4.2 and 4.7](https://www.renesas.com/en/document/mah/sh7750-sh7750s-sh7750r-group-users-manual-hardware#page=195) specifies the addressing and protection rules. Stores in `0xE0000000–0xE3FFFFFF` select the queue by bit 5 and word by bits 4–2. A longword or aligned paired FMOV writes the buffer without touching the receiver. Reads and narrow transfers remain unsupported. QACR0 and QACR1 at `FF000038` and `FF00003C` and their area 7 aliases accept aligned longwords and retain bits 4–2.

Use `sh4::step_with_queues<Board, Bus, Pairs, Bursts>` with a [BurstBus](store_queue.omg) to execute PREF in the queue window. The receiver gets one aligned physical address, eight words in increasing address order, the current privilege and the guest timestamp after fetch. It must validate the full range or FIFO request before changing any state. A fault retains the virtual address in the report and allows retry of the same instruction, including in a branch slot. A successful PREF retains the queue for subsequent updates. The basic and paired bus interfaces cannot issue bursts and stop on a queue PREF.

For byte-backed little-endian receivers, `store_queue::write_le` writes the complete burst to a caller-selected offset. Short backing leaves all bytes unchanged. The receiver owns physical address translation, port selection and any device-specific bank mapping.

With the MMU off, QACR selects destination bits 28–26 and the PREF operand provides bits 25–5. With translation on, a store checks UTLB write permission and the dirty bit. PREF separately checks read permission and uses the current page translation. SQMD restricts user access in both modes. These operations bypass the cache. A translation exception leaves the queue intact, a deterministic choice where the SH7750 manual warns of possible corruption.

The [guest tests](tests.omg) cover TLB changes between fill and flush, ASID-independent direct mappings, both queues, register bank selection, partial initialization, faults and retry. By default PREF stops as unsupported until all words have been written once. The model transfers synchronously and excludes PCMCIA, power-down and pipeline errata.

For receivers with ignored packet fields, `step_with_queue_usage<Board, Bus, Pairs, Bursts, Usage>` also accepts a [BurstUsage](store_queue.omg) provider. Its read-only query receives the translated, aligned destination and the known first word. It returns a bit mask of required words, bit zero first. Return `0xFF` for memory, unknown formats and any device that consumes all lanes. Missing word zero or any required word stops PREF before a bus write. The bus still receives one complete burst with zero in unknown ignored lanes. Known lanes, the source queue and its initialized mask are preserved. The normal burst validator and fault ordering still apply.

### Performance counters

The [SH7750 monitor](pmc.omg) has two independent 48-bit counters in `cpu.pmc`. The [Linux SH7750 performance driver](https://github.com/torvalds/linux/blob/master/arch/sh/kernel/cpu/sh4/perf_event.c) identifies the register layouts and control bits. [KallistiOS](https://kos-docs.dreamcast.wiki/group__perf__counters.html) documents the event numbers and stop/resume behavior.

| Register | P4 address | Access |
|---|---|---|
| PMCR1, PMCR2 | `FF000084`, `FF000088` | Halfword read/write |
| PMCTR1H, PMCTR1L | `FF100004`, `FF100008` | Longword reads, upper 16 then lower 32 bits |
| PMCTR2H, PMCTR2L | `FF10000C`, `FF100010` | Longword reads, upper 16 then lower 32 bits |

The ordinary area 7 access checks apply, including permitted uncached user mappings through the UTLB. Both PMEN and PMST must be set to count. PMCLR is modeled as a write strobe. A single write such as `0xE004` clears and starts counting. Stopping preserves the value. Counts wrap modulo 2^48. Active selectors support operand cache reads (1), operand read misses (4), operand write misses (5), instruction misses (8) and combined operand misses (15). CLKF is retained and has no effect on these event counts. Activating another selector, including elapsed cycles, stops as unsupported.

Selector 1 counts one successful demand read through the enabled operand cache, whether it hits or misses. A paired FMOV read counts once. Instruction fetches, stores, line fills, cache maintenance, uncached mappings, register reads and failed transfers do not increment it. With selector 4 on one channel and selector 1 on the other, two loads from a cold line yield one miss and two accesses. This follows the [Linux SH7750 L1D event table](https://github.com/torvalds/linux/blob/master/arch/sh/kernel/cpu/sh4/perf_event.c#L85-L93) and [KallistiOS event definitions](https://kos-docs.dreamcast.wiki/perfctr_8h_source.html#l00092). The [mapped guest tests](tests.omg) program both channels through UTLB aliases and repeat the load after invalidation and restore.

Demand misses follow [SH7750 hardware manual §§4.2–4.4](https://www.renesas.com/en/document/mah/sh7750-sh7750s-sh7750r-group-users-manual-hardware#page=172). The effective address selects the 32-byte line, including OIX or IIX indexing. The translated address provides the physical tag. Successful cacheable fetches, loads and copy-back stores allocate on a miss. Write-through misses bypass allocation. This includes paired FMOV as one access. The model uses coherent memory, so a new line is clean even after a store. A software-programmed dirty operand line remains resident on conflict because its write-back cannot be simulated. There is no prefetch, speculative execution, pipeline or fill timing model. Counts describe demand traffic under these limits. [Guest tests](tests.omg) exercise mapped control writes, line hits, invalidation, replay, fault rejection and carry across both counter words.

### Operand cache RAM

Enabling CCR.OCE and CCR.ORA maps [two 4 KiB banks](memory/operand_ram.omg) at `0x7C000000` through `0x7FFFFFFF`. Address bits 11–0 select a byte. OIX selects the bank bit, normally bit 13 and bit 25 in index mode. See the [SH7750 hardware manual, sections 3.3.4 and 4.3](https://www.renesas.com/en/document/mah/sh7750-sh7750s-sh7750r-group-users-manual-hardware#page=175).

The little-endian interpreter handles byte, halfword, longword, paired FMOV and TAS.B accesses locally. They issue no external data transactions and consume no UTLB lookups. Instruction fetches from the window remain invalid. The bytes start at zero and travel with the CPU snapshot. The coherent model retains them separately from normal cache tags, with no data exchange on mode switches. [Guest tests](tests.omg) exercise stack traffic, restore, aliases, alignment and enable bits.

### Cache address arrays and operand cache instructions

Ordinary stores reach memory immediately. [Cache tags](memory/cache.omg) in `cpu.tags` track software programming and cacheable demand accesses. CPU data and instructions still come directly from the bus. The SH7750 P4 address arrays accept aligned privileged longwords. They have no physical aliases. The [Renesas hardware manual, revision 7.02](https://www.renesas.com/en/document/mah/sh7750-sh7750s-sh7750r-group-users-manual-hardware) specifies the arrays in sections 4.5.1 and 4.5.3 and CCR invalidation in section 4.2.

| Window | Index | Stored fields | CCR command |
|---|---|---|---|
| `F0000000–F0FFFFFF` | Bits 12–5, 256 entries | Tag 28–10 and V at bit 0 | ICI clears V |
| `F4000000–F4FFFFFF` | Bits 13–5, 512 entries | Tag 28–10, U at bit 1 and V at bit 0 | OCI clears U and V |

Reads use the index regardless of address bit 3. With bit 3 clear, writes replace the selected entry. With bit 3 set, a write changes flags only on a valid physical tag match. Reserved bits read as zero. The [guest tests](tests.omg) include MOV.L `0x2342` at `0xF4000000`, both highest entries, associative invalidation and independent CCR commands.

[MOVCA.L R0,@Rn](https://shared-ptr.com/sh_insns.html#MOVCA) stores one 32-bit word through the normal memory path. On a copy-back miss the operand tag allocates without a bus read. The coherent model preserves the other bytes of the line, which hardware leaves undefined on that miss. The [interpreter tests](tests.omg) cover R0 as the destination address, cache allocation, write-through misses and delayed-branch retry.

OCBI, OCBP and OCBWB perform privilege checks even on misses. OCBI discards a matching operand entry. OCBP invalidates a clean hit. A dirty hit requiring write-back stops as unsupported, including replacement through the address array. The F1 and F5 data windows also stop as unsupported. PREF issues no speculative device reads. PREF in the store queue window requires an explicit burst receiver. A failed operation preserves the instruction boundary, including an outstanding delayed branch.

See [SH-4 instruction descriptions](https://shared-ptr.com/sh_insns.html#OCBP) for cache misses and possible exceptions and [ST UM0341 table 44](https://www.st.com.cn/resource/en/user_manual/um0341-sh4-32bit-cpu-core-architecture---stmicroelectronics.pdf#page=173) for encodings. OCBI uses write permission, OCBP and OCBWB use read permission. The virtual index selects the line and the physical address supplies the comparison tag. This model excludes cache timing, stale instruction fetches and dirty line data.

### Floating-point register state

`cpu.fpr` holds the raw words of bank 0 at indices 0–15 and bank 1 at 16–31. FPSCR.FR selects the foreground FR bank. FRCHG or an LDS write changes the mapping without moving the stored words. FPSCR.SZ selects the register FMOV size. For a paired move the low selector bit chooses DR in the foreground bank or XD in the background bank. The even register holds the high word and the odd register holds the low word.

With the FPU enabled and FPSCR.PR set, FLDI0, FLDI1, FRCHG and FSCHG report an illegal instruction. In 32-bit mode `0xFFFB` saves FR15 below R15. The bank switch is `0xFBFD`.

### Paired FMOV memory access

Boards with an atomic eight-byte port can call `|sh4|::step_with_pairs::<Board, BoardBus, PairBus>(@mutable cpu, @mutable board, tick)`. Supply the existing scalar bus and a [HardwareBus64](../../core/bus.omg) implementation. With the FPU enabled, the original `step` entry point returns `Unsupported` on a paired memory transfer without accessing data.

With SZ set and PR clear, the processor requests one aligned `Doubleword64` data access with the zero-extended SH-4 address. The board must validate the entire transfer before changing any storage or device state. The lower 32 bits of the bus value carry the guest longword at A, the upper 32 bits the longword at A + 4. This places the even FR at the lower address in both byte orders. A little-endian board can directly use a little-endian 64-bit memory access. Each longword uses guest byte order. The pending eight-byte base adjustment and both registers commit only on success.

P4, internal devices and the reserved PR/SZ combination remain unsupported for paired transfers. Alignment and access errors retain the existing explicit fault behavior. See the [Renesas SH-4 Software Manual](https://www.renesas.com/en/document/mas/sh-4-software-manual) sections 2.5, 5.6.2, 6.6.2, 7.1 and 9.37–9.38. The [guest tests](tests.omg) exercise `0xF40A`, both banks, address wrap, delay-slot retry, faulting reads and writes and refusal on the scalar bus.

FNEG toggles the sign bit and FABS clears it. Both preserve the rest of the register, including NaN payloads and denormals, and leave FPSCR and SR untouched. With PR set, only the high word of the selected DR changes. An odd selector or the reserved combination of PR and SZ stops as `Unsupported` in this mode.

### Single to double conversion

[FCNVSD](floating/widen.omg) widens the single-precision bit pattern in FPUL into a double-precision register in the current FR bank. The instruction requires PR set, SZ clear and an even selector. Normal numbers are exact in either supported rounding mode. The even register receives the upper 32 bits and the following register receives the lower 32 bits. FPUL and SR.T are unchanged on success.

Signed zeros and infinities keep their signs. With DN set, a denormal becomes signed zero. With DN clear it raises E. Quiet NaNs convert to `0x7FF7FFFFFFFFFFFF`. Signaling NaNs raise V and produce the same quiet result when V is masked. Each conversion replaces Cause and accumulates sticky flags. A trap preserves both words of the destination. The O, U and I enables have no effect on exact widening. Reserved modes and odd selectors stop as `Unsupported`.

See the [Renesas SH-4 Software Manual](https://www.renesas.com/en/document/mas/sh-4-software-manual#page=286), §§2.5, 6.2, 6.5 and 9.29. The [instruction tests](tests.omg) include both banks, minimum and maximum normal magnitudes, denormals, NaNs, sticky flags, disabled-FPU priority and delay slots.

### Double to single conversion

[FCNVDS](floating/single.omg) reads a double-precision register in the active bank and writes a single-precision result to FPUL. It requires PR set, SZ clear and an even selector. The integer conversion retains guard, round and sticky bits through alignment. It rounds once, either to nearest with ties to even or toward zero. A denormal input raises E when DN is clear and becomes signed zero when DN is set. NaNs produce `0x7FBFFFFF` with V for a signaling input. Signed zero and infinity preserve their signs.

Overflow sets O and I, returning infinity in nearest mode or the largest finite magnitude in truncation mode. Underflow is tested after rounding. A tie that rounds up to the smallest normal sets I alone. An exact subnormal result is representable with DN clear. Flushing a nonzero subnormal sets U and I. Any O, U or I enable requests a trap even on an exact result. E always traps and V traps when enabled. A trap leaves FPUL and the source pair intact.

The [Renesas SH-4 Software Manual](https://www.renesas.com/en/document/mas/sh-4-software-manual#page=283) covers the instruction in §9.28, the rounding boundary in §6.7.1 and the shared exception check on p. 202. The [value tests](single_tests.omg) cover rounding transitions and both NaN classes. [Guest tests](tests.omg) exercise the two conversion directions together, FPSCR flags, traps, delay slots and unsupported modes.

### Integer and double conversion

With PR set and SZ clear, [FLOAT and FTRC](floating/binary64.omg) use an even DR selector in the active bank. FLOAT normalizes the signed 32-bit integer from FPUL directly. All 32 input bits fit in the 53-bit significand, so there is no intermediate single-precision rounding. The implementation follows [SH-4 Software Manual §6.5](https://www.renesas.com/en/document/mas/sh-4-software-manual#page=149) and the exception list in §9.35 (p. 276) in treating this form as incapable of inexact. The general enable-I wording on p. 275 does not distinguish the two forms. The double form clears Cause and preserves Flags even with I enabled. This interpretation lacks an independent hardware trace.

FTRC truncates toward zero under either rounding mode. [§9.46](https://www.renesas.com/en/document/mas/sh-4-software-manual#page=325) sets asymmetric thresholds of +2147483648 and −2147483649. A negative fraction just below −2147483648 can still truncate into range. Invalid inputs raise V. With V masked, positive overflow returns 0x7FFFFFFF, and negative overflow or any NaN returns 0x80000000. With V enabled, trap entry leaves FPUL intact. [Boundary tests](binary64_tests.omg) cover the two endpoints. [Guest tests](tests.omg) exercise both banks, delay slots, exception flags and rejected encodings.

### Double-precision multiplication

[`FMUL DRm,DRn`](floating/binary64.omg) requires PR set, SZ clear and two even selectors. It reads both pairs in the active FR bank before writing either word. The product of two 53-bit significands fits exactly in a 128-bit integer. The final shift accounts for normalization and any subnormal alignment. RM 0 rounds to nearest with ties to even. RM 1 truncates toward zero. Overflow sets O and I and yields signed infinity or the largest finite magnitude, respectively.

DN flushes denormal inputs to signed zero. Tiny results are tested after rounding, including the boundary where a tie rounds to the smallest normal and sets only I. Exact subnormal outputs survive with DN clear. Flushing or producing a tiny inexact result sets U and I. A signaling NaN or zero times infinity raises V. The quiet result is `0x7FF7FFFFFFFFFFFF`. E always traps, V traps when enabled and any O, U or I enable requests a trap even on exact multiplication. Trap entry preserves both destination words.

With DN clear, a denormal input normally causes E after NaN checks. Two SH-4 exceptions to that rule appear in [§6.7.5, tables 6.3 and 6.6](https://www.renesas.com/en/document/mas/sh-4-software-manual#page=158). A denormal confined to the low word times infinity gives signed infinity. A denormal with a nonzero high fraction times a quiet NaN confined to the low fraction word causes E. [Value tests](binary64_tests.omg) check both operand orders. [Instruction tests](tests.omg) cover both banks, aliasing, trap state, unsupported selectors and slot retry. See also the [SH-4 manual §§6.2–6.5, 6.7.1 and 9.39](https://www.renesas.com/en/document/mas/sh-4-software-manual#page=312).

### Double-precision addition, subtraction and division

[FADD, FSUB and FDIV](floating/binary64.omg) read both words of the paired sources before committing a result. The precision, bank, trap and encoding rules match double FMUL. An enabled divide-by-zero exception traps only on a reported Z. An invalid operation traps when V is enabled. A trap leaves the destination pair untouched.

Addition and subtraction align the smaller magnitude with guard, round and sticky bits. Near cancellation preserves all input bits through normalization. Division generates quotient bits from an integer remainder. For tiny results it reduces the quotient precision before rounding. All four arithmetic operations share one final rounding step. This model does not simulate instruction latency.

The special cases follow the [SH-4 Software Manual §§6.7.5, 9.26, 9.30 and 9.45](https://www.renesas.com/en/document/mas/sh-4-software-manual). With DN clear, the low-word-only denormals and quiet NaNs in tables 6.3–6.5 need distinct handling. For example, a low-word-only denormal divided by zero returns signed zero on this profile. A larger denormal divided by zero raises Z. The [boundary tests](binary64_tests.omg) cover those cases, ties, carry into the smallest normal and cancellation. [Guest tests](tests.omg) exercise a banked arithmetic sequence and delay-slot retry.

### Square root

[FSQRT](floating/root.omg) uses the selected FR bank, with an even selector and SZ clear required for a double. Each step takes two bits of the integer radicand and computes one root bit. The remaining fraction is exact. For integer floor root `q`, the midpoint squared exceeds `q² + q` by one quarter. Rounding to nearest therefore increments exactly when the remainder exceeds `q`. Rounding toward zero retains `q`. A nonzero remainder sets I.

The [SH-4 Software Manual §9.43](https://www.renesas.com/en/document/mas/sh-4-software-manual#page=318) specifies signed zero preservation, positive infinity passthrough and canonical quiet NaN results. Signaling NaNs and negative nonzero values raise V. With DN clear a positive denormal raises E and a negative one raises V. DN set flushes either to signed zero first. As specified in the instruction description, enabling I requests a trap even for exact results. Trap entry preserves the destination. [Guest tests](tests.omg) include exception flags, delayed branch retry and adjacent rounding boundaries. The instruction uses the core's functional stepping model without FPU pipeline timing.

### Double-precision comparison

With PR set and SZ clear, FCMP/EQ and FCMP/GT compare both words in each even DR pair in the active bank. Equal signed zeros compare equal and neither is greater. DN clear preserves subnormal operands. DN set flushes them to signed zeros before comparison. A quiet NaN is unordered for equality and invalid for greater-than. A signaling NaN is invalid for either test.

Only SR.T changes in the integer status register on success. A masked invalid comparison clears T. An enabled invalid exception saves the old T bit in SSR before vectoring. See [SH-4 Software Manual §9.27](https://www.renesas.com/en/document/mas/sh-4-software-manual#page=279), [comparison logic](floating/binary64.omg) and [instruction tests](tests.omg).

### SH7091 matrix transformation

[FTRV XMTRX,FVn](floating/transform.omg) selects FV0, FV4, FV8 or FV12 in the foreground bank. Each destination lane `i` takes the inner product of the original four vector words with XF`i`, XF`i+4`, XF`i+8` and XF`i+12` in the opposite bank. FPSCR.FR exchanges these banks. SZ does not alter the operation. The [SH instruction reference](https://shared-ptr.com/sh_insns.html) describes the encoding and the loss of precision during multiplication and alignment.

The [measured SH7091 model](https://gist.github.com/skmp/4bd7b38149fc455978b5104201573236) supplies the bit-level behavior under the [MIT license](FSCA-NOTICE.md). Each row feeds its matrix words into the recoder of the [shared integer multiplier](floating/approximation.omg). Products with a biased exponent sum of 75 or less drop out. Each remaining 28-bit magnitude shifts down to the largest product exponent with truncation. The signed sum then [rounds once](floating/single.omg) to nearest-even or toward zero. DN clear admits subnormal operands without a scalar FPU error. DN set treats them as zero. Exact cancellation yields positive zero. Multiple like-signed infinite products take the sign of the first term, including when that term is finite.

Finite rows request I, with U for zero or tiny results and O on overflow. Invalid products request V. The processor combines all row causes and updates sticky flags once. Any V, O, U or I enable requests a trap even in the absence of that cause. The four destinations remain intact on a trap. With PR set, the measured profile preserves both the vector and FPSCR while still checking those enables. Reserved rounding modes and traps blocked by BL or a delay slot retain the existing unsupported stop.

[FIPR FVm,FVn](floating/transform.omg) uses the same inner product with two foreground vectors. FVn supplies the recoded operand and only its fourth word changes. Both operands are read before that write, including when the selectors match. Following the [SH7091 measurements](https://gist.github.com/skmp/4bd7b38149fc455978b5104201573236), O, U and I enables always request a trap in single precision. V requires an invalid operation. With PR set, only I can trap and both FPSCR and the destination are preserved.

[Instruction tests](tests.omg) cover all four selectors, both register banks, rounding, mixed exceptions, in-place rotation and delay-slot retry. A local Omega checker using a separate fourteen-row multiplier agreed on 131,072 generated instruction cases and 242 supported inputs from [SingleStepTests](https://github.com/SingleStepTests/sh4/tree/48975cb1a9569abb5a0cba587013ea54edf79100). The Reicast-derived expected words agreed on all four lanes for 80 of 114 nearest and 11 of 128 truncation cases. Its 500 records leave FPSCR unchanged and include 258 reserved rounding inputs. These comparisons use the published model without a new hardware capture.

### SH7091 reciprocal square root

[FSRRA FRn](floating/reciprocal_root.omg) selects the active bank and uses the [same fixed-point multiplier](floating/approximation.omg) as FSCA. The unbiased exponent selects one of two sets of 17 nodes. A cubic at the nearest node supplies an approximation on a 2^-26 grid. The integer conversion rounds once before exponent adjustment. The coefficients and special cases follow the [measured SH7091 model](https://gist.github.com/skmp/4bd7b38149fc455978b5104201573236/29f17b480213f063c6db998ecba5745d3f4ad4b3) under the [MIT license](FSCA-NOTICE.md).

Every positive normal sets I, including exact powers of four. Signed zero produces signed infinity with Z. With DN clear, positive subnormals request an FPU error and negative subnormals raise invalid. DN set treats either as signed zero. Positive infinity produces zero. The inexact enable requests a trap even for inputs without an inexact cause. In PR mode the register and FPSCR stay unchanged, with the I-enable trap still effective. Reserved rounding modes and blocked or delay-slot traps retain the existing unsupported boundary.

[Scalar tests](single_tests.omg) check node boundaries and special values. [Guest tests](tests.omg) cover bank selection, traps and slot retry. The [published measurements](https://skmp.dev/blog/sh4-fpu/) distinguish the hardware approximation from host square root and division.

### SH7091 sine and cosine

[FSCA](floating/sincos.omg) interprets the low half of FPUL as one turn in 65,536 steps. The even register receives sine and the next register receives cosine. The [SH7091 instruction description](https://segaxtreme.net/resources/sh7091-priv-manual.232/) gives an absolute error limit of 2^-21 and specifies an inexact request even at angle zero.

The integer implementation uses the [published multiplier model and coefficient measurements](https://gist.github.com/skmp/4bd7b38149fc455978b5104201573236) by Stefanos Kornilios Mitsis Poiitidis. See the [model license](FSCA-NOTICE.md). It starts from the exact product and removes each low radix-4 digit's discarded columns. Two complementary nodes share a displacement and its quadratic and cubic arguments. After rotation by quadrant, the existing integer-to-single conversion rounds each fixed-point component once. Both zero crossings give positive zero. In truncation mode the positive peak is one float below 1.

In single precision the I cause replaces previous causes, the I flag accumulates, and enabling I traps before either destination is updated. With PR set, the measured behavior preserves FPSCR and the register pair while still honoring the I-enable trap. SZ does not select the bank. Reserved rounding modes, blocked traps and traps in a delay slot retain the interpreter's unsupported boundary.

The [guest tests](tests.omg) cover quadrants, bank selection, rounding, sticky flags and exception entry. A separate local sweep of every angle in both modes matched a second implementation of the published model. The largest observed absolute errors against a numerical reference were 1.121e-7 in nearest mode and 1.271e-7 toward zero. The 500 Reicast-derived records used nearest results even for truncation and left FPSCR unchanged. 128 of 128 nearest pairs and 59 of 123 truncation pairs matched those register values. The remaining 249 records used reserved rounding modes. These are model comparisons without direct hardware captures.


### Single-precision calculations

With FPSCR.PR clear, FLOAT interprets FPUL as a signed 32-bit integer. FTRC truncates FRm toward zero into FPUL regardless of RM. Out-of-range values raise V and saturate to the corresponding signed endpoint when masked. Both NaN classes map to the negative endpoint. Discarding fractional bits in FTRC never raises I.

FADD, FSUB, FMUL and FDIV use FRn as the left operand. FMUL retains the full 48-bit product and FDIV uses the exact integer remainder for the sticky bit. All four preserve guard, round and sticky bits until final rounding, either nearest with ties to even (RM 0) or toward zero (RM 1). SZ only affects transfers. The direct-entry constructor leaves FPSCR at zero. Boards modeling a hardware reset should supply the SH-4 reset value `0x00040001`.

- Setting DN flushes denormal operands to signed zero. Results round before flushing. Flushing a nonzero denormal result raises underflow and inexact. With DN clear, exact denormal results are representable and tiny inexact results set U and I. A denormal operand to a binary arithmetic operation raises E after checking for NaNs and FDIV's zero divisor cases. Comparisons can compare denormals directly.
- SH-4 signaling NaNs have fraction bit 22 set. NaN results use `0x7FBFFFFF`. FCMP/GT raises invalid on any NaN, while FCMP/EQ raises invalid only for signaling NaNs. Unordered comparisons clear T unless trapped.
- Each calculation replaces FPSCR.Cause and accumulates sticky flags. E always traps. Enabled V traps on invalid operations. Enabled Z traps on a finite nonzero dividend divided by zero. Enabling any of O, U or I for FADD, FSUB, FMUL, FDIV or FMAC, or I for single-precision FLOAT, requests a trap even for exact results. Trap entry preserves the destination, saves the faulting PC in SPC, sets EXPEVT to `0x120` and branches to VBR + `0x100`. The step reports `Retired` for this committed state transition.

Reserved rounding modes and arithmetic traps with BL set or inside a delay slot stop as `Unsupported` before changing state. Nontrapping slot calculations execute normally. These tests do not check cycle timing.

[FMAC](floating/fused.omg) multiplies FR0 by FRm and adds FRn before rounding once. The full 48-bit product retains its extended exponent until after the addition. For example, (1 + 2⁻¹²)² − (1 + 2⁻¹¹) gives 2⁻²⁴. A separate FMUL and FADD give zero. The [console cases](single_tests.omg) check [STILLBLEED Disc 2 cases 18–23](https://github.com/Recompost/STILLBLEED/blob/e609091ec4bb66de2bc57f9abb8cde47ce023314/dc-runtime/tools/dc_timing_probe/results/hw2_2026-12-06_vga.txt#L21-L26) and [Disc 3 EDGE words 31–36 and 84–89](https://github.com/Recompost/STILLBLEED/blob/e609091ec4bb66de2bc57f9abb8cde47ce023314/dc-runtime/tools/dc_timing_probe/results/probe3_edge_index.txt) against the [hardware report](https://github.com/Recompost/STILLBLEED/blob/e609091ec4bb66de2bc57f9abb8cde47ce023314/dc-runtime/tools/dc_timing_probe/results/hw3_2026-12-06_vga.txt). The published values establish result words only. For a negative zero product plus positive zero, the model follows the console's positive zero result and the special-case table in section 9.36. The pseudocode in that section gives a different sign.

See the [Renesas SH-4 Software Manual](https://www.renesas.com/en/document/mas/sh-4-software-manual) sections 5.6.2, 6.2–6.5, 9.25–9.27, 9.30, 9.35–9.36, 9.39–9.40 and 9.45–9.46. The [bit-pattern vectors](single_tests.omg) include half-step ties at 1 and 2²⁴, an exact difference of 2⁻¹⁴⁹, NaN precedence and signed FPUL limits. [Guest tests](tests.omg) include `0xF101` and `0xF32D`, register aliasing, sticky flags, saved exception state and slot retry.

Four result words in the FMUL and FDIV boundary tests follow [STILLBLEED's published Dreamcast measurements, section 3.2](https://github.com/Recompost/STILLBLEED/blob/main/docs/HARDWARE.md). With DN set, a tie just below the smallest normal number rounds to that number in nearest mode and flushes to zero in truncation mode. The expected FPSCR causes come from the manual.

## Evidence

The [Renesas SH-4 Software Manual, revision 6.00](https://www.renesas.com/ja/document/mas/sh-4-software-manual?r=1055161) describes control registers in sections 2–4, slot exceptions in section 5 and the instruction tables in section 7. The [tests](tests.omg) use hand-encoded programs and a little-endian bus. They check register and memory expectations, branch targets, retry after faults and replay from inside a copy loop. They also exercise both physical FPR banks, aliasing of DR and XD with raw words, matching GPR and FR register numbers on a stack transfer, illegal precision modes and dynamic shift counts at and beyond 32.

```sh
omega build --offline --compare-tests --build-dir build/sh4 processors/sh4/build.omg
```

The tests compare the Omega interpreter and native execution. Physical SH-4 traces and platform firmware remain untested.
