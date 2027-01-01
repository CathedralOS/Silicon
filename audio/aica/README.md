# AICA audio subsystem

Start at [interrupts](irq.omg) for the two interrupt banks, three sample-driven timers, MIDI queue occupancy and ARM-side FIQ level. Call `sample` once per committed sample edge and pass its absolute tick. Repeated ticks preserve pending clears and FIFO phase. Route `drive` changes to the receiving interrupt controller using the board's pin assignment.

[Tests](irq_tests.omg) cover timer phase changes, FIQ priority and recapture, independent main output transitions and fractional transmit timing. Run `omega build --offline --compare-tests audio/aica/build.omg`.
