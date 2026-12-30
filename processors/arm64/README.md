# AArch64

`silicon_arm64` executes little-endian A64 instructions over
[`HardwareBus64`](../../core/bus.omg). The caller supplies the board and
all memory. No host services are used by the processor.

Start at [cpu.omg](cpu.omg) for fetch, retirement and exception ordering.

- For register instructions follow [integer](execution/alu.omg), [floating-point](execution/fp.omg) or [SIMD](execution/simd.omg) execution.
- For a load or store follow [operand decoding](memory/memory.omg) and [the TLB](memory/tlb.omg) into [translation](memory/mmu.omg). The CPU driver handles partial bus transfers.
- For an interrupt follow [system registers](system/system.omg) and [timers](system/timer.omg) back to the driver. [Checkpoints](checkpoint.omg) preserve the architectural state.

```omega
use {silicon_arm64}/cpu.omg;

mutable state: |cpu|::Cpu = |cpu|::create(entry);
let stop: |cpu|::Exit = |cpu|::run::<Board, Bus>(@mutable state, board, budget);
```

The budget counts attempted instructions. `step` attempts one. `Exit::Budget`
indicates completion. WFI retires before returning `Waiting`. BRK, HLT,
SVC and HVC expose their immediate and stop at the original PC.
Unsupported encodings report the raw word. An unaligned PC stops before
fetch. The board handles mapped MMIO in ordinary data cycles. On a
`BusFault`, inspect the failed access and store value. Register updates
and writeback are deferred until all data cycles succeed. `completed`
counts prior data transactions in the same instruction, including partial
byte transfers between disjoint frames. Avoid blindly retrying a
side-effecting transaction.
Timing is one cycle per fetch attempt plus reported bus waits.

## RAM windows

`run_ram_window(cpu, ram, base, limit)` is an optional fast path for
contiguous zero-wait RAM. Call it only when the board can skip individual
bus observations, with pending interrupts checked and the limit bounded
by the next timer, DMA, input or other device event. Convert the returned
step count to device and timer ticks at the board's configured ratio.
A zero count leaves the CPU
and RAM unchanged. Use ordinary `step` for the next instruction in that case.

The window reuses the difference between the PC and the RAM offset until
the PC leaves its 4 KiB page. The physical RAM range must fit in the
64-bit address space without wrapping. Each fetch checks alignment and
the full instruction span, including when RAM ends partway through a page.
The CPU decodes instructions from current memory. Enabled FP and SIMD register
operations can execute here. Scalar and paired transfers contained in
one page include vector registers up to Q. Ordinary transfers can be
unaligned with the MMU enabled and SCTLR_EL1.A clear. Acquire, release
and exclusive accesses must be naturally aligned. For an exclusive
pair the required alignment is the combined size. The monitor tracks
the physical address and width across windows. HINT
encodings with no effect in this profile can retire in the window.
It stops before WFI, translation misses, MMIO, other system instructions, exceptions,
alignment faults, FP access traps, vector structure transfers
or unsupported encodings.
Both halves of a pair must fit the RAM slice before any write, including
register writeback. Stores clear the exclusive reservation.
For ordinary X-register pairs the window directly handles signed
offsets, pre-index, post-index and non-temporal modes. It checks for
overlapping writeback and duplicate load destinations first. Signed
word, vector and exclusive pairs still use the full transfer decoder.

The bus and RAM paths share the same scalar decoder. It keeps shifted
logical and arithmetic operands in registers through execution, checks
the W-form shift range and distinguishes arithmetic shifts from the
reserved rotate encoding in ADD and SUB. Both paths handle conditional
select, multiply-add/subtract and halfword moves directly. A differential
guest checked the result and NZCV of 7,072 scalar operations against
QEMU, including all shift amounts and conditional-select truth tables.

`run_mapped_window(cpu, ram, base, limit)` extends this path to TLB
misses when the board also permits zero-wait page table reads from
the same slice. It reuses the regular page walker and stages at most
two cache fills per instruction. If a descriptor lies outside RAM,
permissions fail or the instruction needs the bus, the window undoes
those fills and returns at that instruction. The board observes no
speculative MMIO. As with `run_ram_window`, advance clocks by the
returned count and use `step` when the count is zero.

For forward byte copies, the window recognizes `LDRB`, `STRB`, `ADD #1`,
`CMP`, `B.NE` loops with a shared index. It also handles the four-instruction
form where `STRB [Xd],#1` advances the destination and the next load
reads `[Xd,Xoffset]`. The latter occurs during AArch64 EDK2 startup.
It can complete eight or more iterations together when both translations
are available and no store can overwrite a loop instruction. Groups
stop at page boundaries and the remaining step budget. They stream
words in ascending address order so later loads see earlier writes.
When the destination starts one to seven bytes after the source, the
window keeps byte-by-byte execution. Each byte costs four or five guest
instructions and cycles according to the loop. Partial iterations
still run instruction by instruction. Use ordinary
`step` to trace individual fetches, loads and stores.

