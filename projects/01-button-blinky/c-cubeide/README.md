# c-cubeide

The original 2021 bare-metal button blinky for the Blue Pill (STM32F103C8),
created in STM32CubeIDE with the "Empty" template: no HAL, no CubeMX `.ioc`.
Register access goes through hand-written structs in `Src/main.c`.

- LED: on-board LED on PC13
- Button: PC15 (the code enables the internal pull-down, so wire the button to 3.3 V)
- SysTick runs at 1 ms and drives the button debounce and the blink timing

## What changed for STM32CubeIDE 2.x

`Src/main.c` is the original 2021 code, unchanged. Everything else was
replaced with what STM32CubeIDE 2.3 generates for a new Empty STM32F103C8Tx
project:

| File | Change |
|---|---|
| `.project`, `.cproject` | Added (never committed before), so the folder opens directly in CubeIDE |
| `Inc/` | Added (empty), the include folder the project settings expect |
| `Startup/startup_stm32f103c8tx.s` | `.size g_pfnVectors` moved after the table; comment fixes. Same vectors and handlers |
| `STM32F103C8TX_FLASH.ld` | `(READONLY)` on read-only sections (needs GCC 11+; CubeIDE 2.3 ships 14.3). Same memory, stack and heap |
| `Src/syscalls.c` | `(void)` casts for unused parameters. Same behaviour |
| `Src/sysmem.c` | Adds a `sbrk` alias used only with picolibc. Same `_sbrk` |

Build settings in `.cproject`: MCU STM32F103C8Tx, Cortex-M3, soft float,
defines `DEBUG STM32 STM32F1 STM32F103C8Tx`. Debug is `-O0 -g3`, Release is
`-Os`. Runtime is newlib-nano.

## Build and flash from PowerShell (no IDE needed)

`build-flash.ps1` uses the compiler and the STM32_Programmer_CLI that come
with STM32CubeIDE, so nothing else needs to be installed. It finds them under
`C:\ST\STM32CubeIDE_2.3.0` by default.

1. Connect the ST-Link to the Blue Pill's SWD header (3.3V, SWDIO, SWCLK, GND)
   and to USB. Both BOOT jumpers on 0.
2. From this folder run:

```powershell
.\build-flash.ps1
```

That compiles with the same flags as the CubeIDE Debug configuration into
`build\button-blinky.elf`, prints the size (about 1.3 KB flash), then flashes
it over SWD, verifies it and resets the chip so the blinky starts.

Other options:

```powershell
.\build-flash.ps1 -NoFlash
```

```powershell
.\build-flash.ps1 -CubeIde "D:\ST\STM32CubeIDE_2.3.0"
```

If PowerShell refuses to run scripts, allow it for this window only:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
```

Only one program can use the ST-Link at a time, so stop any CubeIDE debug
session before flashing from the script.

What the flash step runs:

```
STM32_Programmer_CLI -c port=SWD mode=UR -w build\button-blinky.elf -v -rst
```

`mode=UR` connects while the chip is held in reset (works even if the running
firmware has disabled the SWD pins), `-w` writes the ELF to its addresses
(0x08000000), `-v` verifies, and `-rst` resets the chip so it runs.

## Build and flash from STM32CubeIDE

1. File > Import > General > Existing Projects into Workspace, and select this
   folder. Leave "Copy projects into workspace" unticked so you edit the repo
   copy. It appears as `bluepill_blinky`.
2. Project > Build Project.
3. Right-click the project > Run As > STM32 C/C++ Application, and keep the
   default ST-LINK (ST-LINK GDB server) settings. Use Debug As instead to
   stop at `main()` and step through.

## Build by hand

With any `arm-none-eabi-gcc` on the PATH:

```
arm-none-eabi-gcc -mcpu=cortex-m3 -mthumb -O0 -g -specs=nano.specs -specs=nosys.specs \
  -T STM32F103C8TX_FLASH.ld Src/*.c Startup/*.s -o button-blinky.elf
```

## How SysTick_Handler gets called

Nothing registers it at run time. The vector table `g_pfnVectors` in the
startup file has `.word SysTick_Handler` at entry 15, and the same file
declares `SysTick_Handler` as a weak alias of `Default_Handler`. The normal
definition in `main.c` overrides the weak one at link time, and the linker
script places `.isr_vector` at the start of flash, where the CPU looks for it.
The name must match exactly. A typo still builds, but the interrupt then lands
in `Default_Handler`, an endless loop.
