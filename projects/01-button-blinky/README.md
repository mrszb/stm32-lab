# 01 – button-blinky

Board: [Blue Pill](../../boards/blue-pill/) (STM32F103C8)

A push button toggles the on-board LED. The button is sampled every 1 ms in
the SysTick interrupt, debounced with an 18-sample running total and 1/3–2/3
hysteresis, and turned into button-down / button-up events in a small queue
that the main loop reads.

## Pins

| Pin  | Use                                   |
|------|---------------------------------------|
| PC13 | On-board LED (active low)             |
| PC14 | Debug output, toggles every 1 ms (scope) |
| PC15 | Button to GND, internal pull-up       |

## Implementations

| Folder                     | Toolchain                                  | Status   |
|----------------------------|--------------------------------------------|----------|
| [c-cubeide](c-cubeide/)    | STM32CubeIDE, Empty template, bare metal, no HAL | Original (2021) |

## Known issues

The original code has a few bugs that are left unchanged in `c-cubeide/`
and will be fixed in the later implementations:

- Register structs are not `volatile`, so at `-O2` GCC can reorder the GPIO
  setup before the port clock is enabled.
- The PC15 pull-up is written to ODR bit 31 instead of bit 15, which gives a
  pull-down.
- Queued events get their timestamp after they are copied, so it is always 0.
- The event queue pointers themselves are not `volatile`.
