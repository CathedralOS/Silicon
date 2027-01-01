# Bind an installed Chi block to a dispatch slot

[placement.omg](placement.omg) checks the relationship between a captured
block, its compiled frame and an installed Omega code placement. Its
machines use no boundary services. Only the trusted host can admit,
install, pin and retire the placement. Neither emulator depends on this
optional package.

The evidence includes `layout.checks_overflow` at byte 82. A checked
VR4300 frame cannot reuse evidence for an unchecked return convention.
Byte 83 records `layout.fixed_address` so a RIP-relative read cannot
reuse evidence for an operand based on RAX. Both bytes remain zero
when the corresponding features are absent.

Use a matching compiler and library with Omega's
[executable installation API](https://github.com/CathedralOS/Omega/pull/31064).
From the Silicon root, with Omega `77866a57abc` on Linux x86-64, run

```sh
omega build --offline --compare-tests tools/chi-placement/build.omg
```

[The tests](tests.omg) use data fixtures. They request no executable
memory. They cover both ISAs, stale evidence, invalid frames, address and
size limits, relocation refusal and changed code.

## Host contract

1. Keep the exact input to [guest.encode](../chi-translate/guest.omg),
   the returned layout and the digest of the serialized Chi bytes sent
   to the compiler. Allocate a unique nonzero placement ID as `key.image`.
   Keep the physical address, address space and execution mode in that
   [dispatch key](../../execution/dispatch.omg).
2. Check the target, entry point, [frame ABI](../../execution/chi_frame.omg)
   and provenance of the compiler output. Only a complete, self-contained
   native image with no relocations is supported here. Never pass a whole
   shared library as instruction bytes. A digest records the association
   made by the host. It cannot verify translation semantics or authenticate
   an untrusted producer.

   ```omega
   let source: |placement|::Source = |placement|::Source {
       layout: layout,
       chi_digest: |install|::compute_digest(wire_bytes),
   };
   let receipt: [u8; 32] = |placement|::evidence(key, guest_bytes, @source);
   let result: |install|::AdmittedExecutableResult =
       |provider|::admit_provider_artifact(key.image, native_bytes, receipt, 0u32);
   ```

   Here `install` and `provider` refer to Omega's system packages
   `executable_installation` and `provider`. Invalid inputs yield all-zero
   evidence, which Omega rejects. Keep the source with the artifact.
3. Stage and install the artifact under hardware-enforced W^X. Supply
   the expected native digest and the host's actual installation report.
   Call `publish(@mutable slot, key, guest_bytes, @source, @artifact, @installed)`.
   A zero ticket leaves the old slot intact. Serialize slot updates and
   treat the published slot as read-only until invalidation or replacement.
4. Hold an Omega entry pin and check
   `pinned(@slot, key, ticket, live_guest_bytes, @held)`. Recheck guest
   permissions, pending events, operands and time before entry. Keep
   the pin through the last access. The active pin count does not prove
   ownership of a particular pin. This adapter exposes no address and
   issues no callable. An authorized provider is still required.
5. Invalidate on overlapping physical writes and revoke old tickets
   before retirement. Drain users, unpin, retire and release through the
   Omega lifecycle. Handle rejection and quarantine in the owning host.
   Fall back to ordinary execution on any miss.
