# Audio devices

Add `Silicon/audio` to the caller's build plan and import the device
from `{silicon_audio}`. Each chip is a copyable value. The caller supplies
time and retains the output. No chip reads a host clock or global buffer.

The [AICA subsystem](aica/README.md) has its own build plan and package, `silicon_aica`.

## YM2612

Start with a zeroed [Ym2612](ym2612.omg). Use `write` for the four
byte ports and `status` for the busy and timer flags. The address latch
is shared by both data ports. Rejected writes return false. The caller
decides how to expose an unsupported access on its bus.

* One input clock is seven ticks. This fixed unit preserves the timing
  of a write between chip clocks. BUSY begins at the next internal
  edge and lasts 32 internal clocks.
* Call `advance` up to each external write and output boundary.
  Timer A, the [LFO](lfo.omg), CSM and the DAC share a 144-clock
  divider. Timer B divides by a further 16.
* Call `sample` once at each output boundary, normally every
  `SAMPLE_TICKS`. Read the signed FM pair in `synth` and the separate
  held pair in `dac`. Keep the caller's output schedule when asserting
  chip reset. A bulk timer advance alone cannot reconstruct past FM
  output or intermediate CSM attacks.

[FM synthesis](fm.omg) uses a 20-bit phase and integer approximations
for the waveform, attenuation and envelope. This is a sample-rate
model. Slot-level contention, SSG-EG and analog output remain open.

## Sega integrated PSG

Start with [power](psg.omg), then call `write`, `advance` and
`signed_sample`. A tick is 1/15 of an input clock. The divider
advances every 16 clocks. Muting a channel leaves its counters running.
The unipolar `sample` is also available. The caller supplies the balance
between PSG, FM and DAC and owns any resampling.

Run `omega build --offline --compare-tests audio/build.omg`.
The [YM2612 tests](ym2612_tests.omg) cover edge ordering, bank latches,
operator routes, modulation and copied state. The [PSG tests](psg_tests.omg)
compare batched tone and noise advances against short steps.

These models originated in [Nostalgia's Genesis core](https://github.com/CathedralOS/Nostalgia/tree/9d92fafe/consoles/genesis/core). See its [implementation sources](https://github.com/CathedralOS/Nostalgia/blob/9d92fafe/consoles/genesis/PROVENANCE.md) for hardware references and assumptions.