## Execution profile

The core has X0–X30, SP, PC and architectural NZCV bits.
W writes zero-extend. Register 31 selects SP or zero according to the
encoding. Integer support includes wide moves, ADR/ADRP, add/subtract
and carry, logical immediates and shifts, bitfields, extract, conditional
select, bit reversal, leading-bit counts, multiply-add/subtract,
widening and high-word products, division, branches, calls and returns.
Scalar loads/stores include signed extensions, literal, register and
immediate addressing, pre/post-indexing and pairs. LDTR and STTR use EL0
permissions while preserving the issuing EL for exceptions. SCTLR_EL1 enables
data and stack alignment checks. Constrained overlapping writebacks are refused.
Prefetch hints have no bus side effects. WFE can return immediately.

The core exposes FP and Advanced SIMD to let an OS manage the vector
register file. Support is partial. Implemented operations include
scalar and paired transfers up to Q, LD1 through LD4 and ST1 through ST4
in the single and multiple structure forms, LD1R through LD4R,
integer lane moves, bitwise logic,
MOVI, MVNI, widening shifts, REV, EXT, UZP, TRN, ZIP, TBL, TBX, PMUL,
per-lane variable shifts, immediate shifts including signed and unsigned
shift-right with rounding or accumulation or both, SHRN, XTN, ADDHN, SUBHN,
RADDHN, RSUBHN, MUL, MLA, MLS, widening SMULL, UMULL, SMLAL, UMLAL,
SMLSL and UMLSL with either source half,
ADD, SUB, widening add and subtract, CNT, ADDV, CMEQ, CMHI, CMHS, CMTST, CMGT, CMGE,
CMLE and CMLT against zero, scalar and vector ADDP, ABS and NEG,
SADDLV, UADDLV, SMAX, SMIN, UMAX,
UMIN, their pairwise and reduction forms, SRI, SLI,
and bit-preserving FMOV between
register files. CPACR_EL1.FPEN gates access to V0–V31, FPCR and FPSR.
Scalar S and D operations include add, subtract, multiply, negated multiply,
divide, square root, fused multiply-add/subtract, comparisons, conditional
selection, FMIN, FMAX, FMINNM, FMAXNM, FCVT between precisions, SCVTF,
UCVTF, FCVTZS and FCVTZU. The numeric min/max forms ignore a lone quiet
NaN but preserve the invalid-operation exception on signaling NaNs.
Both scalar precisions also support FABD. Vector FADD, FSUB, FABD,
FMUL, FDIV, FMLA, FMLS, FMIN, FMAX, FMINNM and FMAXNM use the same
floating-point rules for two or four S lanes or two D lanes. FPSR
accumulates exceptions from all active lanes.
FABS, FNEG and FSQRT support the same vector shapes. Scalar and vector
FCMEQ, FCMGE, FCMGT, FACGE and FACGT produce per-lane all-ones or
zero masks without changing NZCV. The zero-operand compares include
FCMLE and FCMLT. Unordered comparisons return zero.
SCVTF, UCVTF and the FCVTNS/U, FCVTPS/U, FCVTMS/U, FCVTAS/U and
FCVTZS/U families support unscaled integers in general registers
or in S, D, 2S, 4S and 2D SIMD forms. FMOV immediate accepts the
same floating-point shapes. FRINTN/P/M/Z/A/X/I round in
floating point, preserving signed zero and reporting inexact for FRINTX.
Arithmetic uses nearest-even rounding with gradual underflow or
`FPCR.FZ`. In flush mode, denormal floating-point inputs become signed
zero and set FPSR.IDC. Tiny results flush before rounding and set
FPSR.UFC. Bitwise moves and integer inputs preserve their bits.
FPSR also tracks invalid operations, divide-by-zero, overflow and
inexact results. Other SIMD operations and LSE atomics remain unsupported.

Contiguous LD1 and ST1 transfer up to four SIMD registers in 64-bit
bus cycles. Single-lane and interleaved structures use one bus
access per element. Register
lists wrap from V31 to V0. Loads update the entire list together after
the final read succeeds. On store faults, prior bus writes remain visible
and base writeback is suppressed.

