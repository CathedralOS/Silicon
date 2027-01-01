# AICA audio subsystem

The [battery-backed RTC](rtc/rtc.omg) uses a separate master tick input. Supply a positive, fixed number of ticks per second. Rebase when the master timeline restarts to retain seconds and fractional phase while disabling writes. The [clock tests](rtc/tests.omg) exercise wrap, carry and failed accesses.

Start at [the voice register file](voices.omg) for both bus masters. Select the chip before calling `read` or `write`. Pass local offsets to `mapped` and use the original bus access for lane strobes. The caller owns wave memory and signal routing. [Voice tests](voice_tests.omg) check key execution, monitor readback and reserved slots.

## ARM7DI

[The sound CPU](arm/sound_cpu.omg) runs the existing [ARM7DI](../../processors/arm/arm7di.omg) through a caller-supplied bus. Call `sync` once per master boundary with a fixed clock ratio of at most one ARM cycle per boundary. The first reset assertion clears phase and debt. Release arms execution. Instruction effects occur on issue and later cycles consume debt. Repeating a tick cannot retrigger an edge.

Connect [the ARM bus](arm/arm_bus.omg) to shared wave memory with the installed address mask, voice registers and [reset and mode latch](arm/control.omg). Preserve the processor, phase, control and memory across a split. [ARM tests](arm/tests.omg) exercise mirrored stores, interrupt entry, fault stops and reset at a synthetic clock ratio.

## Playback

[Playback](playback.omg) batches key changes and advances signed PCM8, PCM16 or [ADPCM](adpcm.omg) from caller-owned wave memory. Supply the mask of the installed wave address lines independently of the available backing length. Failure in a later slot leaves the entire sample retryable. See [the playback tests](playback_tests.omg) for mirror wrapping, partial backing and decoder saturation.

The [AICA sound-block manual](https://manuals.plus/m/d260f79355dbff7664bdab58c9b8c9bc4b04fa272fdfc7c933ea28a47a167836.pdf#page=9) defines PCMS, LPCTL and sample addressing. Both PCM widths support one-shot and forward-loop playback. Only PCM16 requires an even start. PCM8 occupies the high byte of the signed 16-bit source sample. Loop bounds count samples from the byte address. A loop carries fractional pitch past the end, while a one-shot clears KYONB on the last committed sample. Standard ADPCM remains one-shot only.

### Long streams

The [AICA manual](https://manuals.plus/m/d260f79355dbff7664bdab58c9b8c9bc4b04fa272fdfc7c933ea28a47a167836.pdf#page=9) marks PCMS 3 as prohibited. [KallistiOS](https://kos-docs.dreamcast.wiki/group__audio__aica__samples.html) identifies this mode as long-stream ADPCM. The model assumes the [four-sample end alignment](https://github.com/flyinghead/flycast/blob/master/core/hw/aica/sgc_if.cpp#L756-L762) and [continuous predictor](https://github.com/flyinghead/flycast/blob/master/core/hw/aica/sgc_if.cpp#L1030-L1073) used by Flycast. These assumptions lack hardware measurements.

The stream uses the standard quantizer. When looping, the decoder consumes the remaining nibbles through the aligned end and resumes at LSA with its prediction and step intact. Multiple crossings in a single sample preserve fractional pitch. A failed fetch during a skip rolls back every voice on that edge.

## DSP access

[DSP registers](dsp_bus.omg) expose the existing [effect processor](../../processors/aica_dsp/README.md) through the audio bus. Supply the wave address mask and call `sample_blocked` only at a sample edge. On a fault, retain the pipeline and retry with the same tick. [Register tests](dsp_tests.omg) cover packed slots, ring wrap and suppression of duplicate samples.

## Interrupts

Start at [interrupts](irq.omg) for the two interrupt banks, three sample-driven timers, MIDI queue occupancy and ARM-side FIQ level. Call `sample` once per committed sample edge and pass its absolute tick. Repeated ticks preserve pending clears and FIFO phase. Route `drive` changes to the receiving interrupt controller using the board's pin assignment.

[Tests](irq_tests.omg) cover timer phase changes, FIQ priority and recapture, independent main output transitions and fractional transmit timing. Run `omega build --offline --compare-tests audio/aica/build.omg`.
