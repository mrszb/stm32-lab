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

**1. Set up paths.** Open PowerShell in this folder (`c-cubeide`) first.
`$plug` is the only line you may need to change, if STM32CubeIDE is installed
somewhere else. The compiler and programmer folders are found under it by
name, so a CubeIDE update with newer plugin versions keeps working. To build a
different copy, such as a project in your CubeIDE workspace, `cd` there first
or set `$proj` to its folder.

```powershell
$plug = "C:\ST\STM32CubeIDE_2.3.0\STM32CubeIDE\plugins"
$gcc  = (Get-ChildItem $plug -Directory -Filter "*.gnu-tools-for-stm32.*.win32_*" | Sort-Object Name | Select-Object -Last 1).FullName + "\tools\bin"
$prog = (Get-ChildItem $plug -Directory -Filter "*.cubeprogrammer.win32_*" | Sort-Object Name | Select-Object -Last 1).FullName + "\tools\bin\STM32_Programmer_CLI.exe"
$proj = (Get-Location).Path
$out  = "$env:TEMP\blinky"
New-Item -ItemType Directory -Force $out | Out-Null
"gcc:  $gcc"; "prog: $prog"; "proj: $proj"
```

The last line prints the three paths. Check that they point to real folders
before going on.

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

## How it boots

Line numbers refer to `Startup/startup_stm32f103c8tx.s` (startup) and
`STM32F103C8TX_FLASH.ld` (linker script).

For how the ST-Link programs and debugs the chip over SWD, the ROM
bootloader, option bytes, and further reading, see
[Programming and debugging](../../../boards/blue-pill/README.md#programming-and-debugging-st-link--swd)
in the board README.

### 1. Where the CPU starts: BOOT pins and the flash alias

The Cortex-M3 always starts by reading address `0x00000000`. The STM32F1 maps
a memory onto that address according to the BOOT pins at reset:

| BOOT1 | BOOT0 | Aliased at 0x00000000 | Use |
|---|---|---|---|
| x | 0 | Main flash (0x08000000) | Normal: runs this program |
| 0 | 1 | System memory (ST ROM bootloader) | Flashing over UART |
| 1 | 1 | SRAM (0x20000000) | Rarely used |

With both jumpers on 0, address 0x00000000 shows the start of flash, so the
CPU reads our vector table.

### 2. The linker puts the vector table first in flash

The linker script defines `FLASH` at `0x08000000` (64K) and `RAM` at
`0x20000000` (20K) (ld:45-49). The first output section is `.isr_vector`
(ld:56-60), and `KEEP(*(.isr_vector))` stops `--gc-sections` from throwing it
away, since no code refers to it. `_estack` is set to the end of RAM,
`0x20005000` (ld:39).

### 3. The vector table: initial stack pointer, then the reset vector

`g_pfnVectors` (startup:132) lives in section `.isr_vector` and is a plain
list of 32-bit words:

| Word | Address | Content | In this build |
|---|---|---|---|
| 0 | 0x08000000 | `_estack`, the initial stack pointer (startup:133) | `0x20005000` |
| 1 | 0x08000004 | `Reset_Handler` (startup:134) | `0x08000465` |
| 2–15 | ... | NMI, HardFault, ..., SVCall, PendSV, SysTick (startup:148) | |
| 16–75 | ... | 60 peripheral interrupt slots (WWDG ... DMA2_Channel4_5); slots for peripherals this chip lacks are never used | |

On reset the hardware loads SP from word 0 and jumps to the address in word 1.
The low bit 1 in `0x08000465` marks Thumb code (the M3 runs only Thumb); the
function itself is at `0x08000464`. You can check this with
`arm-none-eabi-objdump -s -j .isr_vector build\button-blinky.elf`.

### 4. Reset_Handler: from reset to main()

`Reset_Handler` (startup:57) runs before any C code:

1. **Set SP** to `_estack` (startup:58-59). The hardware already did this; it
   is repeated for when Reset_Handler is entered by a debugger.
2. **`bl SystemInit`** (startup:61). This project defines no `SystemInit`, and
   it is only declared `.weak` (startup:423). For a call to an undefined weak
   function the linker writes a `nop` instead, so nothing happens. (In HAL
   projects `SystemInit` lives in `system_stm32f1xx.c`.)
3. **Copy `.data`** (startup:64-78): initialised globals are stored in flash
   at `_sidata` and copied to RAM between `_sdata` and `_edata`. The linker
   script sets this up with `>RAM AT> FLASH` (ld:135-150): run address in RAM,
   load address in flash. This project has 0 bytes of `.data`.
4. **Zero `.bss`** (startup:81-92): RAM from `_sbss` to `_ebss` is cleared, so
   globals without an initial value start at 0 as C requires.
5. **`bl __libc_init_array`** (startup:96): runs C++ static constructors and
   `__attribute__((constructor))` functions from `.preinit_array` and
   `.init_array` (ld:105-121). There are none here.
6. **`bl main`** (startup:99). If `main()` ever returned, the CPU would stop
   in `LoopForever` (startup:101-102).

### 5. Interrupt handlers: weak defaults, overridden by name

Nothing registers handlers at run time. Every vector entry names a handler,
and the startup file declares each one weak and aliases it to
`Default_Handler`, an endless loop (startup:115-117). For SysTick:

```
.weak      SysTick_Handler                    (startup:243)
.thumb_set SysTick_Handler, Default_Handler   (startup:244)
```

`main.c` defines a normal (strong) `void SysTick_Handler(void)`. At link time
the strong definition wins, so its address goes into vector word 15. The name
must match exactly. A typo still builds without error, but the interrupt then
goes to `Default_Handler` and the program hangs there. In the debugger, a
program stuck in `Infinite_Loop` usually means an unhandled interrupt or a
HardFault.

The vector table stays at 0x08000000. This code never changes `SCB->VTOR`.

### 6. Clock

There is no clock setup: no `SystemInit`, and `main.c` doesn't touch the PLL.
The chip therefore runs on its internal 8 MHz HSI oscillator, the reset
default, and the 8 MHz crystal on the board is unused. `init_systick()` leaves
the SysTick clock source bit at 0, which selects AHB/8 = 1 MHz. With a reload
value of 1000, SysTick fires about every 1 ms. Strictly it is every 1001
ticks, because the counter counts from the reload value down to 0.
