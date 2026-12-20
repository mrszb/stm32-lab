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

[How the CMake build works](#how-the-cmake-build-works) explains each of them
line by line.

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

## How the CMake build works

This section is for readers who know the CubeIDE flow but not CMake. Line
references are to `CMakeLists.txt` (lists), `cmake/arm-none-eabi.cmake`
(toolchain) and `CMakePresets.json` (presets).

### Why CMake instead of CubeIDE

CubeIDE keeps the build settings in `.cproject`, an Eclipse XML file that is
meant to be edited through dialogs, and it builds through Eclipse-generated
makefiles. That works, but only inside the IDE. A CMake project is a few
short text files that:

- build from any shell, with no IDE installed or running
- build the same way on Linux, so a CI server can compile every push
- can be read and reviewed in a diff like any other source
- open directly in VS Code, CLion, or CubeIDE's own CMake support

The compiler is the same GCC that CubeIDE uses. Only what drives it differs.

### Two steps: configure, then build

CMake doesn't compile anything itself. It generates the build files for
another tool, and that tool runs the compiler.

1. **Configure** (`cmake --preset release`) reads the toolchain file and
   `CMakeLists.txt`, checks that the compiler works, and writes
   `build/release/build.ninja`, plus `CMakeCache.txt` with every setting it
   chose. You run this once, or again after editing a CMake file (the build
   step also re-runs it by itself when a CMake file changes).
2. **Build** (`cmake --build --preset release`) runs Ninja on those files.
   Ninja compiles only the sources that changed since the last build, then
   links.

The toolchain file is read only on the first configure of a build folder,
and its result is stored in `CMakeCache.txt`. After changing the toolchain
file, or `-DARM_TOOLCHAIN_DIR`, delete the build folder and configure again.

To see the exact compiler and linker commands Ninja runs:

```powershell
cmake --build --preset release -v
```

### The toolchain file: cross-compiling

By default CMake builds programs for the computer it runs on. A toolchain
file tells it the target is a different machine, which is called
cross-compiling:

- `CMAKE_SYSTEM_NAME Generic` (toolchain:9) means "no operating system", that
  is, bare metal. CMake then doesn't expect a Windows or Linux target, with
  its `.exe` suffix and system libraries.
- Environment variables `CFLAGS`, `ASMFLAGS` and `LDFLAGS` are cleared
  (toolchain:12-17). CMake would otherwise add them to every command, and
  they are usually set for a PC compiler.
- Finding the compiler (toolchain:28-52): unless `ARM_TOOLCHAIN_DIR` is
  given, it searches `C:/ST/STM32CubeIDE_*/STM32CubeIDE/plugins` for the
  `gnu-tools-for-stm32...win32_*` plugin folder by wildcard, takes the newest,
  and uses `arm-none-eabi-gcc`, `-objcopy` and `-size` from its `tools/bin`.
  The same GCC compiles the assembly startup file, since GCC hands `.s`
  files to the assembler. The wildcard means a CubeIDE update with a new
  plugin version keeps working.
- `CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY` (toolchain:56): on the first
  configure CMake tests the compiler by building and linking a tiny program.
  Without a linker script and startup code that link fails, and CMake would
  report the compiler as broken. With this setting it only compiles the test
  into a static library, which needs no linking.
- CPU flags (toolchain:59-62), used for every file and for the link:
  - `-mcpu=cortex-m3 -mthumb`: generate code for the Cortex-M3, which runs
    only the Thumb instruction set
  - `-mfloat-abi=soft`: no FPU, floating point is done in software
  - `-ffunction-sections -fdata-sections`: put each function and each
    variable in its own section, so that the linker can drop the unused ones
  - `-x assembler-with-cpp` (assembly only): run the C preprocessor over
    `.s` files, so they can use `#define` and `#include`
  - `--specs=nano.specs`: link newlib-nano, the small C library
  - `--specs=nosys.specs`: stub system calls (`_write`, `_sbrk` and so on)
    that do nothing; `Src/syscalls.c` and `Src/sysmem.c` replace some of them
  - `-Wl,--gc-sections`: the linker removes every section that nothing refers
    to (`-Wl,` passes the option from gcc on to the linker)
- Optimisation per build type (toolchain:67-70): Debug is `-O0 -g3`, the
  same as CubeIDE's Debug configuration, and Release is `-O2 -g`. `-g` only
  adds debug information to the `.elf`. None of it ends up in flash, so a
  Release build can still be debugged.
- Search modes (toolchain:73-75): `find_program()` looks on the PC, but
  libraries and headers are never taken from the PC, only from the cross
  toolchain.

### CMakeLists.txt, top to bottom

- Lines 5-7: if no toolchain file was given, use ours. This has to happen
  before `project()`.
- Line 9: `project(button-blinky LANGUAGES C ASM)` names the project and
  enables C and assembly. This is where CMake reads the toolchain file and
  tests the compiler.
- Lines 11-13: with no build type given, build Debug.
- Lines 15-16: C11 with GNU extensions, compiled as `-std=gnu11`, as in
  CubeIDE.
- Lines 20-25: `add_executable` declares the program and its four source
  files. CMake works out from the extension that `.s` is assembly.
- Lines 26-29: name the output `button-blinky.elf`, and relink when the
  linker script changes (CMake can't know that on its own, since the script
  is not a source file).
- Line 30: `-I Inc`, the include folder.
- Lines 31-34: the defines `STM32 STM32F1 STM32F103C8Tx`, and `DEBUG` in
  Debug builds only. `$<$<CONFIG:Debug>:DEBUG>` is a generator expression:
  CMake fills it in per build type when it writes the build files.
- Line 35: `-Wall -Wextra` warnings, for C files only.
- Lines 36-40, link options:
  - `-T STM32F103C8TX_FLASH.ld`: the linker script, which places the code in
    flash at 0x08000000 and the variables in RAM at 0x20000000 (see How it
    boots)
  - `-Wl,-Map=...button-blinky.map`: write a map file, which lists every
    section and symbol with its address and size. Use it to find out what
    takes up flash
  - `-Wl,--print-memory-usage`: print the FLASH and RAM usage table after
    each link
- Lines 43-48: after each link, run `arm-none-eabi-size` (the `text data bss`
  line) and `objcopy` to write `.hex` and `.bin` copies, for tools that don't
  take an `.elf`.
- Lines 55-67: look for `STM32_Programmer_CLI`, first in CubeIDE's
  `cubeprogrammer` plugin folder by the same kind of wildcard, then in a
  standalone STM32CubeProgrammer install, then on the PATH.
- Lines 69-80: if it was found, add a `flash` target. Building it first
  builds `button-blinky` (`DEPENDS`), then runs
  `STM32_Programmer_CLI -c port=SWD mode=UR -w button-blinky.elf -v -rst`.
  `USES_TERMINAL` shows the programmer's progress output while it runs.

### The presets

`CMakePresets.json` saves typing. A configure preset is a named set of
`cmake` options, and a build preset names a configure preset plus the
targets to build.

| Command | Does the same as |
|---|---|
| `cmake --preset debug` | `cmake -S . -B build/debug -G Ninja "-DCMAKE_TOOLCHAIN_FILE=cmake/arm-none-eabi.cmake" -DCMAKE_BUILD_TYPE=Debug` |
| `cmake --preset release` | the same with `build/release` and `Release` |
| `cmake --build --preset debug` | `cmake --build build/debug` |
| `cmake --build --preset flash-release` | `cmake --build build/release --target flash` |

The shared settings are in the hidden `base` preset (presets:4-10), and
`debug` and `release` inherit from it (presets:11-22). Each build type gets
its own folder, so switching between them doesn't rebuild everything.

### Ninja or Makefiles

Ninja and Make do the same job: run the compile and link commands in the
right order, and only those whose inputs changed. Ninja starts faster and
runs jobs in parallel by default, and it is the default in the presets
(presets:7). To use Make instead, pass `-G "Unix Makefiles"` when
configuring (see Without presets). Nothing in `CMakeLists.txt` depends on
the choice.

### CubeIDE settings and their CMake lines

| CubeIDE setting (Project > Properties > C/C++ Build > Settings) | CMake |
|---|---|
| MCU: STM32F103C8Tx, Cortex-M3, Thumb, floating-point ABI soft | `-mcpu=cortex-m3 -mthumb -mfloat-abi=soft` (toolchain:59) |
| Toolchain: GNU Tools for STM32 | the bundled GCC, found by wildcard (toolchain:28-52) |
| Compiler > General: language standard gnu11 | `CMAKE_C_STANDARD 11` + `CMAKE_C_EXTENSIONS ON` (lists:15-16) |
| Compiler > Debugging: -g3 | `CMAKE_C_FLAGS_DEBUG` (toolchain:67) |
| Compiler > Optimization: -O0 (Debug), -Os (Release) | `-O0` (Debug), `-O2` (Release) (toolchain:67-70) |
| Compiler > Optimization: place functions / data in their own sections | `-ffunction-sections -fdata-sections` (toolchain:60) |
| Compiler > Preprocessor: STM32, STM32F1, STM32F103C8Tx, DEBUG | `target_compile_definitions` (lists:31-34) |
| Compiler > Include paths: ../Inc | `target_include_directories` (lists:30) |
| Compiler > Warnings: -Wall | `-Wall -Wextra` (lists:35) |
| Assembler: -x assembler-with-cpp | `CMAKE_ASM_FLAGS_INIT` (toolchain:61) |
| Linker > General: linker script STM32F103C8TX_FLASH.ld | `-T` (lists:37) |
| Linker > General: discard unused sections | `-Wl,--gc-sections` (toolchain:62) |
| Runtime library: reduced C (newlib-nano) | `--specs=nano.specs` (toolchain:62) |
| System calls: minimal implementation | `--specs=nosys.specs` (toolchain:62) |
| Map file | `-Wl,-Map=` (lists:38) |
| Post-build outputs: size, Intel Hex, binary | `POST_BUILD` size and objcopy (lists:43-48) |
| Run As > STM32 C/C++ Application | `flash` target (lists:69-80) |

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
