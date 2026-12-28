# AArch64

`silicon_arm64` executes little-endian A64 instructions over
[`HardwareBus64`](../../core/bus.omg). The caller supplies the board and
all memory. No host services are used by the processor.

```omega
use {silicon_arm64}/cpu.omg;

mutable state: |cpu|::Cpu = |cpu|::create(entry);
let stop: |cpu|::Exit = |cpu|::run::<Board, Bus>(@mutable state, board, budget);
```

The budget counts instructions. `step` executes one. `Exit::Budget`
indicates completion. WFI retires before returning `Waiting`. BRK, HLT,
SVC and HVC expose their immediate and stop at the original PC.
Unsupported encodings report the raw word. An unaligned PC stops before
fetch. The board handles mapped MMIO in ordinary data cycles. On a
`BusFault`, inspect the failed access and store value. Register updates
and writeback are deferred until all data cycles succeed. For a failed
second pair access, `completed == 1` means the first bus transaction
already occurred. Avoid blindly retrying a side-effecting transaction.
Timing is one cycle per fetch attempt plus reported bus waits.

## Execution profile

Flat physical addresses, X0–X30, SP, PC and architectural NZCV bits.
W writes zero-extend. Register 31 selects SP or zero according to the
encoding. Integer support includes wide moves, ADR/ADRP, add/subtract
and carry, logical immediates and shifts, bitfields, extract, conditional
select, multiply-add/subtract, division, branches, calls and returns.
Scalar loads/stores include signed extensions, literal, register and
immediate addressing, pre/post-indexing and pairs. The bus determines
data alignment behavior. Constrained overlapping writebacks are refused.
The profile omits floating point, SIMD and exclusive accesses.

The CPU starts at EL1h with DAIF masked. `sys` tracks the EL1 system
registers, stack selection, exception frame and physical and virtual
[generic timers](https://documentation-service.arm.com/static/651fbd69bc48b0381ce0e06c).
The board advances the counter explicitly with `tick(cpu, clocks)`. The
default frequency is 62.5 MHz. `physical_timer` and `virtual_timer`
report the interrupt output levels. `until_timer` returns ticks until
the earliest future unmasked deadline, or zero if none.

Set `deliver_exceptions` to vector SVC to EL1 and enable `irq(cpu)`
injection from a board-owned interrupt controller. IRQ returns false
while masked. ERET restores EL0t, EL1t or EL1h. These are the supported
[exception paths](https://documentation-service.arm.com/static/67ac57fb091bfc3e0a9479cc).
Unsupported system registers and attempts to enable translation stop
at the instruction. Cache and TLB maintenance for this uncached profile
has no effect.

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
