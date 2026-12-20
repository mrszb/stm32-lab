# c-cmake

The button blinky for the Blue Pill (STM32F103C8), built with plain CMake and
Ninja instead of STM32CubeIDE, and with the bugs from the original code fixed.
Still bare metal: no HAL, no CubeMX, hand-written register structs in
`Src/main.c`.

Each debounced button press toggles the LED.

- LED: on-board LED on PC13, toggled on every button-down event
- Button: PC15 to GND, input with internal pull-up, pressed when the pin is low
- PC14: toggles every 1 ms, a debug signal for the scope
- SysTick runs at 1 ms and samples the button for the debounce

## What changed from c-cubeide

`Startup/`, `Src/syscalls.c`, `Src/sysmem.c`, `Inc/` and
`STM32F103C8TX_FLASH.ld` are copies of the [c-cubeide](../c-cubeide/) files,
unchanged. `Src/main.c` has four fixes:

| Bug in c-cubeide | Fix here |
|---|---|
| Register structs are not `volatile`. At `-O2` GCC merges and reorders the register writes, and actually writes `GPIOC->CRH` *before* `RCC->APB2ENR` turns on the GPIOC clock, so the pin setup is lost | Every register field is `volatile uint32_t`: each access happens, once, in program order |
| The PC15 pull-up is `GPIOC->ODR \|= 0x80000000`, bit 31, which does nothing. In input-with-pull mode ODR bit 15 = 0 selects pull-down, so the button pin had a pull-down | `GPIOC->ODR \|= (1 << 15)` selects the pull-up |
| `SysTick_Handler` copies the event into the queue, then sets its timestamp on the local copy, so queued events always have time 0 | Timestamp first, then the copy |
| `pQIn` and `pQOut` point to volatile data, but the pointers themselves are not volatile, although the interrupt writes one and the main loop the other. The `pNextQIn` line also dropped the `volatile` qualifier (the compiler warning) | `volatile BtnEvent * volatile pQIn, * volatile pQOut`, and `pNextQIn` keeps the qualifier |

You can see the first bug in the generated code. Compile the original at `-O2`
and look at `main`:

```powershell
& "$gcc\arm-none-eabi-gcc.exe" -mcpu=cortex-m3 -mthumb -O2 -S -o - ..\c-cubeide\Src\main.c
```

The store to `[r7, #4]` (GPIOC->CRH, already merged into one write) comes
before the store to `[r0, #24]` (RCC->APB2ENR). In this version's
`build\release\button-blinky.elf` the APB2ENR store is first, followed by
every CRH step in the order of the source. (`$gcc` is set in step 1 of the
step-by-step section below.)

## Files

| File | What it is |
|---|---|
| `CMakeLists.txt` | The firmware target, post-build size / `.hex` / `.bin`, and the `flash` target |
| `cmake/arm-none-eabi.cmake` | Toolchain file: finds `arm-none-eabi-gcc`, sets the Cortex-M3 flags and the Debug / Release optimisation |
| `CMakePresets.json` | `debug` (`-O0 -g3`, like the CubeIDE Debug configuration) and `release` (`-O2 -g`), both with Ninja |

Where the compiler comes from, first match wins:

1. `-DARM_TOOLCHAIN_DIR=<folder with arm-none-eabi-gcc>`
2. On Windows, the GCC bundled with STM32CubeIDE, found by wildcard under
   `C:\ST\STM32CubeIDE_*` (the newest plugin wins). Use
   `-DSTM32CUBEIDE_DIR=D:/ST/STM32CubeIDE_2.3.0` for another install folder
3. `arm-none-eabi-gcc` on the PATH

`STM32_Programmer_CLI` for the `flash` target is found the same way: the copy
bundled with STM32CubeIDE, then a standalone STM32CubeProgrammer, then the
PATH. Override with `-DSTM32_PROGRAMMER_CLI=<path to the .exe>`. If none is
found, the project still builds, just without the `flash` target.

## What you need

- STM32CubeIDE 2.x (only for its compiler and STM32_Programmer_CLI; the IDE
  itself is never started), or any `arm-none-eabi-gcc` plus STM32CubeProgrammer
- CMake 3.21 or newer and Ninja on the PATH. Check with:

```powershell
cmake --version
```

```powershell
ninja --version
```

If either is missing, one way to get both is winget:

```powershell
winget install Kitware.CMake Ninja-build.Ninja
```

## Build and flash from PowerShell

