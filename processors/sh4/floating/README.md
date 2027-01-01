# SH-4 floating point

Follow [the processor driver](../sh4.omg) into [fpu.omg](fpu.omg) for
register selection, instruction legality and arithmetic dispatch. Start
there when the same bit pattern behaves differently across FPSCR modes.

- For scalar results, check [single precision](single.omg), [widening](widen.omg) or [binary64](binary64.omg). Follow [fused operations](fused.omg) when the rounding point matters.
- For roots and trigonometry, compare [square root](root.omg), [reciprocal root](reciprocal_root.omg), [approximation](approximation.omg) and [sine/cosine](sincos.omg).
- For register groups and matrix operations, check [transform.omg](transform.omg).

See the [SH-4 guide](../README.md) for the surrounding execution and memory paths.
