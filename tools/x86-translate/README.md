# x86-64 native translation proof

The emitter generates an Omega module for a runtime hex string or a
fixed verification suite. The generated machines call Silicon's flag
helpers and operate directly on full CPU state. See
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
omega build --build-dir build/x86-verify build/x86-native/build.omg
build/x86-verify/x86_verify
```

For another sequence, pass contiguous hex bytes. For example, the
following translates ADD RAX,RCX and XOR RAX,RBX into `block_0`. Keep
the output separate from the verifier's four-function module.

```sh
build/x86-emit/x86_emit 4801c84831d8 >build/example.omg
```

An unsupported operation such as `480108` (memory destination), a
truncated encoding such as `48c1c0` or malformed hex returns 1 with
empty stdout. The package API exposes the reason and byte offset.

## Native checks

The verifier's reference bus supports instruction fetches only. It runs
the same bytes via `cpu.run` and the generated function. Each accepted
trial must consume the intended instruction count, reach the expected
fall-through RIP and produce identical 2,048-byte CPU checkpoints. This
checks all 16 GPRs, RFLAGS, retirement count and the other serialized
state. Decode cache entries are intentionally absent from checkpoints.

| Exit | Check |
| --- | --- |
| 0 | All requested checks passed |
| 1 | Dispatch rejected incorrectly or changed state on refusal |
| 2 | Five-operation 64-bit arithmetic chain |
| 3 | Reversed operands, carry inputs, CMP and TEST |
| 4 | Extended registers, mixed widths and unary operations |
| 5 | Shifts, rotates and masked counts |
| 6 | Midpoint checkpoint and restore |
| 7 | Timing workload final state |
| 64 | Invalid arguments |

Each of the four blocks runs with 256 deterministic starting states,
including sign boundaries, nonzero high halves, both carry inputs, RF
and wrapping retirement counters. Negative cases change code bytes,
shorten the budget, enable single-step, cross a page and enable paging.
The replay check compares 4,096 interpreter iterations against a
translated run saved after 2,048 iterations and restored into a fresh CPU.
The serialized states must match just before save, immediately after
restore and after the final iteration.

## Optional timing

```sh
time build/x86-verify/x86_verify --reference
time build/x86-verify/x86_verify --native
```

Each mode runs the five-instruction body of the OsEmu cpu64 ROM 524,288
times. The harness supplies the back edge and checks the resulting RAX,
RBX, RCX and retirement count. The reference uses the byte-fetching
interpreter with caches off. Native execution checks the current 16
bytes before each call. Wall time includes process startup but excludes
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
