# c-cubeide

The original 2021 bare-metal project, created in STM32CubeIDE with the
"Empty" template (no HAL, no CubeMX `.ioc`). Register access is through
hand-written structs in `Src/main.c`.

The source files are unchanged. The CubeIDE project files (`.project`,
`.cproject`) were never committed, so to build it either recreate an Empty
STM32F103C8Tx project in CubeIDE and copy `Src/`, `Startup/` and the linker
script in, or build it by hand:

```
arm-none-eabi-gcc -mcpu=cortex-m3 -mthumb -O0 -g -specs=nano.specs \
  -T STM32F103C8TX_FLASH.ld Src/*.c Startup/*.s -o button-blinky.elf
```
