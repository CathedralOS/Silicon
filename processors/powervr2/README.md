# PowerVR2

Start at [the tile accelerator](ta/ta.omg). The caller selects the register port or polygon FIFO, supplies reset state and owns video memory. The package depends only on Silicon core and Omega. It has no CPU, physical address map, interrupt controller or host display dependency.

- Program the TA with `write` and inspect latched setup through `read`. List initialization checks the fixed blocks and parameter range before accepting polygons. The current memory profile is 8 MiB.
- After address decoding, pass one 32-byte packet to `burst`. [Packet decoding](ta/ta_packets.omg) retains partial strips and clip state. `required_words` reports which input lanes the current packet needs. The caller must consume each returned primitive before the next packet.
- [Object lists](ta/ta_objects.omg) encode tile-local triangle selections and validate previously written entries against strip boundaries. Stage a fresh bin when restoring a list. Discard the staged bin if validation fails.
- [Textured triangle output](ta/ta_mesh.omg) writes Skip 3 parameters and pointers. The caller supplies the clipped tile rectangle and the tile count from the active layout. A fixed block must include its end link. Overflow allocation is unsupported.

Run `omega build --offline --compare-tests processors/powervr2/build.omg` from the Silicon root. The [tests](ta/tests.omg) use synthetic packets and memory with no console initialization.
