# Build the button blinky with the GCC bundled in STM32CubeIDE and flash it
# to a Blue Pill over ST-Link (SWD), using the bundled STM32_Programmer_CLI.
#
#   .\build-flash.ps1              # build + flash
#   .\build-flash.ps1 -NoFlash     # build only
#   .\build-flash.ps1 -CubeIde "D:\ST\STM32CubeIDE_2.3.0"
#
# Output goes to .\build (ignored by git).

param(
    [string]$CubeIde = "C:\ST\STM32CubeIDE_2.3.0",
    [switch]$NoFlash
)

$ErrorActionPreference = "Stop"

$plug = Join-Path $CubeIde "STM32CubeIDE\plugins"
if (-not (Test-Path $plug)) { throw "STM32CubeIDE plugins folder not found: $plug (pass -CubeIde)" }

# Find the bundled tools by pattern, so a CubeIDE update with newer plugin
# versions still works. Picks the newest match.
$gccDir = Get-ChildItem $plug -Directory -Filter "com.st.stm32cube.ide.mcu.externaltools.gnu-tools-for-stm32.*.win32_*" |
    Sort-Object Name | Select-Object -Last 1
$progDir = Get-ChildItem $plug -Directory -Filter "com.st.stm32cube.ide.mcu.externaltools.cubeprogrammer.win32_*" |
    Sort-Object Name | Select-Object -Last 1
if (-not $gccDir)  { throw "Bundled GNU tools for STM32 not found under $plug" }
if (-not $progDir) { throw "Bundled STM32CubeProgrammer not found under $plug" }

$gcc  = Join-Path $gccDir.FullName  "tools\bin"
$prog = Join-Path $progDir.FullName "tools\bin\STM32_Programmer_CLI.exe"

$proj = $PSScriptRoot
$out  = Join-Path $proj "build"
$elf  = Join-Path $out "button-blinky.elf"
New-Item -ItemType Directory -Force $out | Out-Null
Remove-Item $elf -ErrorAction SilentlyContinue   # never flash a stale build

# 1. Compile + link (same flags as the CubeIDE Debug configuration)
& "$gcc\arm-none-eabi-gcc.exe" -mcpu=cortex-m3 -mthumb -mfloat-abi=soft -std=gnu11 -O0 -g3 `
    -DDEBUG -DSTM32 -DSTM32F1 -DSTM32F103C8Tx -I"$proj\Inc" -Wall `
    -ffunction-sections -fdata-sections --specs=nano.specs --specs=nosys.specs `
    "-Wl,--gc-sections" "-Wl,-Map=$out\button-blinky.map" -T "$proj\STM32F103C8TX_FLASH.ld" `
    "$proj\Src\main.c" "$proj\Src\syscalls.c" "$proj\Src\sysmem.c" "$proj\Startup\startup_stm32f103c8tx.s" `
    -o $elf
if ($LASTEXITCODE -ne 0) { throw "Build failed" }

# 2. Size report
& "$gcc\arm-none-eabi-size.exe" $elf

if ($NoFlash) { return }

# 3. Flash over SWD: connect under reset, write, verify, reset so it runs
& $prog -c port=SWD mode=UR -w $elf -v -rst
if ($LASTEXITCODE -ne 0) { throw "Flash failed (is the ST-Link connected, and CubeIDE's debugger stopped?)" }
