# Guarded single-register calls

[registers.omg](registers.omg) connects the
[single-register Chi exporter](../chi-translate/README.md#single-register-providers)
to a board that owns a verified Omega provider. Both architectures share
one six-argument signature. Only the board needs compiler and installation
authority. Neither emulator calls this adapter by default.

## Installing a candidate

Keep the provider, slot and current ticket together under one exclusive
owner. Use the exact guest bytes, destination, PC and input mask from a
successful `guest::encode_register`. Record the decoded instruction count
from [scan_values](../../processors/x86-translate/admit.omg) for x86-64.
For VR4300 use the number of words. Bind checks the shape of these fields.
The trusted translator is responsible for their correspondence to the image.

The host first verifies the native image and its matching component
description. The Omega loader traps on refusal. Use only admitted inputs
from a trusted compiler host. With `registers` imported from this package
and `provider` from `{omega}/language/core/types/provider.omg`, the host
loads a candidate with the following operation type.

```omega
let candidate: |provider|::Provider<|registers|::Operations> =
    |provider|::ProviderLoader::<|registers|::Operations>::load_provider(image, description);
let ticket: u64 = |registers|::bind(@mutable slot, key, code, steps, inputs, destination);
```

Allocate a fresh nonzero image identity for the key. On a zero ticket
discard the candidate and keep the prior binding and owner unchanged.
On success publish the ticket and candidate together. For a replacement,
end all borrows of the old provider before calling
`|provider|::replace::<|registers|::Operations>(@mutable loaded, move candidate)`.
Keep the slot serial across replacements. Use
[dispatch](../../execution/dispatch.omg) to invalidate the binding on
mapping changes and overlapping physical writes.

## Executing

Resolve the current mapping and execute permission, including pending
exceptions, interrupt state, debug stops and code visibility. Supply a
fresh matching key and instruction bytes. Hold the CPU and grant exclusively
for the synchronous call. Pass 16 x86 GPRs or 32 VR4300 GPRs in guest order.

```omega
let ops: @|registers|::Operations = |provider|::get::<|registers|::Operations>(@loaded);
let used: u64 = |registers|::run(@slot, ops.main, key, ticket, live, grant, @mutable gpr[..]);
```

The callable must belong to that same binding. The adapter checks the
ticket, key, byte contents and both grant limits, then packs up to six
source registers and zeroes unused arguments. On failure it returns zero
without invoking the operation or changing the registers. On success it
writes one GPR and returns the exact step count. The board advances the
PC by the code length, handles RF and interrupt shadow on x86, and debits
the grant once. Never replay an accepted block.

## Verification

From the Silicon root, run the pure tests with a matching Omega library.

```sh
omega build --offline --compare-tests tools/chi-provider/build.omg
```

The tests use local operations. An additional Linux x86-64 host check with
Omega `9d2ca9d19f4` used the two Chi examples above, host-issued component
descriptions, `CompilerInvocation` and `ProviderLoader`. The first call
declined a one-step grant, then wrote RAX on a two-step grant. After
replacement, the old ticket failed and the current call wrote VR4300 r2.
A write inside the physical code interval invalidated the second ticket.
The component descriptions are external inputs to this check.
