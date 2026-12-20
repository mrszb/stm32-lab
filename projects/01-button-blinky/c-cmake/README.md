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

This section is for readers who know the CubeIDE flow but not CMake. It
quotes the three build files, `CMakeLists.txt`, `cmake/arm-none-eabi.cmake`
(the toolchain file) and `CMakePresets.json`, with their line numbers.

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
   chose. You run this once. The build step re-runs it by itself when a
   CMake file changes.
2. **Build** (`cmake --build --preset release`) runs Ninja on those files.
   Ninja compiles only the sources that changed since the last build, then
   links.

The toolchain file is read only on the first configure of a build folder,
and its result is stored in `CMakeCache.txt`. After changing the toolchain
file, or `-DARM_TOOLCHAIN_DIR`, delete the build folder and configure again.

To see the exact compiler and linker commands Ninja runs, add `-v`:

```powershell
cmake --build --preset release -v
```

For the Release build the compile command for `main.c` comes out as (paths
shortened):

```
arm-none-eabi-gcc.exe -DSTM32 -DSTM32F1 -DSTM32F103C8Tx -I.../c-cmake/Inc
  -mcpu=cortex-m3 -mthumb -mfloat-abi=soft -ffunction-sections -fdata-sections
  -O2 -g -std=gnu11 -Wall -Wextra
  -MD -MT CMakeFiles/button-blinky.dir/Src/main.c.obj -MF ...main.c.obj.d
  -o CMakeFiles/button-blinky.dir/Src/main.c.obj -c .../c-cmake/Src/main.c
```

Every flag in it comes from one of the lines quoted below. `-MD -MT -MF` are
added by CMake: they make GCC write a list of the headers each file
includes, so that Ninja also recompiles when a header changes.

### The toolchain file: cross-compiling

By default CMake builds programs for the computer it runs on. A toolchain
file tells it the target is a different machine, which is called
cross-compiling.

**No operating system** (toolchain lines 9-10):

```cmake
set(CMAKE_SYSTEM_NAME      Generic)
set(CMAKE_SYSTEM_PROCESSOR arm)
```

`Generic` means bare metal. CMake then doesn't expect a Windows or Linux
target, with its `.exe` suffix and system libraries.

**Ignore the PC's flags** (lines 15-17):

```cmake
set(ENV{CFLAGS}   "")
set(ENV{ASMFLAGS} "")
set(ENV{LDFLAGS}  "")
```

CMake adds these environment variables to every command on the first
configure. They are usually set for a PC compiler, and have no place in a
firmware build.

**Find the compiler** (lines 28-41, shortened):

```cmake
if(NOT ARM_TOOLCHAIN_DIR AND CMAKE_HOST_WIN32)
    ...
        set(_ide_glob "C:/ST/STM32CubeIDE_*")
    ...
    file(GLOB _gcc_dirs LIST_DIRECTORIES true
        "${_ide_glob}/STM32CubeIDE/plugins/com.st.stm32cube.ide.mcu.externaltools.gnu-tools-for-stm32.*.win32_*/tools/bin")
    if(_gcc_dirs)
        list(SORT _gcc_dirs)
        list(GET _gcc_dirs -1 _gcc_dir)
        set(ARM_TOOLCHAIN_DIR "${_gcc_dir}" CACHE PATH "Folder that holds arm-none-eabi-gcc")
    endif()
endif()
```

`file(GLOB ...)` lists the folders that match the wildcard, `list(SORT)` and
`list(GET ... -1)` pick the last one, which is the newest plugin version. So a
CubeIDE update with a new plugin version keeps working. `CACHE` stores the
result in `CMakeCache.txt`. Without CubeIDE, `-DARM_TOOLCHAIN_DIR=...` or
`arm-none-eabi-gcc` on the PATH is used instead.

**Name the tools** (lines 49-52):

```cmake
set(CMAKE_C_COMPILER   "${_prefix}gcc${_exe}")
set(CMAKE_ASM_COMPILER "${_prefix}gcc${_exe}")
set(CMAKE_OBJCOPY      "${_prefix}objcopy${_exe}" CACHE FILEPATH "objcopy")
set(CMAKE_SIZE         "${_prefix}size${_exe}"    CACHE FILEPATH "size")
```