1. Connect the ST-Link to the Blue Pill's SWD header (3.3V, SWDIO, SWCLK, GND)
   and to USB. Both BOOT jumpers on 0.
2. From this folder, configure once:

```powershell
cmake --preset debug
```

3. Build:

```powershell
cmake --build --preset debug
```

That writes `build\debug\button-blinky.elf` (plus `.hex`, `.bin` and `.map`)
and prints the size, about 1.3 KB of flash for Debug.

4. Flash, verify and reset:

```powershell
cmake --build --preset flash-debug
```

The `flash` target rebuilds first if a source changed, so step 3 is optional.
It runs `STM32_Programmer_CLI -c port=SWD mode=UR -w button-blinky.elf -v -rst`.

For the optimised build use `release` instead of `debug` in all three
commands. It comes out at about 1 KB:

```powershell
cmake --preset release
```

```powershell
cmake --build --preset release
```

```powershell
cmake --build --preset flash-release
```

Only one program can use the ST-Link at a time, so stop any CubeIDE debug
session before flashing.

To start clean, delete the build folder:

```powershell
Remove-Item -Recurse -Force build
```

## Without presets

The presets are only shorthand. The same Debug build by hand:

```powershell
cmake -S . -B build/debug -G Ninja "-DCMAKE_TOOLCHAIN_FILE=cmake/arm-none-eabi.cmake" -DCMAKE_BUILD_TYPE=Debug
```

Keep the quotes around the toolchain option: without them PowerShell splits
the argument at the `.` of `.cmake`. (`CMakeLists.txt` falls back to this
toolchain file anyway, so the option can also be left out.)

```powershell
cmake --build build/debug
```

```powershell
cmake --build build/debug --target flash
```

`-G "Unix Makefiles"` (with `make` on the PATH) works too, instead of Ninja.
To see every compiler command line, add `-v` to a build command.

## Step by step in PowerShell

The same flash step without CMake, as in the c-cubeide README. Open
PowerShell in this folder.

**1. Set up paths.** Change `$plug` only if STM32CubeIDE is installed
somewhere else.

```powershell
$plug = "C:\ST\STM32CubeIDE_2.3.0\STM32CubeIDE\plugins"
$gcc  = (Get-ChildItem $plug -Directory -Filter "*.gnu-tools-for-stm32.*.win32_*" | Sort-Object Name | Select-Object -Last 1).FullName + "\tools\bin"
$prog = (Get-ChildItem $plug -Directory -Filter "*.cubeprogrammer.win32_*" | Sort-Object Name | Select-Object -Last 1).FullName + "\tools\bin\STM32_Programmer_CLI.exe"
"gcc:  $gcc"; "prog: $prog"
```

**2. Check the size** of a build:

```powershell
& "$gcc\arm-none-eabi-size.exe" build\release\button-blinky.elf
```

For the Release build it prints about `text 1024  data 0  bss 1688`. See the
[c-cubeide README](../c-cubeide/README.md#step-by-step-in-powershell) for what
`text`, `data` and `bss` mean.

**3. Check the ST-Link, then flash, verify and reset:**

```powershell
& $prog -l stlink
& $prog -c port=SWD mode=UR -w build\release\button-blinky.elf -v -rst
```

`mode=UR` connects while the chip is held in reset, `-w` writes the ELF to
its addresses (0x08000000), `-v` reads it back to verify, and `-rst` resets
the chip so it runs.

## Verified on hardware

Tested on a Blue Pill on 2026-12-20, with the button from PC15 to GND and
no external pull-up resistor:

| Build | Result |
|---|---|
| c-cubeide as written, -O0 | Button does nothing. ODR bit 31 leaves the pull-down on, so PC15 reads "pressed" all the time. Works only after an external pull-up is added |
| c-cubeide with only the pull-up fixed (bit 15), -O2 | Board looks dead. GCC merges the CRH writes into one and puts it before the GPIOC clock enable, so the write is ignored and PC13–PC15 stay floating inputs |
| c-cmake, -O2 (Release) | Each press toggles the LED |

The original worked only because it was built at -O0, where GCC keeps
statements in source order, and the board had an external pull-up.

## How it boots

Exactly as described in the c-cubeide README, since the startup file and
linker script are the same: see
[How it boots](../c-cubeide/README.md#how-it-boots). For the ST-Link and SWD
see
[Programming and debugging](../../../boards/blue-pill/README.md#programming-and-debugging-st-link--swd)
in the board README.
