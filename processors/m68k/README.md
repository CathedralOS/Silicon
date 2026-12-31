# MC68000 interpreter

Use `silicon_m68k` with a board implementing [Bus](bus.omg). Call [reset](cpu.omg) once and then `step` once per instruction. The board owns memory, devices, wait state policy and the execution budget. Check the returned status before advancing time.

* Register state retains all 32 bits. A7 is the active stack pointer. The active USP or SSP mirror follows A7 at retirement.
* The processor requests byte or aligned big-endian word transfers at 24-bit addresses. A byte result or write occupies bits 7–0 regardless of lane. Reads distinguish instruction stream and vector fetches from operand reads. Long accesses consist of two transfers, including the low word first for a predecrement MOVE store.
* A deterministic cold reset initializes SR to 0x2700, loads SSP and PC, and charges 16 clocks for the four vector words. This excludes the external reset pulse, pipeline priming and board wait states.
* The [address decoder](ea.omg) handles register, indirect, postincrement, predecrement, displacement, brief indexed, absolute, PC-relative and immediate operands. It preserves the extension-word base for PC-relative addressing and advances A7 by two for a byte stack access.
* [Execution](cpu.omg) covers MOVE, MOVEA, MOVEQ, privileged MOVE to and from USP, [MOVEM](movem.omg), TST, SWAP, EXT.W, EXT.L, EXG, [ADD, ADDA, ADDI, ADDQ, ADDX, SUB, SUBA, SUBI, SUBQ and SUBX](arithmetic.omg), [CMP, CMPA, CMPI and CMPM](compare.omg), NOP and RTS. [Control flow](control.omg) implements all condition predicates, BRA, BSR, Bcc, DBcc, Scc, JMP, JSR, LEA, PEA, LINK.W and UNLK. The short displacement 0xFF means −1 on this processor.
* [Status instructions](status.omg) include MOVE to and from SR, MOVE to CCR, and ANDI, ORI and EORI to either register. On the [original MC68000](https://retronik.silicium.org/DOCUMENTS/Info/Motorola/680x0/Motorola%20MC68000%20Programmers%20Reference%20Manual%20Ed.5%20%28Motorola%201984%29.pdf#page=11) user code can read SR. A memory destination receives a [word read before the write](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L623-L632). MOVE from CCR requires a later CPU and stops here. CCR writes affect only XNZVC. Full SR writes require supervisor mode, keep bits 0xA71F and save the updated supervisor A7 before switching to USP if S clears. [Motorola Table D-12](https://retronik.silicium.org/DOCUMENTS/Info/Motorola/680x0/Motorola%20MC68000%20Programmers%20Reference%20Manual%20Ed.5%20%28Motorola%201984%29.pdf#page=103) gives the aggregate timings.
* [Logical operations](logic.omg) cover byte, word and long AND, ANDI, OR, ORI, EOR, EORI and NOT. They preserve X, set N and Z from the result width and clear V and C. [OR and AND](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L1088-L1127) accept a data source and Dn destination or a Dn source and alterable memory destination. [EOR](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L1438-L1460) allows Dn as its destination too. [Immediate logic](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L202-L229) and [NOT](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L597-L618) target Dn or alterable memory. Each memory destination is resolved once, read and written back. Long reads start with the high word and long writes start with the low word.
* [NEG](https://68k.hax.com/NEG) and [NEGX](https://68k.hax.com/NEGX) use [subtraction from zero](arithmetic.omg) with the same destination modes, transfer order and clocks as CLR. NEG ignores incoming X. NEGX also subtracts X and preserves Z for a zero result, so a cleared Z stays clear across limbs. The [negation tests](negate_tests.omg) cover extrema, chained borrow, partial writes and invalid destinations.
* [CLR](https://68k.hax.com/CLR) accepts byte, word and long data-alterable operands. It preserves X, sets Z and clears N, V and C. The original 68000 reads memory even when clearing it. A long operand is read high word first and written low word first, including non-predecrement modes. See the [bus notation](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L129-L133) and [timing table](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L597-L618). Register clears take 4 clocks for byte or word and 6 for long. Memory clears take 8 or 12 clocks respectively plus source effective-address time.
* [BTST, BCHG, BCLR and BSET](bits.omg) accept register and immediate bit numbers. The index wraps modulo 32 for Dn and modulo 8 for byte operands. Only Z changes and it reflects the original bit. BTST allows PC-relative operands and its dynamic form also supports an immediate destination. The other three always write back, even when memory already contains the result. Modifying bits 16–31 of Dn takes two extra clocks per the [Yacht timing tables](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L264-L350).
* [Shifts and rotates](shifts.omg) cover ASL, ASR, LSL, LSR, ROL, ROR, ROXL and ROXR. An immediate count of zero encodes eight. Register counts use the low six bits, including when the count and destination share a register. Zero counts preserve X and clear C except that [ROXL and ROXR](https://retronik.silicium.org/DOCUMENTS/Info/Motorola/680x0/Motorola%20MC68000%20Programmers%20Reference%20Manual%20Ed.5%20%28Motorola%201984%29.pdf#page=81) copy X to C. ASL records any sign change, including intermediate ones. [Motorola Table D-7](https://retronik.silicium.org/DOCUMENTS/Info/Motorola/680x0/Motorola%20MC68000%20Programmers%20Reference%20Manual%20Ed.5%20%28Motorola%201984%29.pdf#page=101) charges two clocks per position even for complete rotations. Memory forms shift or rotate one word by one position with one read and one write to the same address. Later bit-field encodings stop as unsupported.

ADDA, SUBA, ADDQ and [SUBQ](https://68k.hax.com/SUBQ) to An update the entire address register and preserve the condition codes. ADDQ.W to An costs eight clocks per [Motorola Table D-5](https://retronik.silicium.org/DOCUMENTS/Info/Motorola/680x0/Motorola%20MC68000%20Programmers%20Reference%20Manual%20Ed.5%20%28Motorola%201984%29.pdf#page=101) and the [Yacht timing notes](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L947-L977). Long memory additions and subtractions write the low word first. [ADDX.L or SUBX.L with predecrement](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L1350-L1358) also reads each low word first.

SUB sets C and X on borrow. [SUBX](https://68k.hax.com/SUBX) includes the incoming X and can clear Z but never sets it, allowing a sequence of limbs to report zero. Comparisons use the same subtraction flags while preserving X and discarding the result. [CMPA.W](https://68k.hax.com/CMPA) sign-extends the source and compares all 32 address bits. [CMPM](https://68k.hax.com/CMPM) postincrements the source before resolving the destination, including when both operands use the same register. CMPI accepts only data-alterable destinations. See the Yacht timing tables for [immediate comparisons](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L240-L260) and [CMP, CMPA and CMPM](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L1375-L1436).

[MOVEM](https://68k.hax.com/MOVEM) visits the mask in bit order, reversing the register numbering for predecrement stores. The 68000 uses the original base when it is in the store list. Postincrement loads finish with the updated base even when it was in the list. The final discarded operand word of a load goes through the same bus, so even an empty mask can cause an access fault.

[PEA](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L667-L682) computes the full effective address before decrementing A7 and pushes it without reading the addressed operand. [LINK and UNLK](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L921-L930) transfer the frame pointer high word first. [LINK A7 saves the original A7](https://www.t2e.pl/News/bety-i-svny.406/amiga-winuae-4.3.0-beta-vii-71219.20597). UNLK A7 replaces A7 with the popped value. [Scc](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L1005-L1027) takes six clocks for a true register result and four for false. Memory destinations always receive a byte read followed by a write, even for ST and SF.

A failed step reports its original PC, opcode when available and the first rejected transfer. Unsupported opcodes, privilege violations and address or bus errors leave the CPU and retirement counters unchanged. Earlier bus transactions can have effects, including the first word of a split write. Stop on a failure. Retrying against modified peripherals can change the outcome.

## Test and set

[TAS](https://68k.hax.com/TAS) tests the low byte before setting bit 7.
It preserves X, sets N and Z from the original byte and clears V and C.
Only Dn and alterable memory are valid. [Timing](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L763-L776)
is four clocks for Dn or ten plus byte source addressing time for memory.

The default `step` issues a byte read and write to one resolved address,
even if bit 7 was already set. Boards whose bus controller drops the
locked write can use [step_with_tas](cpu.omg) with
[`TasWrite::Suppressed`](bus.omg). This retains the read, address
update, flags and clocks. Register destinations still set bit 7.
The [tests](logic_tests.omg) exercise both policies and fault ordering.

## Packed decimal arithmetic

[ABCD](arithmetic.omg) adds two packed decimal bytes and X. The data register form preserves the upper 24 bits. The memory form predecrements and reads the source before resolving the destination, including two decrements when the registers alias. Byte decrements of A7 use two bytes. The [MC68000 timing table](https://www.nxp.com/docs/en/reference-manual/MC68000UM.pdf#page=125) gives 6 clocks for registers and 18 for memory.

[SBCD](https://68k.hax.com/SBCD) subtracts the source byte and X from the destination. It shares the ABCD operand order and timing. X and C report decimal borrow. The [68000 model](https://github.com/tonioni/WinUAE/blob/master/gencpu.cpp#L5586-L5619) uses the binary borrow for the tens correction and includes the units correction when setting X and C. V records a change from set to clear in the sign bit during subtraction correction.

[ABCD sets X and C on decimal carry](https://68k.hax.com/ABCD). For both instructions a nonzero result clears Z, and zero leaves Z unchanged. For the undefined N and V flags the interpreter follows the [WinUAE 68000 convention](https://github.com/tonioni/WinUAE/blob/master/gencpu.cpp#L5802-L5836). N follows the corrected sign bit and ABCD sets V on a change from clear to set during decimal correction. [Tests](tests.omg) cover carry and borrow chains, aliasing and faults at each operand transfer.

## Word bounds checks

[CHK.W](https://www.nxp.com/docs/en/reference-manual/M68000PM.pdf#page=172)
tests the signed low word of Dn against zero and a signed word data
source. Equality at either end succeeds. A failure enters vector 6
with the PC after the operand. An address register source or reserved
addressing mode takes vector 4 at the opcode instead.

The [comparison](compare.omg) leaves Dn and X intact. For the
[68000 condition codes](https://github.com/tonioni/WinUAE/blob/master/newcpu_common.cpp#L960-L977),
N and Z follow the tested word while V and C clear. Motorola leaves
Z, V and C undefined. The [upper bound is tested first](https://github.com/tonioni/WinUAE/blob/master/gencpu.cpp#L8124-L8144).
The [timing table](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L784-L820)
gives 10 clocks for success, 38 when above the upper bound and 40
when only the sign check fails. Add the word source addressing time.
The [tests](check_word_tests.omg) include exception return, postincrement
and faults during the source read, frame writes and vector fetch.

## Word multiply and divide

[MULU and MULS](muldiv.omg) use the low word of Dn and a data source word, replacing Dn with the 32-bit product. Both preserve X, set N and Z from the product and clear V and C. [Multiply timing](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L1234-L1256) is 38 clocks plus two per set source bit for MULU or two per source bit transition for MULS, including the transition from an implicit zero below bit 0. Add the word source addressing time.

[DIVU and DIVS](https://www.nxp.com/docs/en/reference-manual/M68000PRM.pdf#page=200) divide all 32 bits of Dn by a word, packing the remainder above the quotient. DIVS truncates toward zero and gives a nonzero remainder the sign of the dividend. N and Z reflect the quotient, X is preserved and V and C clear on success. An overflowing quotient leaves Dn intact and still retires, including operand addressing effects. The [68000 overflow flag model](https://github.com/tonioni/WinUAE/blob/master/newcpu_common.cpp#L875-L957) sets N and V and clears Z and C. Motorola leaves N and Z undefined on overflow.

The [division timing](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L1144-L1222) uses the first 15 quotient decisions. DIVU also accounts for carry from the partial remainder. An absolute quotient too large for 16 bits costs 10 clocks unsigned or 16–18 clocks signed before addressing. Overflow of only the signed range takes the full division time.

A zero divisor enters [vector 5](https://www.nxp.com/docs/en/reference-manual/MC68000UM.pdf#page=92) in [38 clocks plus source addressing](https://www.nxp.com/docs/en/reference-manual/MC68000UM.pdf#page=127). The six-byte frame saves the PC after the operand. Dn and X survive. For the [68000 condition codes](https://github.com/tonioni/WinUAE/blob/master/newcpu_common.cpp#L862-L873), DIVS sets Z and DIVU tests the dividend's high word for N and Z. Both clear V and C. A failed source transfer takes precedence. The public `DivideByZero` status remains for compatibility.

## Peripheral transfers and software traps

[MOVEP](https://68k.hax.com/MOVEP) uses a signed displacement and a constant bus lane. [Word and long transfers](movep.omg) issue two or four byte accesses from most to least significant, advancing the address by two after each. A word load preserves Dn bits 31–16. The instructions leave the condition codes unchanged and cost [16 or 24 clocks](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L354-L366).

[TRAP](https://68k.hax.com/TRAP) selects vector 32 through 47. [TRAPV](https://68k.hax.com/TRAPV) uses vector 7 when V is set and otherwise retires in four clocks. Taken traps save the following PC and old SR, clear trace and switch to supervisor mode without changing the interrupt mask. They retire once and cost [34 clocks](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L1518-L1529). [RTR](https://68k.hax.com/RTR) takes 20 clocks, restoring only CCR and PC from the active stack. [Focused tests](transfer_tests.omg) check the byte sequence, wraparound, fault ordering, stack switching, TRAP followed by RTE and the unprivileged return.

## Illegal instruction exceptions

`ILLEGAL` ($4AFC) and invalid effective addresses for NEGX, CLR, NEG,
NOT, TST and TAS take [vector 4](https://www.nxp.com/docs/en/reference-manual/MC68000UM.pdf#page=99).
The original 68000 excludes address registers, PC-relative operands,
immediates and reserved modes for these operations. The CPU stacks
the opcode address before reading any extension or operand. An unchanged
RTE retries the instruction. Entry takes [34 clocks](https://www.nxp.com/docs/en/reference-manual/MC68000UM.pdf#page=127).
Other undecoded instruction families still return `Unsupported`.

## Line A and line F exceptions

On the original MC68000 every word starting with hex A or F invokes
the guest emulator through [vector 10 or 11](https://www.nxp.com/docs/en/reference-manual/MC68000UM.pdf#page=92)
respectively. The [exception frame](irq.omg) points to the
[opcode itself](https://github.com/kstenerud/Musashi/blob/master/m68kcpu.h#L1800-L1846).
The handler can inspect the word, update the saved PC and use RTE.
An unchanged frame retries the same word. As with a taken TRAP, the
interpreter counts one completed step and charges
[34 clocks](https://github.com/kstenerud/Musashi/blob/master/m68kcpu.c#L130-L141).
The [tests](transfer_tests.omg) cover both vectors, user and supervisor
stacks, retry, skip, vector fetch failure and odd handler addresses.

## RESET and STOP

The privileged [RESET and STOP instructions](status.omg) cost
[132 and 4 clocks](https://www.nxp.com/docs/en/reference-manual/MC68000UM.pdf#page=126)
respectively. RESET reports `reset_output` in its step result. The board
decides which peripherals see the pulse. Registers and stack stay intact.

[STOP](https://www.inf.pucrs.br/calazans/undergrad/orgcomp_EC/mat_microproc/ProgManual_68000_1.pdf#page=248)
loads the immediate through the normal SR mask and stack selection,
retires and sets `Cpu.stopped`. A further step returns `Stopped` with
the following PC and no fetch or elapsed clocks. The board advances its
own devices while waiting. Reset or successful interrupt entry clears
the latch. Masked interrupts and failed entries leave it set. Trace
exceptions remain unmodeled.

## Autovectored interrupts and RTE

At an instruction boundary, the board selects its highest pending interrupt. Check `accepts_interrupt(@cpu, level)` before calling `autovector::<B, P>(@mutable cpu, @mutable pins, level)`. Acknowledge the selected source only on successful entry. Level 0 and masked requests return an unchanged CPU and `Ok` without bus traffic. Levels above 7 return `Unsupported`. Levels 1–6 must exceed SR's priority mask. Each level 7 call represents a fresh edge or an unmasked request. The board tracks the line so a held, masked level 7 does not retrigger on every instruction. See [Motorola interrupt processing](https://www.silicon-ark.co.uk/datasheets/M68000-user-manual-9th-edition-motorola.pdf#page=98).

[Interrupt entry](irq.omg) saves the current SR and next PC in a six-byte supervisor frame, selects supervisor mode, clears trace and sets the interrupt mask to the accepted level. The [vector address](https://www.silicon-ark.co.uk/datasheets/M68000-user-manual-9th-edition-motorola.pdf#page=92) is `4 × (24 + level)`. The result carries the interrupted PC and opcode zero. Entry costs 44 nominal clocks and retires no instruction. The next step fetches the handler. Privileged [RTE](https://retronik.silicium.org/DOCUMENTS/Info/Motorola/680x0/Motorola%20MC68000%20Programmers%20Reference%20Manual%20Ed.5%20%28Motorola%201984%29.pdf#page=82) uses 20 clocks and retires once. It reads the entire supervisor frame before restoring SR, PC and the active stack bank.

The transfer order follows [Yacht](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L1500-L1516) and [WinUAE's 68000 model](https://github.com/tonioni/WinUAE/blob/master/newcpu.cpp#L2846-L2869). Entry writes PC low, SR, then PC high, followed by the two vector reads. Odd handler or return addresses cause a fetch address error. On a fault the CPU remains unchanged and completed stack writes remain visible.

The interrupt and software trap paths use the ordinary six-byte frame. No device-supplied vectors, fault frames, trace traps, prefetch queue, speculative reads or cycle-level handshaking are modeled. The [Motorola timing tables](https://www.silicon-ark.co.uk/datasheets/M68000-user-manual-9th-edition-motorola.pdf#page=118) assume a four-clock interrupt acknowledge. The board supplies any additional wait time.

## Verification

Run `omega build --offline --compare-tests processors/m68k/build.omg`. The [synthetic bus tests](tests.omg) cover reset, address masking, flags, stack exchange, paired transfer order, conditional execution, read-modify-write, faults and replay. The [status tests](status_tests.omg) exercise supervisor and user access, register masks, stack switching and faults on the extension, operand read and write. The [stack and register tests](stack_tests.omg) cover width, flags, A7 aliases, frame access order, conditional writes and unsupported encodings. The [logical instruction tests](logic_tests.omg) check both directions, immediate widths, read and write order, addressing side effects, invalid modes and partial writes. The [multiply and divide tests](muldiv_tests.omg) cover operand timing, signed extrema, overflow, divide by zero and failed source reads.

Two native runs used [SingleStepTests/m68000 v1](https://github.com/SingleStepTests/m68000/tree/64b253116a3de04aaac4346c43680960dc9b67e5/v1), generated from MAME. The 118 files covered ADD, ADDX, SUB, SUBX, NEG, NEGX, CMP, AND, OR, EOR, NOT, CLR, MOVE, TST and all eight shifts and rotates in byte, word and long sizes, MOVE.q, both sizes of ADDA, SUBA, CMPA, MOVEA and MOVEM, MOVE to and from SR and USP, MOVE to CCR, ANDI, ORI and EORI to CCR and SR, BTST, BCHG, BCLR, BSET, Bcc, BSR, DBcc, JMP, JSR, RTS, RTE, RTR, TRAP, TRAPV, MOVEP.W, MOVEP.L, LEA, SWAP, EXT.W, EXT.L, EXG, LINK, UNLK, PEA, Scc, MULU, MULS, DIVU, DIVS and NOP. The eight addition files included 297 immediate and 2,566 quick encodings. Counting opcodes in the initial memory images of the 13 subtraction and comparison files identified 337 SUBI, 2,555 SUBQ, 630 CMPI and 784 CMPM cases, including fault stops. Subtract four from both recorded prefetch PCs to compare architectural PCs. Map A7 according to SR.S and allow stores to previously unlisted RAM words.

Both runs produced the same results across 295,000 cases. In 231,632 successful steps including software traps, the architectural registers, reported final memory words and clock count agreed. The remaining 63,368 cases were checked only for an address-error or privilege stop. The MOVEP, RTR, TRAP and TRAPV files contributed 11,285 full matches and 1,215 RTR address-error stops. The six NEG and NEGX files contributed 11,172 ordinary matches and 3,828 address-error stops. The four multiply and divide files contributed 6,113 ordinary matches and 3,887 address-error stops. Divide by zero was covered by synthetic tests only. The nine OR, EOR and NOT files contributed 16,390 ordinary matches and 6,110 fault stops. The eight files for SWAP, EXT, EXG, LINK, UNLK, PEA and Scc contributed 18,885 ordinary matches and 1,115 fault stops. The eight files for MOVE from SR, MOVE to CCR and immediate logic on CCR and SR contributed 14,296 ordinary matches and 5,704 fault stops. The 13 subtraction and comparison files contributed 23,741 ordinary matches and 8,759 fault stops. The 24 shift and rotate files contributed 57,752 ordinary matches and 2,248 fault stops. No cases were unsupported. The vector comparison excludes interrupt entry, fault handling and bus-cycle timing. The source is an emulator and supplies no direct silicon measurements.