EL0 reads of privileged ID registers trap as undefined when exception
delivery is enabled. This lets the kernel emulate sanitized CPUID reads.
When SCTLR_EL1.UCT is clear, an EL0 read of CTR_EL0 instead raises a
trapped MRS with the target register encoded in ESR_EL1.
SCTLR_EL1.UCI permits EL0 to use IC IVAU, DC CVAU, DC CVAC and DC
CIVAC. With UCI clear, these operations trap and report the register
and cache operation in ESR_EL1. [Linux's syndrome definitions](https://github.com/torvalds/linux/blob/master/arch/arm64/include/asm/esr.h)
describe the fields. Like [QEMU's system model](https://github.com/qemu/qemu/blob/master/target/arm/helper.c),
this profile has coherent code and data and does not simulate
cache lines or address faults during cache maintenance.
The EL1 debug register model permits initialization
of one disabled breakpoint and one disabled watchpoint. Enabling a
comparator returns an unsupported instruction exit.

The single-core synchronous bus orders LDAR and STLR. Exclusive loads
reserve the physical address and width, including aligned pairs. An
unmatched exclusive store returns status 1 without a data cycle. A
successful one returns 0. Stores, CLREX, exception entry and ERET clear
the reservation. A board with DMA must call `clear_exclusive(cpu)` when
external masters write to memory. A paired store uses two data cycles,
so the board must avoid side effects for exclusive accesses to devices.

The CPU starts at EL1h with DAIF masked. `sys` tracks the EL1 system
registers, stack selection, exception frame and physical and virtual
[generic timers](https://documentation-service.arm.com/static/651fbd69bc48b0381ce0e06c).
The board advances the counter explicitly with `tick(cpu, clocks)`. The
default frequency is 62.5 MHz. `physical_timer` and `virtual_timer`
report the interrupt output levels. `until_timer` returns ticks until
the earliest future unmasked deadline, or zero if none. Before a RAM
window, sample both outputs and use `timer_window(cpu, limit)` to cap
the budget at the next rising or falling edge. A timer may remain high
while the CPU masks interrupts. `irq_enabled(cpu)` tells the board when
to check pending IRQs for delivery. WFI can still wake while masked.

Set `deliver_exceptions` to vector SVC and synchronous aborts to EL1 and enable `irq(cpu)`
injection from a board-owned interrupt controller. IRQ returns false
while masked. ERET restores EL0t, EL1t or EL1h. These are the supported
[exception paths](https://documentation-service.arm.com/static/67ac57fb091bfc3e0a9479cc).
Unsupported system registers stop at the instruction.

## Translation

Reset uses physical addresses. Setting SCTLR_EL1.M enables stage-one
translation for fetches and scalar data using TTBR0_EL1 or TTBR1_EL1.
The walker supports a 4 KiB granule, 25–48 VA bits, up to 40 PA bits,
TBI, 1 GiB and 2 MiB blocks, hierarchical access permissions, PXN, UXN
and WXN. The OS manages access flags and dirty tracking. By default each
access walks the tables through the physical bus. Cache maintenance
does not affect the synchronous bus model. Memory type and shareability
attributes are outside the current model.

Use `set_tlb(cpu, true)` for boards that keep page tables in ordinary RAM.
The optional 64-slot TLB stores successful translations, keyed by page,
EL and access type. Hits skip walk cycles and their bus waits. The core
flushes all slots on recognized TLBI operations and translation register
writes. A host that changes page mappings or translation registers outside
the CPU must call `flush_tlb(cpu)` before resuming.

Both pages of a crossing transfer are checked before the first data
cycle. `Exit::Abort { virtual_address, esr }` records FAR_EL1 and ESR_EL1
and leaves the PC at the faulting instruction. With exception delivery
enabled, the CPU saves ELR_EL1 and SPSR_EL1 and enters the synchronous
vector instead. In both cases the instruction remains unretired. A bus
failure during a page walk becomes a synchronous external abort. Direct
physical bus failures remain visible as `Exit::BusFault` for the board.
See [Linux arm64 boot](https://docs.kernel.org/arch/arm64/booting.html)
and [QEMU Arm translation](https://github.com/qemu/qemu/blob/master/target/arm/ptw.c).

## Reference check

From this directory, run the tests and emit the same 512-byte
[guest](smoke.omg) for [QEMU virt](https://www.qemu.org/docs/master/system/arm/virt.html).

```
omega build --compare-tests build.omg
omega build --build-dir build/fixture reference/build.omg
build/fixture/arm64_smoke > build/smoke.bin
qemu-system-aarch64 -machine virt,accel=tcg -cpu cortex-a53 -m 128M -nodefaults -nographic -serial stdio -device loader,file=build/smoke.bin,addr=0x40200000,force-raw=on,cpu-num=0
```

QEMU 11.0.2 and the native and Psi tests printed `A64:*` through PL011
at `0x09000000`. The guest uses an indexed string loop, stack pair,
subroutine and arithmetic check. Silicon retired 35 instructions and
stopped on HVC at `0x4020001c` with PSCI SYSTEM_OFF in X0. QEMU handled
the call and powered off.

Encoding references are the [Arm A64 ISA](https://developer.arm.com/documentation/ddi0602/latest)
and [QEMU A64 decoder](https://github.com/qemu/qemu/blob/master/target/arm/tcg/a64.decode).