`_prefix` is the folder plus `arm-none-eabi-`. GCC also compiles the
assembly startup file: it hands `.s` files on to the assembler.

**Don't link the compiler test** (line 56):

```cmake
set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
```

On the first configure CMake tests the compiler by building a tiny program.
Without a linker script and startup code, linking that program fails, and
CMake would report the compiler as broken. With this line it only compiles
the test into a static library, which needs no linking.

**CPU and library flags** (lines 59-62):

```cmake
set(_cpu "-mcpu=cortex-m3 -mthumb -mfloat-abi=soft")
set(CMAKE_C_FLAGS_INIT   "${_cpu} -ffunction-sections -fdata-sections")
set(CMAKE_ASM_FLAGS_INIT "${_cpu} -x assembler-with-cpp")
set(CMAKE_EXE_LINKER_FLAGS_INIT "${_cpu} --specs=nano.specs --specs=nosys.specs -Wl,--gc-sections")
```

- `-mcpu=cortex-m3 -mthumb`: code for the Cortex-M3, which runs only the
  Thumb instruction set
- `-mfloat-abi=soft`: no FPU, floating point is done in software
- `-ffunction-sections -fdata-sections`: put each function and each
  variable in its own section, so that the linker can drop the unused ones
- `-x assembler-with-cpp`: run the C preprocessor over `.s` files, so they
  can use `#define` and `#include`
- `--specs=nano.specs`: link newlib-nano, the small C library
- `--specs=nosys.specs`: stub system calls (`_write`, `_sbrk` and so on) that
  do nothing. `Src/syscalls.c` and `Src/sysmem.c` replace some of them
- `-Wl,--gc-sections`: the linker removes every section that nothing refers
  to. `-Wl,` passes an option from gcc on to the linker

The `_INIT` variables are starting values: CMake copies them into
`CMAKE_C_FLAGS` and the others on the first configure.

**Optimisation per build type** (lines 67-70):

```cmake
set(CMAKE_C_FLAGS_DEBUG     "-O0 -g3" CACHE STRING "C flags, Debug")
set(CMAKE_ASM_FLAGS_DEBUG   "-g3"     CACHE STRING "ASM flags, Debug")
set(CMAKE_C_FLAGS_RELEASE   "-O2 -g"  CACHE STRING "C flags, Release")
set(CMAKE_ASM_FLAGS_RELEASE "-g"      CACHE STRING "ASM flags, Release")
```

Debug is the same as CubeIDE's Debug configuration. `-g` only adds debug
information to the `.elf`; none of it ends up in flash, so a Release build can
still be debugged. These are set as cache entries rather than `_INIT` values
because CMake appends its own `-O3` to `CMAKE_C_FLAGS_RELEASE_INIT`, and with
GCC the last `-O` wins.

**Where to search** (lines 73-75):

```cmake
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
```

Programs such as STM32_Programmer_CLI are looked for on the PC. Libraries and
headers are never taken from the PC, only from the cross toolchain.

### CMakeLists.txt, top to bottom

**Default toolchain** (lines 5-7):

```cmake
if(NOT CMAKE_TOOLCHAIN_FILE)
    set(CMAKE_TOOLCHAIN_FILE "${CMAKE_CURRENT_LIST_DIR}/cmake/arm-none-eabi.cmake")
endif()
```

If no toolchain file was given, use ours. This must come before `project()`.

**The project** (line 9):

```cmake
project(button-blinky LANGUAGES C ASM)
```

Names the project and enables C and assembly. This is the line where CMake
reads the toolchain file and tests the compiler.

**Build type and C standard** (lines 11-16):

```cmake
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Debug CACHE STRING "Debug or Release" FORCE)
endif()

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_EXTENSIONS ON)          # gnu11, like CubeIDE
```

With no build type given, build Debug. Standard 11 with extensions becomes
`-std=gnu11`.

**The program and its sources** (lines 20-29):

```cmake
add_executable(button-blinky
    Src/main.c
    Src/syscalls.c
    Src/sysmem.c
    Startup/startup_stm32f103c8tx.s
)
set_target_properties(button-blinky PROPERTIES
    SUFFIX ".elf"
    LINK_DEPENDS "${LINKER_SCRIPT}"   # relink when the linker script changes
)
```

