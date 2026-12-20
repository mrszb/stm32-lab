# c-cubeide

The original 2021 bare-metal button blinky for the Blue Pill (STM32F103C8),
created in STM32CubeIDE with the "Empty" template: no HAL, no CubeMX `.ioc`.
Register access goes through hand-written structs in `Src/main.c`.

It does not blink on its own. Each debounced button press toggles the LED.

- LED: on-board LED on PC13, toggled on every button-down event
- Button: PC15, input with internal pull, read as pressed when the pin is low.
  The line meant to choose pull-up (`GPIOC->ODR |= 0x80000000`) sets bit 31,
  which does nothing, so the pin actually has the pull-down enabled.
- PC14: toggles every 1 ms, a debug signal for the scope
- SysTick runs at 1 ms and samples the button for the debounce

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
it over SWD, verifies it and resets the chip so the firmware starts.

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

## Step by step in PowerShell

The same steps as the script, as commands to paste into one PowerShell window.
The quoting works in both Windows PowerShell 5.1 and PowerShell 7.

**1. Set up paths.** The tool folders are the ones in STM32CubeIDE 2.3.0, so
adjust them after a CubeIDE update. Set `$proj` to the folder you build: this
repo folder, or a CubeIDE workspace project such as
`C:\Users\mszab\STM32CubeIDE\workspace_2.3.0\bluepill_blinky`.

```powershell
$plug = "C:\ST\STM32CubeIDE_2.3.0\STM32CubeIDE\plugins"
$gcc  = "$plug\com.st.stm32cube.ide.mcu.externaltools.gnu-tools-for-stm32.14.3.rel1.win32_1.0.100.202602081740\tools\bin"
$prog = "$plug\com.st.stm32cube.ide.mcu.externaltools.cubeprogrammer.win32_2.2.600.202608181627\tools\bin\STM32_Programmer_CLI.exe"
$proj = "C:\Users\mszab\projects\stm32-lab\projects\01-button-blinky\c-cubeide"
$out  = "$env:TEMP\blinky"
New-Item -ItemType Directory -Force $out | Out-Null
```

**2. Compile and link** (same flags as the CubeIDE Debug configuration). The
first line deletes the old `.elf`, so a failed build can't leave an old one
behind for step 4 to flash.

```powershell
Remove-Item "$out\*.elf" -ErrorAction SilentlyContinue
& "$gcc\arm-none-eabi-gcc.exe" -mcpu=cortex-m3 -mthumb -mfloat-abi=soft -std=gnu11 -O0 -g3 `
  -DDEBUG -DSTM32 -DSTM32F1 -DSTM32F103C8Tx -I"$proj\Inc" -Wall `
  -ffunction-sections -fdata-sections --specs=nano.specs --specs=nosys.specs `
  "-Wl,--gc-sections" "-Wl,-Map=$out\bluepill_blinky.map" -T "$proj\STM32F103C8TX_FLASH.ld" `
  "$proj\Src\main.c" "$proj\Src\syscalls.c" "$proj\Src\sysmem.c" "$proj\Startup\startup_stm32f103c8tx.s" `
  -o "$out\bluepill_blinky.elf"
```

**3. Check the size:**

```powershell
& "$gcc\arm-none-eabi-size.exe" "$out\bluepill_blinky.elf"
```

If this says the file doesn't exist, step 2 failed: scroll up for the error.
For this project it prints about `text 1312  data 0  bss 1688`:

- `text`: code, constants and the vector table, all in flash (64 KB available)
- `data`: initialised global variables. They take flash for their start values
  and the same amount of RAM, and the startup code copies them across
- `bss`: RAM that the startup code zeroes. Here it is mostly the 0x200 heap and
  0x400 stack that the linker script reserves, plus the button queues

Flash used is `text + data`, and RAM used is `data + bss` (20 KB available).

**4. Check the ST-Link, then flash, verify and reset:**

```powershell
& $prog -l stlink
& $prog -c port=SWD mode=UR -w "$out\bluepill_blinky.elf" -v -rst
```

`mode=UR` connects while the chip is held in reset (works even if the running
firmware has disabled the SWD pins), `-w` writes the ELF to its addresses
(0x08000000), `-v` reads it back to verify, and `-rst` resets the chip so it
runs.

**5. Erase the whole flash** (optional). Use this to prove that a new build
really gets written: after the erase and reset the chip runs nothing, so the
button no longer toggles the LED. Run step 4 again and the button works again.

```powershell
& $prog -c port=SWD mode=UR -e all -rst
```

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
