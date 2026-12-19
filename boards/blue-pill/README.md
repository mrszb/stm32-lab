# Blue Pill (STM32F103C8T6)

- Core: Cortex-M3, 72 MHz max (8 MHz HSI after reset)
- Flash 64 KB, RAM 20 KB
- 8 MHz HSE crystal on PD0/PD1, 32.768 kHz LSE crystal on PC14/PC15
- On-board LED on PC13, active low
- SWD header: 3V3, SWDIO (PA13), SWCLK (PA14), GND

## Quirks

- PC13–PC15 have weak drive: use 2 MHz output mode and do not source
  current from them.
- PC14/PC15 are wired to the LSE crystal. They work as GPIO with the LSE
  off, but the crystal loads them, so prefer another pin for inputs.
- Many boards carry clone or remarked chips, and some have a wrong USB
  pull-up resistor (R10) value.