A *target* is something CMake builds; here the firmware. CMake can tell from
the extension that the `.s` file is assembly. The output is named
`button-blinky.elf`. `LINK_DEPENDS` is needed because the linker script is
not a source file, so CMake wouldn't otherwise know to relink when it
changes.

**Includes, defines, warnings** (lines 30-35):

```cmake
target_include_directories(button-blinky PRIVATE Inc)
target_compile_definitions(button-blinky PRIVATE
    STM32 STM32F1 STM32F103C8Tx
    $<$<CONFIG:Debug>:DEBUG>
)
target_compile_options(button-blinky PRIVATE $<$<COMPILE_LANGUAGE:C>:-Wall -Wextra>)
```

These become `-IInc`, `-DSTM32 -DSTM32F1 -DSTM32F103C8Tx`, and `-Wall
-Wextra`. The `$<...>` parts are generator expressions, filled in when the
build files are written: `$<$<CONFIG:Debug>:DEBUG>` adds `-DDEBUG` only to
Debug builds, and `$<$<COMPILE_LANGUAGE:C>:...>` keeps the warning flags off
the assembly file. `PRIVATE` means the settings apply to this target only.

**Link options** (lines 36-40):

```cmake
target_link_options(button-blinky PRIVATE
    -T "${LINKER_SCRIPT}"
    "-Wl,-Map=$<TARGET_FILE_DIR:button-blinky>/button-blinky.map"
    -Wl,--print-memory-usage
)
```

- `-T`: the linker script, which places the code in flash at 0x08000000 and
  the variables in RAM at 0x20000000 (see How it boots)
- `-Wl,-Map=`: write a map file next to the `.elf`. It lists every section
  and symbol with its address and size: the place to look when you want to
  know what takes up flash
- `-Wl,--print-memory-usage`: print the FLASH and RAM usage after each link

**After each link** (lines 43-48):

```cmake
add_custom_command(TARGET button-blinky POST_BUILD
    COMMAND "${CMAKE_SIZE}" "$<TARGET_FILE:button-blinky>"
    COMMAND "${CMAKE_OBJCOPY}" -O ihex   "$<TARGET_FILE:button-blinky>" "$<TARGET_FILE_DIR:button-blinky>/button-blinky.hex"
    COMMAND "${CMAKE_OBJCOPY}" -O binary "$<TARGET_FILE:button-blinky>" "$<TARGET_FILE_DIR:button-blinky>/button-blinky.bin"
    VERBATIM
)
```

Prints the `text data bss` line, and writes `.hex` and `.bin` copies for
tools that don't take an `.elf`. `$<TARGET_FILE:button-blinky>` is the full
path of the `.elf`. `VERBATIM` makes CMake quote the arguments correctly for
the shell.

**Find the programmer** (lines 55-67, shortened):

```cmake
file(GLOB _prog_dirs LIST_DIRECTORIES true
    "${_ide_glob}/STM32CubeIDE/plugins/com.st.stm32cube.ide.mcu.externaltools.cubeprogrammer.*_*/tools/bin")
list(SORT _prog_dirs ORDER DESCENDING)
find_program(STM32_PROGRAMMER_CLI STM32_Programmer_CLI
    HINTS ${_prog_dirs}
    PATHS "C:/Program Files/STMicroelectronics/STM32Cube/STM32CubeProgrammer/bin"
          "$ENV{HOME}/STMicroelectronics/STM32Cube/STM32CubeProgrammer/bin"
)
```

The same wildcard idea as for GCC, then `find_program` tries the `HINTS`
(CubeIDE's copy, newest first), the PATH, and then the `PATHS` (a standalone
STM32CubeProgrammer install). The result is cached in
`STM32_PROGRAMMER_CLI`.

**The flash target** (lines 69-76):

```cmake
if(STM32_PROGRAMMER_CLI)
    # mode=UR: connect under reset; -v: verify; -rst: reset so it runs.
    add_custom_target(flash
        COMMAND "${STM32_PROGRAMMER_CLI}" -c port=SWD mode=UR -w "$<TARGET_FILE:button-blinky>" -v -rst
        DEPENDS button-blinky
        USES_TERMINAL
        VERBATIM
    )
```

`add_custom_target` makes a target that runs a command instead of compiling.
`DEPENDS button-blinky` builds the firmware first if a source changed.
`USES_TERMINAL` shows the programmer's progress output while it runs.

