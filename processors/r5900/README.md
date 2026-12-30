# R5900 instruction tracing

Start at [r5900.omg](r5900.omg) for stepping and [registers.omg](registers.omg) for CPU state. Follow [integer execution](execution/integer.omg), [single precision](floating/single.omg), [COP2](vector/cop2.omg) or [memory operations](memory/memory.omg). The board-facing [quadword](quadword.omg) and [masked](masked.omg) access contracts stay beside the driver.

`silicon_r5900` executes one instruction per call against a caller-owned [HardwareBus64](../../core/bus.omg). This direct-entry interpreter reuses the field decoding, integer extension and word division helpers in [silicon_mips](../mips). It keeps a separate R5900 register model and does not import VR4300 machine state, TLB behavior or coprocessor execution.

## Idle COP2 transfers

[Vector transfers](vector/cop2.omg) implement CFC2, CTC2, QMFC2, QMTC2 and VNOP on an idle vector unit. Keep `cpu.vu` and `cpu.vu1` with the rest of the CPU. VI0 is zero and VF0 always reads (0, 0, 0, 1). CFC2 sign-extends the control word and preserves GPR bits 127–64. Integer registers accept 16 bits. Supported control registers include status, MAC, CLIP, R, I, Q, TPC, CMSAR0, FBRST and VPU-STAT. Unsupported indices and microprogram starts stop before mutation.

