# MOS processor family

The first target is the binary-arithmetic 6502 in the NTSC Ricoh 2A03.
The D bit survives stack operations, but ADC and SBC ignore it. A stock
NMOS 6502 with decimal arithmetic would require a distinct profile.

Supply a static [Bus](cpu.omg) implementation. Return a zero-extended byte
for every read, including dummy reads. Advance board time by one CPU clock
for each read or write. The stalled callback reports whether RDY extended
the last read. It consumes no clock. Return false for a board without DMA.
The vector callback consumes no cycle. It allows a
board to redirect an IRQ or BRK to a late NMI after the return PC is pushed.

Use power(), then interrupt with vector 0xFFFC and brk false for the
seven-cycle reset sequence. Call step once per instruction. Inspect jammed
before stepping again. The board drives external IRQ, NMI and DMA. The
irq_masked field reflects the instruction poll, including delayed I changes.
short_branch indicates an early interrupt poll on a taken same-page branch.
long_branch signals a page crossing with an additional interrupt poll.
vectoring suppresses a second interrupt until the handler executes.

The decoder covers 256 byte values, including jam encodings. Unstable
unofficial instructions use deterministic approximations. Timing is visible
on the bus, while the public stepping boundary is an instruction.

Run `omega build --compare-tests processors/mos/build.omg` from Silicon.

## Interpreter windows

Use [run_window](cpu.omg) between block probes when instruction bytes
are contiguous and immutable, low RAM has no observable strobes and
the board can guarantee uninterrupted clocks. Supply code beginning
at PC, an independent writable RAM slice starting at address zero
(including the stack), a zeroed `WindowResult`, and both cycle and
instruction limits. Poll interrupts and handle jam or vector state
before entry. Limit the run to one instruction if a pending IRQ can
be unmasked. The caller commits the reported cycles and final data
latch before visiting any device.

For read-only data outside low RAM use [run_mapped](cpu.omg) with
a static `ReadMap`. The callback receives a borrowed image, mapping,
tentative address and effective address. Return 256 if either read
could touch a device, including the last fetch of RTS or an indexed
page crossing. Declining leaves the current instruction untouched.
Writes stay in RAM. Both entry points support stack pushes and pulls,
zero-page indirect addressing and returns into readable memory.

The window reuses the interpreter's decode table, flag operations
and ALU. It stops on control transfers and leaves unsupported or
out-of-range instructions for `step`. Three available fetch bytes
and seven available clocks cover the longest accepted instruction.
[Window tests](window_tests.omg) compare accepted opcodes against
physical bus execution, including RAM, clock count and the last byte.

## Binary 6502 basic blocks

For a fixed image and mapping policy, [probe_block](blocks/cache.omg)
returns a cache slot or 256 for interpreter fallback. A 1,024-entry
table remembers rejected PC and physical mapping pairs separately.
Miss tags can only request fallback. A positive hit always checks the
current instruction bytes. Reset the cache when replacing the image
or changing the RAM window.

[lifter.omg](blocks/lifter.omg) accepts up to eight immediate or zero-page
accumulator operations, index loads and stores, immediate and zero-page
CPX and CPY, register transfers, INX, INY, DEX, DEY, CLC, SEC and NOP. An absolute JMP or same-page conditional
branch can exit anywhere. Only an exit to the entry PC repeats. Without a
terminator, at least three supported instructions form a straight-line
prefix. The first unsupported operation stays with ordinary stepping.

Use `basic_block` and `lookup_block` when the board handles one-shot exits.
The original `lift` and `lookup` only return self-loops.

### Borrowing linear RAM

For absolute LDA and STA, set both the cache and pack `ram_size` to
the size of a side-effect-free window starting at zero, before lookup
or profile restore. Keep that policy fixed with the image. Pass the
same RAM to `execute.run_ram` and to the emitted entry. The default
size of zero keeps packet-only consumers on their original subset.

The [decoder](blocks/lifter.omg) admits plain, X and Y addressing only
when every possible access stays in that window above the forwarded
zero page. Indexed reads require a page-aligned base to fix their cost.
Use `execute.bus_latch` to recover the final data bus value. The decoded
executor checks the block extent and generated code checks the full
pack extent before effects. A short slice returns zero iterations.

Supply contiguous immutable bytes up to the mapping boundary, including
any branch or implied dummy fetch. A zero length selects ordinary stepping.
Decimal arithmetic is unsupported. Check the cycle budget before executing
a block. A zero branch means no extra instruction, and a nonzero latch_word
selects a forwarded zero-page cell for the final bus value. On a taken exit
commit target. On a conditional fallthrough commit fallthrough and use the
low byte of target minus fallthrough for the bus latch.

[cache.omg](blocks/cache.omg) checks the PC, physical mapping and code
bytes. Give each image its own cache and use mapping keys below 2^48.
Record completed iterations in a pack during warmup. Freeze the pack
before [emission](blocks/emitter.omg) and recheck `native_slot` on entry.
[execute.omg](blocks/execute.omg) runs the same decoded block without a
compiler. The emitted entry and decoded executor return completed iterations.

The caller supplies A, P and an iteration limit in packet words 0–2,
initializes word 3 to zero, gathers distinct zero-page cells into words
4–11, supplies X and Y in words 12 and 13 and places the native slot in
word 31 of the 128-word state and memory ABI. For an indexed block add X
modulo 256 to each cell address. All its zero-page instructions share the
same index and X stays constant. Commit A, X, Y, P and written cells
on success. Word 3 marks branch fallthrough, which saves one cycle.
A generated single-load poll executes once for a stable branch and
returns the entire iteration budget when taken. The board must exclude
asynchronous changes to the polled cell throughout that interval.
The board owns clock advancement, latch reconstruction and interrupt
polls. Only batch inside a proven window where reads and writes have
no other observers, stalls or device side effects.

### Persistent profiles and compiled links

Use [hot_slots](../../execution/hot_slots.omg) to save the ordered weights
and keys. After decoding, call `cache.rebuild` with the immutable image
and aligned bank size. This re-decodes instructions and rejects entries
outside the image. Use a separate profile per ISA, image and mapping policy.

Compute `cache.sources` once for the frozen pack. Pass that mask to
`cache.prepare_links` once per immutable image borrow to compute
a destination mask for each slot and a PC filter. Start with a zero
filter. A clear bit at `pc & 63` rules out a hit. Still call
`native_slot` on possible hits to verify the current bank and bytes.
Reuse the masks only while the same image and linear window size hold.

For generated chaining, zero-initialize the packet. Supply remaining
cycles and instruction allowance in words 14 and 15. Put the prepared
destination mask for the entry slot in word 16. Pass zero to disable links. Keep the mapping
immutable through the call. For an unchanged zero-page layout and write mask,
a link forwards the packet directly. To permit other links, lend the
first 256 bytes of side-effect-free RAM through the memory slice.
The [link emitter](blocks/links.omg) commits the old stores and reloads
the destination cells only after the mapping and budget checks pass.
A shorter slice disables these transfers. Each linked transfer debits both allowances,
increments word 17 and replaces words 31 and 2 with the new slot and
iteration allowance. The returned count describes only the final block.
Commit its cost and instructions in addition to the allowances already
spent. Use its exit, bus latch and register state. A chain stops after
31 transfers or earlier on a missing link or insufficient budget.