### The presets

`CMakePresets.json` saves typing. A configure preset is a named set of
`cmake` options (lines 4-22):

```json
{
  "name": "base",
  "hidden": true,
  "generator": "Ninja",
  "binaryDir": "${sourceDir}/build/${presetName}",
  "toolchainFile": "${sourceDir}/cmake/arm-none-eabi.cmake"
},
{
  "name": "debug",
  "displayName": "Debug (-O0 -g3)",
  "inherits": "base",
  "cacheVariables": { "CMAKE_BUILD_TYPE": "Debug" }
},
```

`base` is hidden (it can't be used on its own) and holds the shared
settings. `debug` and `release` inherit them and add the build type. Each
gets its own folder, `build/debug` and `build/release`, so switching between
them doesn't rebuild everything.

A build preset names a configure preset plus the targets to build (lines
25-28):

```json
{ "name": "debug",   "configurePreset": "debug" },
{ "name": "release", "configurePreset": "release" },
{ "name": "flash-debug",   "configurePreset": "debug",   "targets": ["flash"] },
{ "name": "flash-release", "configurePreset": "release", "targets": ["flash"] }
```

| Command | Does the same as |
|---|---|
| `cmake --preset debug` | `cmake -S . -B build/debug -G Ninja "-DCMAKE_TOOLCHAIN_FILE=cmake/arm-none-eabi.cmake" -DCMAKE_BUILD_TYPE=Debug` |
| `cmake --preset release` | the same with `build/release` and `Release` |
| `cmake --build --preset debug` | `cmake --build build/debug` |
| `cmake --build --preset flash-release` | `cmake --build build/release --target flash` |

### Ninja or Makefiles

Ninja and Make do the same job: run the compile and link commands in the
right order, and only those whose inputs changed. Ninja starts faster and
runs jobs in parallel by default, and the presets use it (`"generator":
"Ninja"`). To use Make instead, pass `-G "Unix Makefiles"` when configuring
(see Without presets). Nothing in `CMakeLists.txt` depends on the choice.

### CubeIDE settings and their CMake lines

| CubeIDE setting (Project > Properties > C/C++ Build > Settings) | CMake |
|---|---|
| MCU: STM32F103C8Tx, Cortex-M3, Thumb, floating-point ABI soft | `-mcpu=cortex-m3 -mthumb -mfloat-abi=soft` (toolchain 59) |
| Toolchain: GNU Tools for STM32 | the bundled GCC, found by wildcard (toolchain 28-52) |
| Compiler > General: language standard gnu11 | `CMAKE_C_STANDARD 11` + `CMAKE_C_EXTENSIONS ON` (CMakeLists 15-16) |
| Compiler > Debugging: -g3 | `CMAKE_C_FLAGS_DEBUG "-O0 -g3"` (toolchain 67) |
| Compiler > Optimization: -O0 (Debug), -Os (Release) | `-O0` (Debug), `-O2` (Release) (toolchain 67-70) |
| Compiler > Optimization: place functions / data in their own sections | `-ffunction-sections -fdata-sections` (toolchain 60) |
| Compiler > Preprocessor: STM32, STM32F1, STM32F103C8Tx, DEBUG | `target_compile_definitions` (CMakeLists 31-34) |
| Compiler > Include paths: ../Inc | `target_include_directories` (CMakeLists 30) |
| Compiler > Warnings: -Wall | `-Wall -Wextra` (CMakeLists 35) |
| Assembler: -x assembler-with-cpp | `CMAKE_ASM_FLAGS_INIT` (toolchain 61) |
| Linker > General: linker script STM32F103C8TX_FLASH.ld | `-T` (CMakeLists 37) |
| Linker > General: discard unused sections | `-Wl,--gc-sections` (toolchain 62) |
| Runtime library: reduced C (newlib-nano) | `--specs=nano.specs` (toolchain 62) |
| System calls: minimal implementation | `--specs=nosys.specs` (toolchain 62) |
| Map file | `-Wl,-Map=` (CMakeLists 38) |
| Post-build outputs: size, Intel Hex, binary | `POST_BUILD` size and objcopy (CMakeLists 43-48) |
| Run As > STM32 C/C++ Application | `flash` target (CMakeLists 69-80) |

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
