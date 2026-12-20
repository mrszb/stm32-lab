cmake_minimum_required(VERSION 3.21)

# The toolchain must be known before project(). The presets pass it; this is
# the fallback for a plain "cmake -B build -G Ninja".
if(NOT CMAKE_TOOLCHAIN_FILE)
    set(CMAKE_TOOLCHAIN_FILE "${CMAKE_CURRENT_LIST_DIR}/cmake/arm-none-eabi.cmake")
endif()

project(button-blinky LANGUAGES C ASM)

if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Debug CACHE STRING "Debug or Release" FORCE)
endif()

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_EXTENSIONS ON)          # gnu11, like CubeIDE

set(LINKER_SCRIPT "${CMAKE_CURRENT_SOURCE_DIR}/STM32F103C8TX_FLASH.ld")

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
target_include_directories(button-blinky PRIVATE Inc)
target_compile_definitions(button-blinky PRIVATE
    STM32 STM32F1 STM32F103C8Tx
    $<$<CONFIG:Debug>:DEBUG>
)
target_compile_options(button-blinky PRIVATE $<$<COMPILE_LANGUAGE:C>:-Wall -Wextra>)
target_link_options(button-blinky PRIVATE
    -T "${LINKER_SCRIPT}"
    "-Wl,-Map=$<TARGET_FILE_DIR:button-blinky>/button-blinky.map"
    -Wl,--print-memory-usage
)

# After each link: size report, plus .hex and .bin next to the .elf.
add_custom_command(TARGET button-blinky POST_BUILD
    COMMAND "${CMAKE_SIZE}" "$<TARGET_FILE:button-blinky>"
    COMMAND "${CMAKE_OBJCOPY}" -O ihex   "$<TARGET_FILE:button-blinky>" "$<TARGET_FILE_DIR:button-blinky>/button-blinky.hex"
    COMMAND "${CMAKE_OBJCOPY}" -O binary "$<TARGET_FILE:button-blinky>" "$<TARGET_FILE_DIR:button-blinky>/button-blinky.bin"
    VERBATIM
)

# ---------------------------------------------------------------------------
# "flash" target: write the .elf over SWD with STM32_Programmer_CLI.
# Found, first match wins: -DSTM32_PROGRAMMER_CLI=<path>, the copy bundled
# with STM32CubeIDE (STM32CUBEIDE_DIR, default C:/ST/STM32CubeIDE_*), a
# standalone STM32CubeProgrammer install, or the PATH.
if(STM32CUBEIDE_DIR)
    set(_ide_glob "${STM32CUBEIDE_DIR}")
else()
    set(_ide_glob "C:/ST/STM32CubeIDE_*")
endif()
file(GLOB _prog_dirs LIST_DIRECTORIES true
    "${_ide_glob}/STM32CubeIDE/plugins/com.st.stm32cube.ide.mcu.externaltools.cubeprogrammer.*_*/tools/bin")
list(SORT _prog_dirs ORDER DESCENDING)
find_program(STM32_PROGRAMMER_CLI STM32_Programmer_CLI
    HINTS ${_prog_dirs}
    PATHS "C:/Program Files/STMicroelectronics/STM32Cube/STM32CubeProgrammer/bin"
          "$ENV{HOME}/STMicroelectronics/STM32Cube/STM32CubeProgrammer/bin"
)

if(STM32_PROGRAMMER_CLI)
    # mode=UR: connect under reset; -v: verify; -rst: reset so it runs.
    add_custom_target(flash
        COMMAND "${STM32_PROGRAMMER_CLI}" -c port=SWD mode=UR -w "$<TARGET_FILE:button-blinky>" -v -rst
        DEPENDS button-blinky
        USES_TERMINAL
        VERBATIM
    )
    message(STATUS "STM32_Programmer_CLI: ${STM32_PROGRAMMER_CLI}")
else()
    message(STATUS "STM32_Programmer_CLI not found: no 'flash' target (set -DSTM32_PROGRAMMER_CLI=...)")
endif()
