# MC68000 interpreter

Use `silicon_m68k` with a board implementing [Bus](bus.omg). Call [reset](cpu.omg) once and then `step` once per instruction. The board owns memory, devices, wait state policy and the execution budget. Check the returned status before advancing time.

* Register state retains all 32 bits. A7 is the active stack pointer. The active USP or SSP mirror follows A7 at retirement.
* The processor requests byte or aligned big-endian word transfers at 24-bit addresses. A byte result or write occupies bits 7–0 regardless of lane. Reads distinguish instruction stream and vector fetches from operand reads. Long accesses consist of two transfers, including the low word first for a predecrement MOVE store.
* A deterministic cold reset initializes SR to 0x2700, loads SSP and PC, and charges 16 clocks for the four vector words. This excludes the external reset pulse, pipeline priming and board wait states.
* The [address decoder](ea.omg) handles register, indirect, postincrement, predecrement, displacement, brief indexed, absolute, PC-relative and immediate operands. It preserves the extension-word base for PC-relative addressing and advances A7 by two for a byte stack access.
* [Execution](cpu.omg) covers MOVE, MOVEA, MOVEQ, MOVE to SR, privileged MOVE to and from USP, [MOVEM](movem.omg), TST, AND, ANDI to data or memory, [ADD, ADDA, ADDI, ADDQ and ADDX](add.omg), NOP and RTS. [Control flow](control.omg) implements all condition predicates, BRA, BSR, Bcc, DBcc, JMP, JSR and LEA. The short displacement 0xFF means −1 on this processor.

ADDA and ADDQ to An update the entire address register and preserve the condition codes. ADDQ.W to An costs eight clocks per [Motorola Table D-5](https://retronik.silicium.org/DOCUMENTS/Info/Motorola/680x0/Motorola%20MC68000%20Programmers%20Reference%20Manual%20Ed.5%20%28Motorola%201984%29.pdf#page=101) and the [Yacht timing notes](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L947-L977). Long memory additions write the low word first. [ADDX.L with predecrement](https://github.com/larsbrinkhoff/m68k-microcode/blob/master/doc/Yacht.txt#L1350-L1358) also reads each low word first.

[MOVEM](https://68k.hax.com/MOVEM) visits the mask in bit order, reversing the register numbering for predecrement stores. The 68000 uses the original base when it is in the store list. Postincrement loads finish with the updated base even when it was in the list. The final discarded operand word of a load goes through the same bus, so even an empty mask can cause an access fault.

A failed step reports its original PC, opcode when available and the first rejected transfer. Unsupported opcodes, privilege violations and address or bus errors leave the CPU and retirement counters unchanged. Earlier bus transactions can have effects, including the first word of a split write. Stop on a failure. Retrying against modified peripherals can change the outcome.

No exception frames, IRQ delivery, trace traps, prefetch queue, speculative reads or cycle-level handshaking are implemented. Successful steps charge aggregate nominal clocks using the [Motorola timing tables](https://www.silicon-ark.co.uk/datasheets/M68000-user-manual-9th-edition-motorola.pdf#page=118). Consult the [programmer's reference](https://retronik.silicium.org/DOCUMENTS/Info/Motorola/680x0/Motorola%20MC68000%20Programmers%20Reference%20Manual%20Ed.5%20%28Motorola%201984%29.pdf) for instruction semantics.

## Verification

Run `omega build --offline --compare-tests processors/m68k/build.omg`. The [synthetic bus tests](tests.omg) cover reset, address masking, flags, stack exchange, paired transfer order, conditional execution, read-modify-write, faults and replay.

A separate native check used [SingleStepTests/m68000 v1](https://github.com/SingleStepTests/m68000/tree/64b253116a3de04aaac4346c43680960dc9b67e5/v1), generated from MAME. The 33 files covered ADD, ADDX, AND, MOVE and TST in byte, word and long sizes, MOVE.q, both ADDA, MOVEA and MOVEM sizes, MOVEtoSR, MOVEtoUSP, MOVEfromUSP, Bcc, BSR, DBcc, JMP, JSR, RTS, LEA and NOP. The eight addition files included 297 immediate and 2,566 quick encodings. Subtract four from both recorded prefetch PCs to compare architectural PCs. Map A7 according to SR.S and allow stores to previously unlisted RAM words.

Across 82,500 cases, 55,888 ordinary instructions agreed on architectural registers, the reported final memory words and clock count. The other 26,612 were checked only for an address-error stop corresponding to a failed bus transaction in the trace or a privilege stop on a user-mode MOVE to SR or transfer to or from USP. This comparison excludes exception handling and bus-cycle timing. The source is an emulator and supplies no direct silicon measurements.
