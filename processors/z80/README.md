# Z80

Start with [cpu.step](cpu.omg) in the `silicon_z80` package. Construct state
with [bus.reset](bus.omg) and implement `Bus<B>` for the caller's memory.
Both callbacks take a 16-bit address. The `io` flag selects port space.
Copy the CPU and the caller's devices together to checkpoint a machine.

The main and alternate register arrays use B, C, D, E, H, L, F, A order.
[Operands](operands.omg) handles register pairs and IX/IY substitutions.
[Arithmetic](alu.omg) computes flags. [Control](control.omg) handles calls,
returns and exchanges. [Extended operations](extended.omg) covers CB,
indexed CB and ED groups including one iteration per block repeat.

Pass the INT level and acknowledge byte to `step`. Mode 0 executes the
supplied opcode, mode 1 enters $0038 and mode 2 reads the vector through I.
Call `nmi` on an NMI edge at an instruction boundary. Each call returns
elapsed T-states and updates `cycles`. HALT continues in four-state steps.
Redundant DD/FD prefixes can yield with `prefix` set so an endless stream
stays bounded. Resume with `step` before delivering an NMI.

Timing uses [instruction totals](https://www.pastraiser.com/cpu/Z80/Z80_opcodes.html).
The caller supplies wait states and device timing. Bus pins within a cycle,
RETI daisy-chain signaling and undocumented WZ and Q state are outside the
model. Some undocumented flags can differ from physical CPUs.

Run the [processor tests](tests.omg) from the Silicon root.

~~~sh
omega build --offline --compare-tests processors/z80/build.omg
~~~
