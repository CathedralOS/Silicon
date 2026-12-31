# x86-64 native translation proof

The emitter generates an Omega module for a runtime hex string or a
fixed verification suite. The generated machines call Silicon's flag
helpers and accept a CPU or a register projection. See
[the package contract](../../processors/x86-translate/) before dispatch.

## Build and verify

From the Silicon root on Linux x86-64 with a matching Omega installation,
use a private build directory. Stop on any nonzero status. The verifier
sources under `verify/` are templates for the generated package, with
dependency paths relative to `build/x86-native/`.

```sh
set -e
omega build --compare-tests --build-dir build/translate-tests processors/x86-translate/build.omg
omega build --build-dir build/x86-emit tools/x86-translate/build.omg
mkdir -p build/x86-native
cp tools/x86-translate/verify/*.omg tools/x86-translate/samples.omg build/x86-native/
build/x86-emit/x86_emit --suite >build/x86-native/generated.omg
build/x86-emit/x86_emit 4801c84831d848c1c0074801c348ffc9 >build/x86-native/single.omg
omega build --build-dir build/x86-verify build/x86-native/build.omg
build/x86-verify/x86_verify
```

For another sequence, pass contiguous hex bytes. For example, the
following translates ADD RAX,RCX and XOR RAX,RBX into `block_0`. Keep
the output separate from the verifier's generated module. The
single-block CLI keeps ordinary register-only admission and emits
`matches` and `run` for the installed provider alongside `block_0`.

```sh
build/x86-emit/x86_emit 4801c84831d8 >build/example.omg
```

An unsupported operation such as `480108` (memory destination), a
truncated encoding such as `48c1c0` or malformed hex returns 1 with
empty stdout. The package API exposes the reason and byte offset.

## Native checks

The reference bus always supports instruction fetches. A load trial
exposes one data read of the expected width at address 0x1000. Store
trials allow one write and one subsequent read at that address per
trip. All other data accesses fault. The verifier runs
the same bytes via `cpu.run` and the generated function. Each accepted
trial must consume the intended instruction count, reach the expected
RIP and produce identical 2,048-byte CPU checkpoints. This
checks all 16 GPRs, RFLAGS, retirement count and the other serialized
state. Decode cache entries are intentionally absent from checkpoints.

| Exit | Check |
| --- | --- |
| 0 | All requested checks passed |
| 1 | Dispatch rejected incorrectly or changed state on refusal |
| 2 | Five-operation 64-bit arithmetic chain |
| 3 | Reversed operands, ADC and SBB immediates, CMP, TEST and dword self-copy |
| 4 | Effective addresses, extended registers, mixed widths and unary operations |
| 5 | Shifts, rotates and masked counts |
| 6 | Midpoint checkpoint and restore |
| 7 | Timing workload final state |
| 8 | Loop retirement, final store or checkpoint disagreement |
| 9 | Qword load into the address base followed by ADC |
| 10 | Dword load through a stack-relative address followed by ADD |
| 64 | Invalid arguments |

Each of the first four blocks runs with 256 deterministic starting states,
including sign boundaries, nonzero high halves, both carry inputs, RF
and wrapping retirement counters. Negative cases change code bytes,
shorten the budget, enable single-step, cross a page and enable paging.
The replay check compares 4,096 interpreter iterations against a
translated run saved after 2,048 iterations and restored into a fresh CPU.
The serialized states must match just before save, immediately after
restore and after the final iteration.

The mixed-width block begins with `4c89ea48c1e2044c8db40a00300000`,
a MOV, SHL and eight-byte LEA observed while Debian started its
partitioner. The reference bus for that block cannot read data, so the address
calculation must work even for an unmapped result. The block ends
with MOVZX from AL, R8W and SPL. This checks the low byte of RSP
with a REX prefix and zero extension into both destination widths.

For each load row the verifier runs 256 seeds. It compares a guarded
register projection against a real memory operand fetched by the
interpreter. The dword case includes dirty upper bits in the supplied
value. The qword case overwrites its own base register. Every seed
also checks that the checkpoint-only entry, a short grant and a
nonzero branch opcode all decline without changing state. The package
tests exercise paging, including a cached 2 MiB data translation,
address and permission failures, crossing a page and stale code.

The verifier also installs the separately generated `single.omg` and
compares its CPU checkpoint against the interpreter for 256 straight-line
seeds and 256 loop seeds, including grants too short for one trip.

The loop check runs `run_0` and `run_4` directly with 256 starting
states each, covering all instruction grants from 0 through 63. The
reference fetches an actual JNZ after the body. The verifier checks
the number of complete trips independently and compares full CPU
checkpoints. One loop decrements RCX with a 64-bit ROL chain. The
other uses R12 as a scaled index before incrementing R12D. It
also exercises a dword LEA with a negative displacement, a read-only operand,
repeated writes to R8, an aliased XOR, a 32-bit ROR, MOV R10,R8,
ADD R10,−128 and TEST. A 32-bit MOV and two MOVZX instructions
follow TEST to check that the last carry writer survives register
copies and INC. The byte self-copy reads AL before clearing the
rest of RAX.

Two additional direct entries outside the seven-row dispatch table
exercise store forwarding over the same 256 seeds and grant range.
`run_7` stores RCX through R13 with a negative displacement and reloads
R14 before ADD, ROL and DEC. `run_8` stores and reloads EAX, then ADC
changes the next dword. The verifier compares the projected final store
with the interpreter's last write, checks one write and read per trip
and verifies untouched state on a short grant. These projection tests
use a synthetic bus. The package tests separately check the paged
guard, including conflicting read and write mappings and code aliases.

For an independent counter, the emitter carries the touched registers
as scalar parameters across taken prefix trips. It names each result
once, forwards that value to later reads and writes each changed
register back once on prefix exit. In the last trip INC or DEC replaces
every arithmetic flag except carry. The emitter starts computing flags
at the last carry writer, or at the counter update if carry is unchanged.
The same rule applies to a single execution of that body.

## Optional timing

```sh
time build/x86-verify/x86_verify --reference
time build/x86-verify/x86_verify --native
time build/x86-verify/x86_verify --installed
time build/x86-verify/x86_verify --loop
```

Each mode runs the five-instruction body of the OsEmu cpu64 ROM 524,288
times and checks RAX, RBX, RCX and retirement. The first three modes
supply the back edge in the harness. The reference uses the byte-fetching
interpreter with caches off. Direct native execution checks the current 16
bytes before each call. The installed version issues a five-step grant
per call. The loop version includes a real JNZ in the guarded interval
and issues one grant for 3,145,728 instructions including branches.
Wall time includes process startup but excludes
translation and compilation. These timings cover this register kernel
only. They cannot establish full-system performance relative to QEMU.

## Initial verification

On Linux x86-64, Omega `67a11e155d7` compiled these sources against
Silicon `81df3f9`. All five package tests agreed in Psi and native
execution. The emitted suite matched the interpreter on 1,024 seeded
cases and the 4,096-iteration replay. Both timing workloads returned
success. Concurrent builds made those elapsed times too noisy for a
performance comparison.

The following CLI checks also passed. Each refused input must exit 1
and leave stdout empty.

```sh
set -e
for input in '' 4 0g 48c1c0 480108 90 f4 6690 664801c8 484801c8 7500 0f05 f001c8 4801c8cc; do
    status=0
    build/x86-emit/x86_emit "$input" >build/refused.omg || status=$?
    test "$status" = 1
    test ! -s build/refused.omg
done
```
