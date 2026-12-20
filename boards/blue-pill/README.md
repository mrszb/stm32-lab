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

## Programming and debugging (ST-Link / SWD)

### What the ST-Link does

The ST-Link is a USB-to-SWD adapter. SWD (Serial Wire Debug) is Arm's two-wire
debug port: SWCLK (PA14) and SWDIO (PA13), plus GND and 3.3V for the probe to
sense the target voltage. Through it the probe talks to the Cortex-M3's
CoreSight debug logic, the Debug Port (DP) and an AHB Access Port (AP). The AP
lets the probe read and write any address on the chip's bus while the CPU runs
or is halted.

Everything else is built on that:

- **Halt, step, breakpoints:** the probe writes the core's debug registers
  (DHCSR, the FPB breakpoint unit). This is what CubeIDE's "Debug As" uses,
  through the ST-LINK GDB server.
- **Flashing:** there is no special flashing protocol. The probe halts the
  core, then unlocks, erases and programs the flash by writing the flash
  controller's registers (`FLASH_KEYR`, `FLASH_CR`, `FLASH_AR`), the same way
  firmware could. PM0075 describes the sequence. STM32_Programmer_CLI and
  CubeIDE drive this through the ST-Link.
- **Connect under reset** (`mode=UR`): the probe holds NRST low while it
  connects. That way it gets in before the firmware runs, which matters if the
  firmware has turned PA13/PA14 into GPIO or put the chip to sleep. On cheap
  ST-Link clones the RST pin is sometimes not wired to the target's NRST; then
  hold the board's RESET button while connecting.

### Does anything on the chip need upgrading?

No.

- **The ST bootloader** that BOOT0 = 1 starts is in *system memory*, a ROM
  area programmed at the factory. It cannot be changed or upgraded. On the
  F103 it only supports USART1 (PA9/PA10), not USB. See AN2606.
- **There is no boot sector in flash.** With BOOT0 = 0 the CPU jumps straight
  into your program at 0x08000000 (see
  [How it boots](../../projects/01-button-blinky/c-cubeide/README.md#how-it-boots)).
  Optional USB bootloaders, such as the STM32duino one, are just programs
  that someone flashed into the first few KB of flash. Flashing over SWD
  replaces them.
- **What does get updated is the ST-Link's own firmware.** CubeIDE and
  CubeProgrammer offer the upgrade when they detect old firmware. Accept it.
  Clone probes usually survive it, but not always.

### Option bytes and read protection

The option bytes are a small flash area for configuration: read protection
(RDP), write protection per flash page, and the hardware watchdog and
stop/standby reset options. If read protection gets turned on, the probe can
no longer read the flash. Setting RDP back to level 0 is allowed, but the chip
then erases all of its flash first. With `$prog` set up as in the
[button blinky README](../../projects/01-button-blinky/c-cubeide/README.md#step-by-step-in-powershell):

```powershell
& $prog -c port=SWD mode=UR -ob RDP=0xA5
```

The F1 has no permanent RDP level 2, so it can't be locked for good this way.

### Further reading

From practical to in-depth:

1. [A Deep Dive into ARM Cortex-M Debug Interfaces](https://interrupt.memfault.com/blog/a-deep-dive-into-arm-cortex-m-debug-interfaces)
   (Memfault Interrupt blog). Readable introduction to SWD, the DP/AP, and
   how a probe accesses memory.
2. [RM0008](https://www.st.com/resource/en/reference_manual/rm0008-stm32f101xx-stm32f102xx-stm32f103xx-stm32f105xx-and-stm32f107xx-advanced-armbased-32bit-mcus-stmicroelectronics.pdf),
   the STM32F10x reference manual. Section 31, "Debug support (DBG)", covers
   SWD/JTAG on this chip, pin remapping and the DBGMCU register. The
   "Embedded Flash memory" section covers the flash controller.
3. [PM0075](https://www.st.com/resource/en/programming_manual/pm0075-stm32f10xxx-flash-memory-microcontrollers-stmicroelectronics.pdf),
   STM32F10xxx flash programming manual: unlock, erase, program, and the
   option bytes. This is what a programmer does through the ST-Link.
4. [UM1075](https://www.st.com/resource/en/user_manual/um1075-stlinkv2-incircuit-debuggerprogrammer-for-stm8-and-stm32-stmicroelectronics.pdf),
   ST-LINK/V2 user manual: connectors, pinout, reset wiring.
5. [AN2606](https://www.st.com/resource/en/application_note/an2606-stm32-microcontroller-system-memory-boot-mode-stmicroelectronics.pdf),
   STM32 system memory boot mode: what the ROM bootloader on each chip
   supports.
6. Arm ADIv5 Debug Interface Architecture Specification (IHI0031), on
   developer.arm.com. The formal definition of the SWD wire protocol, DP and
   AP. Dense; use it as a reference.
7. Open-source tools as worked examples: [stlink](https://github.com/stlink-org/stlink)
   (st-flash, st-util) and [OpenOCD](https://openocd.org/). Their sources show
   the exact register accesses used to halt the core and program an F1's
   flash.
