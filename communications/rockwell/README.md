# Rockwell controller startup

The [startup device](startup.omg) models a 33.6 modem controller's reset input, self-test results and soft restart. The caller selects byte registers, routes the reset latch and supplies ticks per diagnostic stage. The clock must use the same timebase as the reset edge.

A nonzero latch releases reset. Subsequent nonzero writes change the level without restarting the timer. The first diagnostic stage exposes controller results and the second exposes DSP results. The [tests](tests.omg) check transition ticks, ignored requests, soft restart and wrapping elapsed time.

This is a limited startup model. It does not execute controller firmware, simulate a telephone line or implement data transfer.
