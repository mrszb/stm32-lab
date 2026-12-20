# Blue Pill (STM32F103C8T6)

- Core: Cortex-M3, 72 MHz max (8 MHz HSI after reset)
- Flash 64 KB, RAM 20 KB
- 8 MHz HSE crystal on PD0/PD1, 32.768 kHz LSE crystal on PC14/PC15
- On-board LED on PC13, active low
- SWD header, left to right with the header at the top: GND, SWCLK (PA14),
  SWDIO (PA13), 3.3V

## Pinout

![Blue Pill pinout, SWD header at the top and USB at the bottom](pinout.svg)

Top view with components up, SWD header at the top and USB at the bottom.
Pins used by [01-button-blinky](../../projects/01-button-blinky/) are PC13
(LED), PC14 (scope debug pin) and PC15 (button).

| Left side (top → bottom) | Right side (top → bottom) |
|---|---|
| VB (battery) | 3.3V |
| PC13 | GND |
| PC14 | 5V |
| PC15 | PB9 |
| PA0 | PB8 |
| PA1 | PB7 |
| PA2 | PB6 |
| PA3 | PB5 |
| PA4 | PB4 |
| PA5 | PB3 |
| PA6 | PA15 |
| PA7 | PA12 |
| PB0 | PA11 |
| PB1 | PA10 |
| PB10 | PA9 |
| PB11 | PA8 |
| RESET | PB15 |
| 3.3V | PB14 |
| GND | PB13 |
| GND | PB12 |

## Pin notes

- **On-board LED:** PC13, active low, so writing 0 turns it on. PC13–PC15
  can only sink about 3 mA, so they are weak for driving an external LED.
- **SWD header:** PA13 (SWDIO) and PA14 (SWCLK). PB3, PB4 and PA15 are JTAG
  pins after reset, so remap them (AFIO_MAPR SWJ_CFG) before using them as
  GPIO.
- **USB:** PA11 (D−) and PA12 (D+) are wired to the micro-USB port.
- **BOOT jumpers:** a 2x3 header next to the RESET button, one column for
  BOOT0 and one for BOOT1, with the 0 position toward the USB port. BOOT0 = 0
  runs the program from flash, BOOT0 = 1 starts the built-in bootloader.
  BOOT1 is PB2.
- **Serial (UART1):** TX is PA9, RX is PA10.
- **5V-tolerant pins:** most PB pins and PA8–PA15 accept 5V. PA0–PA7 and
  PB0–PB1 are 3.3V only, because they are the analog pins.

## Quirks

- PC13–PC15 have weak drive: use 2 MHz output mode and do not source
  current from them.
- PC14/PC15 are wired to the LSE crystal. They work as GPIO with the LSE
  off, but the crystal loads them, so prefer another pin for inputs.
- Many boards carry clone or remarked chips, and some have a wrong USB
  pull-up resistor (R10) value.
