# Finding a processor

Start with the instruction that differs from the reference run. The chip package owns decode, registers and exception order. Its caller supplies the memory map, interrupts and time budget.

| Question | Start here |
| --- | --- |
| How does a 68000 access the bus while the sound CPU runs? | Check the separate [68000](m68k/README.md) and [Z80](z80/README.md) bus contracts. The board schedules their grants. |
| Where does an ARM or Thumb block become Omega code? | Follow the [ARM tier guide](arm/README.md) into [memory lifting](arm/tier2_memory/lift.omg) and [block emission](arm/tier2_memory/block.omg). |
| Which MIPS execution path ran? | Start at the [MIPS guide](mips/README.md). Compare [R3000A cached blocks](mips/fast_chain.omg) with the [VR4300 paths](mips/vr4300/README.md). |
| Where do I trace floating-point behavior? | Start with the [SH-4 FPU](sh4/floating/README.md) or the [PowerPC driver](ppc/gekko_broadway.omg). |
| Which x86 package should I open? | Use [reset](x86-reset/README.md) for startup, [CPU execution](x86/README.md) for architectural state and [translation](x86-translate/README.md) for generated code. |

The [repository catalog](../README.md) lists the other processors and devices.
For a timing discrepancy, follow the processor's grant back through
[execution](../execution/README.md) before changing a shared clock or bus.