The [VU manual](https://www.scribd.com/document/784545202/VU-Users-Manual) describes FBRST enable fields and write pulses. This profile assumes reset overrides simultaneous enable bits for each unit. The all-ones write reads back zero in [ps2autotests](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/vu0_macro/transfer.expected). Other reset interactions still need hardware measurements.

LQC2 and SQC2 require the same opt-in backing guarantee as LQ and SQ. Misaligned vector transfers fault on the original address before either bus transaction. A local adapter matched 24 [transfer results](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/vu0_macro/transfer.cpp) covering signed scalar transfers, masks, zero destinations, vector copies and three memory displacements. Reserved reads and active microprogram cases were excluded. Interlocked and noninterlocked transfers complete alike while idle. Both vector units are modeled as stopped between macro instructions.

## VU0 macro addressing

The [macro decoder](vector/vu_macro.omg) follows the [VU User’s Manual v6, sections 4.3, 5.5 and 6](https://www.scribd.com/document/784545202/VU-Users-Manual) and [binutils encodings](https://github.com/RTEMS/sourceware-mirror-binutils-gdb/blob/master/opcodes/mips-opc.c#L523-L541). VIADD, VISUB, VIADDI, VIAND and VIOR operate on the 16-bit VU0 integer registers. VIADDI sign-extends its five-bit immediate. The integer instructions preserve the status flags. A local comparison matched all 106 integer destinations under Psi and native execution using [ps2autotests operands](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/vu0_macro/integer.cpp) and [recorded results](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/vu0_macro/integer.expected). The adapter loaded operand values directly into VI registers. It tested the arithmetic and preservation of flags independently of the original memory setup.

When both units are stopped, quadword indices `0x400–0x43F` address VU1 registers through the VU0 memory window. VISWR zero-extends the selected integer into a 32-bit field. VILWR takes the low 16 bits of the selected field. This profile accepts exactly one field for those two instructions. VLQI and VSQI advance their index after access. VLQD and VSQD use the decremented index. Masks preserve unselected lanes. The mapped register layout is VF00–31, VI00–15, then the documented control slots. MAC and TPC are read-only. FBRST.RS1 clears the modeled VU1 flags and TPC while preserving data registers. Indeterminate initial values use zero.

[Test cases](tests.omg) include `0x4B000BFF` with VI01 set to `0x421`, which writes zero to VU1 VI01, partial writes to VF31, zero registers, control masks and a rejected store retried in a delay slot. The mapped transfers generate no system bus data accesses. Local VU memory, reserved slots, writes to read-only controls and non-integer register numbers in VI fields stop before changing either unit or the address register. There is no VU1 execution or concurrent access model.

## VU0 vector addition and subtraction

The [macro decoder](vector/vu_macro.omg) supports VADD and VSUB with lane-wise, broadcast, I and Q operands, including their ACC forms. Preserve `cpu.vu.acc` with the vector register state. The [opcode table](https://github.com/RTEMS/sourceware-mirror-binutils-gdb/blob/master/opcodes/mips-opc.c#L500-L513) distinguishes the explicit register and implicit accumulator forms. A nonzero Ft in an I or Q encoding stops before updating any register.

[FMAC arithmetic](vector/vu_float.omg) uses the EE integer significand adder. It flushes exponent-zero inputs to signed zero, accepts finite exponent 255, clamps overflow and flushes underflow. Using one alignment guard bit is a model choice. The [VU manual, sections 2 and 3.3](https://www.scribd.com/document/784545202/VU-Users-Manual) describes truncation with possible low-bit differences. Inactive lanes preserve destination bits and clear their MAC flags. Active lanes update the current and sticky STATUS flags even with VF00 as the destination. Sign follows the result bit, including negative zero, as in [PCSX2](https://github.com/PCSX2/pcsx2/blob/f6ed5cb1964a361da08754f734114db96d1c8327/pcsx2/VUflags.cpp#L14-L30). The scalar FCR31, VU divide and invalid flags and CLIP remain unchanged. Results and flags are visible immediately. FMAC latency, pending Q operations and coprocessor exceptions are outside this profile.

[Tests](vu_float_tests.omg) cover the reset instruction `0x4BE0006C`, destination aliasing, preserved lanes, exceptional ranges, constants, scalar inputs, flags and reserved encodings. A local adapter used the [Tri-Ace test's recorded VF02 words](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/vu/games/triace.expected) and [I inputs](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/vu/games/triace.cpp) to check the four isolated VADDi lane results. All matched in Psi and native. This excludes the preceding multiply and microprogram execution. A second comparison matched 144 [scalar EE result words](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/ee_fpu/arithmetic.expected) through the vector and ACC forms. These check the shared adder against the scalar reference. Broader VU hardware measurements remain necessary for rounding and flags.

## Integration

Add `processors/r5900` and `core` to the board's dependencies. Import `{silicon_r5900}/registers.omg` as `r` and `{silicon_r5900}/r5900.omg` as `ee`. Bind a board conformance to `HardwareBus64`.

```omega
mutable cpu: |r|::Cpu = |r|::create(entry);
let result: |ee|::Step = |ee|::step::<Board, Bus>(@mutable cpu, board, tick);
```

- The caller supplies a 32-bit virtual entry address. The initial privilege is user mode. Set `cpu.supervisor` if the board supplies a privileged execution environment.
- `lo[i]` and `hi[i]` store GPR bits 63–0 and 127–64. Scalar instructions read and write only the low lane. Packed instructions use both lanes. GPR zero always reads as zero and discards writes. Copy the whole CPU together with board state for deterministic replay, including any pending branch destination.
- `acc_hi[0]` and `acc_lo[0]` store the low 64 bits of HI and LO. Index 1 stores the upper 64 bits, exposed to scalar instructions as HI1 and LO1. `sa` stores a four-bit byte count. Include these fields when snapshotting the CPU.
- The bus sees zero-extended 32-bit virtual addresses. The board provides translation and numeric results for the requested width in guest byte order. Tests use little-endian memory. Instruction fetch uses Word32 at the supplied tick. Data accesses follow at tick plus fetch waits. The result reports total bus waits. No base timing or pipeline scheduling is implied.
- Reject faulting writes before changing memory. Accepted stores receive only the low bits for the requested width. The CPU checks natural alignment before issuing a scalar bus operation.

### Unaligned word and doubleword loads

[LDL and LDR](https://docs.alexrp.com/mips/ee_insns.pdf#page=72) each issue one aligned Doubleword64 read containing the effective byte address. `Step.address` preserves that effective address, including on faults. The model assumes little-endian memory. LDL places the addressed byte in register byte 7 and takes preceding bytes down to the doubleword boundary. LDR places it in byte 0 and takes following bytes up to the next boundary. Other bytes and the upper 64 bits of the GPR stay intact. For example, `LDL v0,7(sp)` followed by `LDR v0,0(sp)` loads bytes sp through sp+7 even across a boundary.

[LWL](https://docs.alexrp.com/mips/ee_insns.pdf#page=80) and [LWR](https://docs.alexrp.com/mips/ee_insns.pdf#page=82) use a single aligned Word32 read. LWL always replaces bit 31, then sign-extends the merged word to 64 bits. LWR sign-extends only at offset zero. A partial LWR leaves bits 63–32 unchanged, even for a prior value with no sign extension. Neither instruction changes the upper 64 bits of the GPR.

Each instruction in a pair retires separately. A fault leaves the destination unchanged for that instruction. The bus interface models a full aligned read, with no per-byte MMIO strobes.

### Opting into masked word and doubleword stores

Use `|ee|::step_with_stores::<Board, Bus, Stores>(cpu, board, tick, quadwords)` with a separate [MaskedStores](masked.omg) conformance. The final flag enables LQ, SQ, LQC2 and SQC2 under the contract below. Both `step` and `step_with_quadwords` report SWL, SWR, SDL and SDR as unsupported.

[SWL](https://docs.alexrp.com/mips/ee_insns.pdf#page=117) places source byte 3 at the effective address and preceding bytes at lower addresses within the aligned word. [SWR](https://docs.alexrp.com/mips/ee_insns.pdf#page=119) starts with source byte 0 and fills the remaining higher addresses. Both use Word32 with address bit 2 preserved. At offsets 0 through 3, SWL enables masks 1, 3, 7 and 15 while SWR enables 15, 14, 12 and 8. The payload is confined to the low 32 bits.

[SDL](https://docs.alexrp.com/mips/ee_insns.pdf#page=99) and [SDR](https://docs.alexrp.com/mips/ee_insns.pdf#page=101) follow the same rules with Doubleword64 and source bytes 7 and 0 respectively.

Each instruction issues one aligned DataWrite to `write_masked64`. Enable bit i selects the byte at address+i from bits 8i+7 through 8i of the shifted value. The access carries the original privilege and the tick after fetch waits. `Step.address` reports the original effective address.

Validate all enabled lanes before changing any. Reject unsupported MMIO and return the bus fault. The processor issues no data read and no ordinary write, even for a full mask. Each member of a store pair commits independently.

### Opting into quadword transfers

Use `|ee|::step_with_quadwords::<Board, Bus>(@mutable cpu, board, tick)` to enable LQ, SQ, LQC2 and SQC2. The regular `step` reports these instructions as unsupported. Both entry points use identical CPU state and result types.

The board must implement `allows_atomic16` for its entire address space. Allow only aligned, fully backed 16-byte spans of plain memory. The bus trait's permissive default is safe only if all addresses satisfy this guarantee. With `step_with_quadwords` or `step_with_stores`, a veto returns `AccessFault` with an unmapped read or write and issues no data access. The first half can still fail a privilege check without side effects. **After a successful first write the second must succeed.** A board that breaks this contract can leave a partial store. Never enable paired transfers over MMIO or a mapping that can change between the two accesses.

The [EE instruction manual](https://docs.alexrp.com/mips/ee_insns.pdf#page=141) specifies clearing the low four bits after adding the signed byte offset to the base. [Quadword transfers](quadword.omg) issue the low lane at that aligned address, then a sequential high lane eight bytes later. The second access starts after the first access's waits. Both use Doubleword64. LQ commits both lanes together. A failed second half reports its own address. The wait counts describe bus activity only.

### Opting into 128-bit device stores

Use `|ee|::step_with_ports::<Board, Bus, Stores, Ports>(cpu, board, tick)` for a board with a full-width write port. This entry point enables masked stores and plain-memory pairs. Supply a separate [QuadwordStores](quadword.omg) conformance for `Ports`. Existing entry points never invoke this callback.

Only SQ and aligned SQC2 can reach `write128`, and only when `allows_atomic16` vetoes a pair before any data access. SQ clears the low four address bits. Misaligned SQC2 raises an address exception. Loads retain the plain-memory requirement. A fault on a pair is final, even if the bus reports an unmapped write.

`QuadwordWrite` carries the aligned 32-bit virtual address, privilege, tick after fetch waits and both little-endian lanes. Byte 0 is the low byte of `low` and byte 15 is the high byte of `high`. The board must check address decoding, permissions and available capacity before committing all 16 bytes in one operation. Reject every unsupported target. Return a single `BusWriteResult` with the device wait count. Faults must leave the device unchanged so the caller can retry the instruction. The CPU supplies no FIFO, automatic retry or device timing.

[Port tests](port_tests.omg) check opt-in isolation, branch delay faults and retry, vector alignment, constant registers, lane order, RAM readback, wait accounting and rejection of narrower writes.

## Interpreting a step

| Status | Meaning |
| --- | --- |
| `Retired` | One instruction committed. A taken branch or ordinary untaken branch leaves PC at the slot. An untaken likely branch annuls the slot. |
| `Unsupported` | An unknown or unimplemented encoding, or a control transfer in a branch slot. The opcode and PC remain available for tracing. |
| `Exception` | Address alignment, integer overflow, SYSCALL, BREAK or a scalar trap. |
| `AccessFault` | A board-reported instruction or data access failure. The original bus fault is preserved. |

`address` identifies the data access or instruction. For exception and access stops, `cause` encodes the exception code in bits 6–2 and BD in bit 31. `epc` identifies the branch when its delay slot faults. The machine leaves the failing PC and pending branch intact for inspection. Other steps report the instruction PC as `epc` and zero cause. The caller is responsible for stopping or handling the event. The caller also handles vector entry and updating saved exception state.

## EE reset and system registers

Use `|r|::reset()` for a privileged reset at `0xBFC00000`. The profile selects PRId `0x2E20`, Config `0x440` and Status `0x70400004`, matching [PCSX2 reset values](https://github.com/PCSX2/pcsx2/blob/master/pcsx2/R5900.cpp#L60-L66). Direct entry via `create(pc)` initializes KSU to user. A board supplying another context owns the privilege flag and Status initialization.

[CP0 transfers](cop0.omg) support plain MFC0/MTC0 on Count, Compare, Status, EPC, Config, TagLo, TagHi and ErrorEPC. PRId, Cause.BD, Cause.ExcCode and the timer pending bit of Cause are readable. Unknown selectors stop. An unprivileged transfer with CU0 clear reports Coprocessor Unusable. The existing supervisor flag represents kernel access. Both other modes have unprivileged access. Config stores cache controls without enabling cached memory accesses.

Supply monotonically increasing EE cycle timestamps across calls. Count samples after fetch waits. The [EE Core User’s Manual](https://docs.alexrp.com/mips/ee.pdf#page=70) defines the timer and register fields. Count and Compare start at a deterministic zero. Compare equality on increment latches IP7 until a Compare write. Use `sync(@mutable cpu.cp0, tick)` to sample between transfers. The timer alone does not trigger exception entry.

### Indexed cache maintenance

The [CACHE model](memory/cache.omg) stores diagnostic tags and branch target entries in `cpu.cp0.cache`. MTC0/MFC0 access the full 32 bits of TagLo (28) and TagHi (29). Both reset deterministically to zero along with all entries. CACHE uses the low word of the base plus a signed 16-bit displacement, wrapping to 32 bits. The effective address appears in `Step.address` on retirement. The processor checks kernel access or CU0 first, preserving the PC and branch state on Coprocessor Unusable.

| CACHE op | Effect |
| --- | --- |
| 00, 04, 07 | IXLTG, IXSTG and IXIN select an instruction tag by address bits 12–6 and way bit 0. IXIN clears Valid only. |
| 10, 12, 16 | DXLTG, DXSTG and DXIN select a data tag by bits 11–6 and way bit 0. DXIN clears Valid, Lock and Dirty. |
| 14 | DXWBIN invalidates a clean entry. A dirty entry stops as Unsupported before any tag change. |
| 02, 06 | BXLBT and BXSBT transfer a branch target entry selected by bits 5–0. TagLo holds the fetch group and valid bit. TagHi holds the word-aligned target. |
| 0A, 0C | BHINBT clears validity for every matching eight-byte virtual fetch group. BFH clears all 64 valid bits. |

Op values are hexadecimal. Indexed tags retain the physical page number and LRF replacement bit on invalidation. Unspecified readback bits return zero. These operations work with the corresponding Config enable bit clear and issue no board data accesses. The [EE instruction manual, pp. 294–313](https://docs.alexrp.com/mips/ee_insns.pdf#page=294) lists translation exceptions for DXSTG on p. 305. It is supported only for kernel direct mappings (kseg0, kseg1 and kuseg with ERL set). Other DXSTG addresses stop before changing the tag. The Dirty field follows TagLo bit 6 as specified in the [EE user manual, pp. 86–87 and 142](https://docs.alexrp.com/mips/ee.pdf#page=86).

The model does not implement line data, fills or writebacks requiring real line contents. [Guest tests](tests.omg) exercise both ways, aliases, the reset-path opcode `0xBF470000`, branch delay exceptions, retry, snapshots and dirty writeback refusal.

### Kernel segment translation

The default bus receives guest addresses. Set `cpu.map_kseg3 = true` to translate fetches, scalar, masked and quadword transfers in kernel segment 3 (`E0000000–FFFFFFFF`). All lower segments keep their existing bus mapping. The [EE memory management chapter](https://docs.alexrp.com/mips/ee.pdf#page=117) defines this kernel-only region and the [translation procedure](https://docs.alexrp.com/mips/ee.pdf#page=121). Keep the opt-in bit with CPU snapshots.

The [TLB lookup](memory/tlb.omg) requires a single installed match for the current ASID or a global pair. The page mask selects the even or odd PFN. Loads and fetches require V. Stores also require D. Both cached and uncached pages (C=3 and C=2) access the bus without allocating cache lines. Scratchpad, accelerated uncached and reserved modes, conflicting entries and physical addresses above `1FFFFFFF` stop as Unsupported. The physical limit prevents aliasing untranslated virtual segments on a shared bus.

Step addresses, EPC and delay-slot reports stay virtual. Preflight, both halves of an atomic pair, masked writes and store ports see the translated physical address. A rejected translation makes no target access. [Exception codes](https://docs.alexrp.com/mips/ee.pdf#page=94) distinguish write protection (Mod), missing or invalid pages (TLBL or TLBS) and privilege violations (AdEL or AdES). These are observational stops. Vector delivery and updates to BadVAddr, Context and EntryHi remain outside this path.

### Data cache hits

[The EE Core Instruction Set Manual, pp. 298–300](https://studylib.net/doc/28989088/ee-insns) specifies three operations independent of Config.DCE. [The cache](memory/cache.omg) checks both ways at virtual address bits 11–6. A hit requires a valid tag whose PFN matches physical address bits 31–12. The low address bit does not select a way for these operations.

| CACHE op | Effect on a matching tag |
| --- | --- |
| 18 DHWBIN | Invalidate a clean line. Reject a dirty writeback. |
| 1A DHIN | Invalidate, explicitly discarding any dirty data. |
| 1C DHWOIN | Keep a clean line. Reject a dirty writeback. |

Validation precedes any mutation of either way. A supported miss retires without changing tags. Invalidation clears Lock, Valid and Dirty while preserving PFN and LRF. A dirty writeback stops before changing anything because the diagnostic model has no line bytes to send. It also omits pipeline and SYNC ordering hazards.

[The cache lookup](memory/tlb.omg) uses the same page decoder with a stricter cache-mode check. Kernel kseg0 maps directly for Config.K0 values 0 and 3. Mapped addresses require a permitted segment and one installed TLB match for the page pair and ASID, or a global pair. The page mask selects the even or odd entry and the physical offset. Only valid main memory pages with C=3 are accepted. The TLB write permission bit does not indicate cache line dirtiness. See [EntryLo](https://docs.alexrp.com/mips/ee.pdf#page=65), [Config](https://docs.alexrp.com/mips/ee.pdf#page=78), [address spaces](https://docs.alexrp.com/mips/ee.pdf#page=114) and [data tags](https://docs.alexrp.com/mips/ee.pdf#page=132).

The privilege check for COP0 runs first. A missing, invalid or ambiguous mapping, an inaccessible segment, an uncached address or scratchpad stops as Unsupported. This limit avoids treating a translation failure as a cache miss. The model does not yet deliver TLB refill, invalid or address exceptions for CACHE. The lookup leaves Index, EntryHi and the programmed entries unchanged. The kseg3 option has no effect on CACHE.

### System call entry

Stepping reports the exception without changing the PC. To execute a guest handler, pass the unmodified CPU and the returned `Step` to `deliver_syscall(@mutable cpu, event)`. It accepts SYSCALL with any code field only when the reported PC, restart address, fault and branch context agree. A rejected event returns false and leaves the CPU intact. A successful delivery uses the original instruction's time charge. The next step fetches from guest memory as usual.

The [EE Core User's Manual, §§4.1 and 4.2.11](https://docs.alexrp.com/mips/ee.pdf#page=91) defines level 1 exception entry and the [SYSCALL handler contract](https://docs.alexrp.com/mips/ee.pdf#page=105). Entry sets EXL and Cause.ExcCode 8, cancels any outstanding branch and selects `0x80000180` or the BEV bootstrap vector `0xBFC00380`. Outside EXL, EPC identifies the instruction or its preceding branch in a delay slot. Nested entry preserves the saved EPC and BD. The guest is responsible for choosing the resume address before ERET. Save `cpu.cp0.cause` with the CPU. Cause reads combine the saved exception fields with the sampled external pins and timer pending state. Other synchronous exceptions still require separate handling.

### External interrupts

Call `sample_external(@mutable cpu, int0, int1)` before each fetch to opt in. Supply both current pin levels, including while masked and inside handlers. The function updates Cause.IP[2] and IP[3] independently of timer IP[7]. It returns true only when a level 1 interrupt redirects execution. It issues no instruction, performs no bus access, advances no clock and acknowledges no device. The next step fetches the selected guest vector. A pin held through ERET can interrupt again before the resumed instruction.

The [EE Core User's Manual §§4.1.2 and 4.2.5](https://docs.alexrp.com/mips/ee.pdf#page=99) requires IE, EIE, an enabled IM bit and both EXL and ERL clear. Entry sets EXL, clears ExcCode and jumps to `0x80000200` or `0xBFC00400` with BEV set. A cancelled delay slot sets BD, saves its branch PC in EPC and discards the pending target. Otherwise EPC holds the cancelled PC. Guest instructions control ERET, masks and device acknowledgments. Save the CPU, pending device state and sampling boundary together.

The [Status description](https://docs.alexrp.com/mips/ee.pdf#page=74) lists Int[1:0] in IM[3:2]. The next page reverses the external pin labels in the Cause table. This implementation maps Int0 to bit 10 and Int1 to bit 11 for both Status and Cause, following [PS2tek COP0](https://psi-rockin.github.io/ps2tek/) and corroborating [interrupt masks](https://github.com/PCSX2/pcsx2/blob/master/pcsx2/Hw.cpp#L62-L94). Tests use hand-derived register and instruction vectors. Pin latency, interlocked pipeline effects, automatic timer delivery and independent hardware measurements are outside this model.

### Exception return and interrupt control

[ERET](https://docs.alexrp.com/mips/ee_insns.pdf#page=316) (`0x42000018`) returns immediately with no delay slot. If ERL is set, it uses ErrorEPC and clears only ERL, preserving any nested EXL. Otherwise it uses EPC and clears EXL. Both paths preserve the saved addresses and derive bus privilege from the resulting Status. The next fetch checks the new PC for alignment and accessibility. ERET requires kernel privilege or CU0. Placing it in a delay slot stops as unsupported and leaves the pending branch intact.

[EI and DI](https://docs.alexrp.com/mips/ee_insns.pdf#page=314) set and clear Status.EIE (bit 16). In user and supervisor modes they retire as no-ops unless EDI (bit 17) is set, even with CU0 clear. A caller providing a handler context must keep the kernel privilege flag consistent with [Status](https://docs.alexrp.com/mips/ee.pdf#page=74) and supply the saved address. Instruction effects are immediate. There is no modeled pipeline latency or automatic exception entry.

### TLB registers and commands

The [TLB programming port](memory/tlb.omg) stores all 48 entries per CPU. Use MFC0/MTC0 for Index, EntryLo0/1, Context, PageMask, Wired and EntryHi. Random is read-only and counts down from 47 to Wired once per retired instruction. Writing Wired reloads 47. This treats each retirement as an execution cycle and omits stalls.

TLBWI and TLBWR install page pairs. TLBR reads a slot. TLBP compares masked VPN2 and ASID, ignoring ASID when both global bits were set. Invalid pages retain probeable tags. Uninitialized entries read as zero and never match. If more than one entry matches, the first wins in this model. Unsupported masks and out-of-range writes stop before mutation. The [EE manual, chapter 3](https://docs.alexrp.com/mips/ee.pdf#page=63) defines the register layouts. Scratchpad tags use a 16 KiB window. The direct-entry bus still supplies its own address mapping. Programming a TLB entry alone does not change the direct bus mapping. See the kseg3 option above.

## Coverage

- [Integer](execution/integer.omg) handles word and doubleword add/subtract, fixed and variable shifts, signed and unsigned comparisons, logical operations, LUI, MOVZ/MOVN and scalar trap conditions. SYNC retires as a no-op for an in-order bus without write buffering.
- [Scalar multiply](https://docs.alexrp.com/mips/ee_insns.pdf#page=154) uses the low 32 bits of each operand. MULT and MULTU write HI and LO. MULT1 and MULTU1 write HI1 and LO1. Both product words are independently sign-extended to 64 bits, including for unsigned multiplication. The low result also goes to the lower lane of `rd`. A zero destination still updates the accumulator pair. The model omits pipeline latency and interlocks.
- Scalar DIV and DIVU update LO with the quotient and HI with the remainder. DIV1 and DIVU1 update LO1 and HI1. Operands use the low 32 bits. Both signed and unsigned forms independently sign-extend each 32-bit result to 64 bits. Signed division truncates toward zero. Division by zero preserves the dividend in HI and produces −1 in LO except for a negative signed dividend, which produces 1. Signed `INT_MIN / -1` yields `INT_MIN` and zero remainder. These cases retire without a trap. No GPR is written. Nonzero `rd` or `sa` fields stop as unsupported. Timing and interlocks remain unmodeled.
- [Branches](execution/branch.omg) covers J, JAL, JR, JALR, BEQ, BNE, BLEZ, BGTZ, BLTZ, BGEZ, BC1F, BC1T and their applicable likely and link variants.
- [Memory](memory/memory.omg) handles aligned LB/LBU, LH/LHU, LW/LWU, LD, SB, SH, SW and SD. [LWC1 and SWC1](https://psi-rockin.github.io/ps2tek/#eeinstructionset) transfer a raw 32-bit word between memory and any FPR, including FPR zero. They preserve FCR31 and the GPR lanes. A loaded value is visible to the next instruction. The current COP1 model assumes the unit is usable and does not enforce Status.CU1.
- [Packed operations](execution/packed.omg) implement PAND, POR, PXOR and PNOR across all 128 bits. PLZCW counts redundant sign bits independently in the two low words and preserves the upper 64 bits.
- [Element arithmetic](execution/lanes.omg) supports wrapping, signed saturating and unsigned saturating addition and subtraction for words, halfwords and bytes. PADSBH subtracts the lower four halfwords and adds the upper four. PCGT and PCEQ produce full element masks. PMIN, PMAX and saturated PABS operate on signed words and halfwords. Both halves are sampled before the destination changes.
- [Packed shuffles](execution/packed.omg) implement PCPYH, PCPYLD, PCPYUD, PEXEH, PEXCH, PREVH, PEXEW, PEXCW and PROT3W. PCPYH broadcasts the first halfword within each 64-bit half independently. From low to high, PCPYLD selects the low halves of `rt` then `rs`, while PCPYUD selects the high halves of `rs` then `rt`. The unary operations require a zero `rs` field. These register operations preserve the accumulator and shift amount and have no interlock timing.
- [Special-register transfers](execution/special_registers.omg) implement MFHI, MTHI, MFLO, MTLO and their unit 1 counterparts, plus PMFHI, PMTHI, PMFLO and PMTLO. MFSA, MTSA, MTSAB and MTSAH use the same shift amount state. This functional model omits pipeline interlocks and SA hazards.
- PMFHL.LW and PMFHL.UW interleave the low or high words of each LO and HI pair into one GPR. PMFHL.SLW joins each pair’s low words as a signed 64-bit value, clamps it to signed 32 bits and sign-extends the result. PMFHL.LH takes the low half of each word, while PMFHL.SH saturates each signed word to a signed halfword. PMTHL.LW replaces only the low words of LO, HI, LO1 and HI1, in that order. Reserved fields or formats stop before writing registers.
- MTC1 copies the low 32 bits of a GPR into a raw FPR word. MFC1 sign-extends a word into the low 64 bits of the destination GPR. Direct entry assumes COP1 access is enabled.
- [Single precision](floating/single.omg) supports ADD.S, SUB.S, ADDA.S, SUBA.S, ABS.S, NEG.S and MOV.S. CFC1 reads the control registers. CTC1 can update FCR31 and ignores writes to FCR0. Writes to reserved control registers stop as unsupported.
- Future work includes integer multiply-add, QFSRV, remaining multimedia operations, privileged state, MMU, caches, remaining COP1 instructions and vector execution. For word arithmetic outside the architecture's defined input domain, this interpreter uses the low word and sign-extends the result.

### Floating-point model

Snapshot the raw `fpr` words, `fpu_acc`, `fpu_acc_overflow` and `fcr31`. Use `create` to initialize the fixed FCR31 bits. Addition and subtraction always take two FPR inputs. The A forms replace ACC and record whether the accumulator overflowed. Register results preserve that state. The current O and U flags describe the latest add, subtract, multiply or multiply-accumulate, while SO and SU remain set until explicitly cleared. ABS.S and NEG.S clear O and U. MOV.S preserves the flags.

The adder works on integers. It treats exponent zero as signed zero on input and exponent 255 as finite. It keeps one extra bit during operand alignment and truncates after normalization. Exponent overflow saturates to the signed maximum and underflow flushes to signed zero. See the [EE FPU format and status register](https://docs.alexrp.com/mips/ee.pdf#page=158) and [instruction effects](https://docs.alexrp.com/mips/ee_insns.pdf#page=343). The alignment model is an approximation for untested low-bit cases. The interpreter omits timing and pipeline interlocks.

[CVT.S.W and CVT.W.S](floating/convert.omg) convert signed 32-bit words in FPRs to single precision and back. Both truncate toward zero. CVT.W.S clamps to the signed limits above biased exponent 157, including exponent 255. The [instruction descriptions](https://docs.alexrp.com/mips/ee_insns.pdf#page=355) specify a destination write only. Conversions leave ACC and FCR31 unchanged.

A local check matched the raw destination words for all 64 [ps2autotests conversion cases](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/ee_fpu/convert.expected) on native and Psi. These vectors check result bits. The in-tree tests separately cover preserved state, in-place conversion, reserved fields and delay-slot retry.

### Comparisons and square roots

C.F.S clears FCR31 bit 23. C.EQ.S, C.LT.S and C.LE.S set that bit from the ordered comparison of the two operands. Both signs of exponent-zero inputs compare equal. The entire exponent-255 range remains finite. BC1F, BC1T, BC1FL and BC1TL read the condition before the delay slot. Only an untaken likely branch annuls the slot. [Branch tests](tests.omg) cover the 16 [ps2autotests branch cases](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/ee_fpu/branch.expected) with CTC1 and comparison producers, including preservation of the link register.

SQRT.S uses `ft` and requires a zero `fs` field. The [integer root](floating/significand.omg) selects 25 signed digits with a carry-save residual and the same digit selector as division, following [EE soft-float research](https://github.com/PCSX2/pcsx2/pull/12001). RSQRT.S divides `fs` by the resulting positive root of the magnitude of `ft`. Both forms preserve ACC, the condition and O/U. A negative input sign sets I/SI. RSQRT.S uses the division flags for a zero root, including I/SI for zero over zero. These exceptional flags follow the [PCSX2 interpreter](https://github.com/PCSX2/pcsx2/blob/master/pcsx2/FPU.cpp#L341-L375) and need more hardware verification. The [EE manual](https://docs.alexrp.com/mips/ee_insns.pdf#page=376) describes a negative zero result for SQRT.S of negative zero. The measured result is positive zero, which this model uses.

A separate local check matched all 160 [comparison results](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/ee_fpu/compare.expected) and all 21 SQRT.S and 39 RSQRT.S [destination words](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/ee_fpu/sqrt.expected) using [ps2autotests inputs](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/ee_fpu/shared.h) on native and Psi. These vectors cover selected values. [Local tests](single_tests.omg) also check aliasing, sticky flags and the [hardware FCR31 result for SQRT.S of −1](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/ee_fpu/fcr.expected).

### Products and quotients

[MUL.S and MULA.S](https://docs.alexrp.com/mips/ee_insns.pdf#page=372) use a 24-bit integer significand in each operand. The [significand operations](floating/significand.omg) compute a full integer product and only reconstruct the low carry when it can affect the retained bits. The six columns from 10 through 15 cover the four carry stages and the last negative-digit correction. Operand order matters. For example, with 1 as the first input and 0x3FFFFFFF as the second, MUL.S yields 0x3FFFFFFE. Reversing them yields 0x3FFFFFFF.

[MADD.S, MSUB.S and the accumulator forms](https://docs.alexrp.com/mips/ee_insns.pdf#page=359) round the product before applying the existing adder. An overflowing product takes precedence over the saved ACC overflow. Product underflow can set SU while the final result retains ACC. Register forms preserve the accumulator state. [DIV.S](https://docs.alexrp.com/mips/ee_insns.pdf#page=357) selects 25 signed quotient digits using carry-save residuals. It updates I and D and their sticky bits, preserving O and U. Both units use the EE finite exponent range.

The low product carry and quotient selection models follow the arithmetic observations in [PCSX2 research on EE floating point](https://github.com/PCSX2/pcsx2/pull/12001). A local harness used [ps2autotests inputs](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/ee_fpu/shared.h) and [measured results](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/ee_fpu/muldiv.expected) for 36 cases each of MUL.S, MULA.S and DIV.S and 59 each of MADD.S, MSUB.S, MADDA.S and MSUBA.S. The 344 raw destination words matched under native and Psi. The external checks cover selected result values only. [Local tests](single_tests.omg) also exercise aliasing, invalid encodings, flags and accumulator state. Exceptional inputs, low-bit behavior and timing need broader hardware validation.

## Evidence

[Lane tests](lane_tests.omg) cover mixed signs, destination overlap, malformed unary operations and the PSUBB opcode 0x70681248. A separate local run compared 884 rows from the ps2autotests [arithmetic](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/ee_simd/arithmetic.expected), [comparison](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/ee_simd/compare.expected) and [PLZCW](https://github.com/unknownbrackets/ps2autotests/blob/97469ffbed8631277b94e28d01dabd702aa97ef3/tests/cpu/ee_simd/logic.expected) results. Native and Psi matched the expected register bits for all 32 operations including six previously supported unsigned saturating forms. See the [EE manual](https://docs.alexrp.com/mips/ee_insns.pdf#page=215) for the PLZCW word layout.

The [masked store tests](store_tests.omg) check all 24 opcode and offset combinations, including SDL `0xB0A20007`. The latch records addresses, widths, payloads, byte enables, privilege, waits and any unexpected ordinary bus access. Tests also check default-disabled behavior, address wrap, a denied delay slot and retry. Separate local runs matched the affected doublewords in all 10 SWL/SWR and 10 SDL/SDR cases from [ps2autotests](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee/lsu.expected) in both Psi and native execution.

The [merge-load tests](tests.omg) cover each byte offset, instruction `0x6BA20007`, a split pair across two doublewords, base aliasing, address wrap, the zero register and a retried delay slot. Word tests cover both instruction orders, sign extension with distinct prior high words and a fault on the second load. A separate local check matched all 24 LDL/LDR and LWL/LWR register results from [ps2autotests](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee/lsu.expected) using the [load fixtures](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee/lsu.cpp) in both Psi and native execution.

The [shuffle tests](tests.omg) execute PCPYH `0x70081EE9` in a retried branch delay slot and exercise distinct elements, in-place exchanges across bit 64, both copy directions and writes to zero. The [MMI tables](https://psi-rockin.github.io/ps2tek/#eeinstructionset) and [binutils encodings](https://github.com/RTEMS/sourceware-mirror-binutils-gdb/blob/master/opcodes/mips-opc.c#L1659-L1719) identify the secondary opcodes and reserved fields. A separate local run compared all 224 result vectors for the nine shuffles in [ps2autotests](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee_simd/shuffle.expected), using its [operand definitions](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee_simd/shared.h) and [input setup](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee_simd/shuffle.cpp). All matched under Psi and native execution. This comparison checks register results only.

The [division tests](tests.omg) execute `0x0085001B` (DIVU r4,r5), read back both units with PMFHI and PMFLO, check sign extension and exceptional operands, and retry reserved fields in a delay slot. A separate local run checked both halves of HI and LO against the [ps2autotests muldiv results](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee/muldiv.expected) using the [shared constants](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee/shared.h) and [initial register values](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee/muldiv.cpp). All 104 scalar division cases matched in Psi and native execution, 26 per opcode.

The [paired transfer tests](tests.omg) execute `0x70000830` (PMFHL.LW r1), check both signed saturation boundaries, preserve untouched accumulator words, exercise register zero and retry invalid fields in a delay slot. A separate local run matched 168 [ps2autotests register results](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee_simd/muldiv.expected) in Psi and native execution. It used the [input setup](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee_simd/muldiv.cpp) and [operand definitions](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee_simd/shared.h) to check 28 GPR and HI/LO results per format. The comparison excludes the separate zero-register rows and instruction timing.

The [multiply tests](tests.omg) execute `0x01642018` (MULT r4,r11,r4), check both signed and unsigned products with aliased operands, read both units together via PMFHI and PMFLO, and retry a reserved shift-field encoding in a branch delay slot.

The [EE Core Instruction Set Manual](https://docs.alexrp.com/mips/ee_insns.pdf) specifies register effects, branch slots, alignment and exceptions. The [EE Core User’s Manual](https://docs.alexrp.com/mips/ee.pdf) describes Cause and EPC handling. The [ps2autotests funnel results](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee_simd/funnel.expected) show the byte count returned by MFSA. The corresponding shift in bits is eight times that count.

[Tests](tests.omg) use hand-encoded programs over a small memory bus, with explicit register, memory, exception and transaction-count expectations. They include a signed array sum with a backward branch, a call/return pair, an annulled syscall and a faulting delay slot. Quadword tests cover lane order, using the base register as destination, alignment, register zero, wait accounting, access vetoes, privilege failures, delay-slot retry and a failed high-lane read. Packed tests cover zeroing via `0x70000C28` (PADDUW), mixed overflow and underflow in adjacent elements, destination aliasing, full-width bit patterns and a reserved encoding. Transfer tests include `0x00000011` (MTHI zero), scalar and parallel register aliasing, SA masks, reserved fields and a fetch failure in a delay slot. [Single-precision tests](single_tests.omg) also check cancellation, exponent boundaries, alignment gaps of 24 and 25, destination overlap, sticky flags and control-register masks. The instruction stream includes ADDA.S `0x46010018` in a retried delay slot.

A separate local check compared the 36 result words for each of ADD.S, ADDA.S, SUB.S and SUBA.S in the [ps2autotests arithmetic results](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee_fpu/arithmetic.expected), using the [input constants](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee_fpu/shared.h). All 144 matched under Psi and native execution. This check covered result bits only. The [FCR results](https://github.com/unknownbrackets/ps2autotests/blob/master/tests/cpu/ee_fpu/fcr.expected) informed the control-register tests. Platform execution and broader accuracy remain separate validation work.

```sh
omega build --offline --compare-tests --build-dir build/r5900 processors/r5900/build.omg
```
