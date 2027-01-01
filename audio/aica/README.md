# AICA audio subsystem

## Playback

[Playback](playback.omg) batches key changes and advances PCM16 or [standard ADPCM](adpcm.omg) from caller-owned wave memory. Supply the mask of the installed wave address lines independently of the available backing length. Failure in a later slot leaves the entire sample retryable. See [the playback tests](playback_tests.omg) for mirror wrapping, partial backing and decoder saturation.

## DSP access

[DSP registers](dsp_bus.omg) expose the existing [effect processor](../../processors/aica_dsp/README.md) through the audio bus. Supply the wave address mask and call `sample_blocked` only at a sample edge. On a fault, retain the pipeline and retry with the same tick. [Register tests](dsp_tests.omg) cover packed slots, ring wrap and suppression of duplicate samples.

## Interrupts

Start at [interrupts](irq.omg) for the two interrupt banks, three sample-driven timers, MIDI queue occupancy and ARM-side FIQ level. Call `sample` once per committed sample edge and pass its absolute tick. Repeated ticks preserve pending clears and FIFO phase. Route `drive` changes to the receiving interrupt controller using the board's pin assignment.

[Tests](irq_tests.omg) cover timer phase changes, FIQ priority and recapture, independent main output transitions and fractional transmit timing. Run `omega build --offline --compare-tests audio/aica/build.omg`.
