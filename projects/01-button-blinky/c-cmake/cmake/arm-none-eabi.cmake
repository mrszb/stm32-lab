# CMake toolchain file for arm-none-eabi-gcc (bare-metal Cortex-M).
#
# Where the compiler comes from, first match wins:
#   1. -DARM_TOOLCHAIN_DIR=<folder that holds arm-none-eabi-gcc>
#   2. On Windows, the GCC bundled with STM32CubeIDE, found by wildcard under
#      STM32CUBEIDE_DIR (default C:/ST/STM32CubeIDE_*; the newest wins)
#   3. arm-none-eabi-gcc on the PATH

set(CMAKE_SYSTEM_NAME      Generic)
set(CMAKE_SYSTEM_PROCESSOR arm)

# CMake adds the CFLAGS, ASMFLAGS and LDFLAGS environment variables to the
# flags on the first configure. Those are usually meant for a host compiler
# (a -L to a host library folder, say), so ignore them for this cross build.
set(ENV{CFLAGS}   "")
set(ENV{ASMFLAGS} "")
set(ENV{LDFLAGS}  "")

# Re-run in try_compile projects with the same settings.
list(APPEND CMAKE_TRY_COMPILE_PLATFORM_VARIABLES ARM_TOOLCHAIN_DIR STM32CUBEIDE_DIR)

if(CMAKE_HOST_WIN32)
    set(_exe ".exe")
else()
    set(_exe "")
endif()

if(NOT ARM_TOOLCHAIN_DIR AND CMAKE_HOST_WIN32)
    if(STM32CUBEIDE_DIR)
        set(_ide_glob "${STM32CUBEIDE_DIR}")
    else()
        set(_ide_glob "C:/ST/STM32CubeIDE_*")
    endif()
    file(GLOB _gcc_dirs LIST_DIRECTORIES true
        "${_ide_glob}/STM32CubeIDE/plugins/com.st.stm32cube.ide.mcu.externaltools.gnu-tools-for-stm32.*.win32_*/tools/bin")
    if(_gcc_dirs)
        list(SORT _gcc_dirs)
        list(GET _gcc_dirs -1 _gcc_dir)
        set(ARM_TOOLCHAIN_DIR "${_gcc_dir}" CACHE PATH "Folder that holds arm-none-eabi-gcc")
    endif()
endif()

if(ARM_TOOLCHAIN_DIR)
    set(_prefix "${ARM_TOOLCHAIN_DIR}/arm-none-eabi-")
else()
    set(_prefix "arm-none-eabi-")   # from the PATH
endif()

set(CMAKE_C_COMPILER   "${_prefix}gcc${_exe}")
set(CMAKE_ASM_COMPILER "${_prefix}gcc${_exe}")
set(CMAKE_OBJCOPY      "${_prefix}objcopy${_exe}" CACHE FILEPATH "objcopy")
set(CMAKE_SIZE         "${_prefix}size${_exe}"    CACHE FILEPATH "size")

# There is no OS to run test programs on, so check the compiler by building
# a static library instead of linking an executable.
set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)

# Blue Pill: STM32F103C8, Cortex-M3, no FPU.
set(_cpu "-mcpu=cortex-m3 -mthumb -mfloat-abi=soft")
set(CMAKE_C_FLAGS_INIT   "${_cpu} -ffunction-sections -fdata-sections")
set(CMAKE_ASM_FLAGS_INIT "${_cpu} -x assembler-with-cpp")
set(CMAKE_EXE_LINKER_FLAGS_INIT "${_cpu} --specs=nano.specs --specs=nosys.specs -Wl,--gc-sections")

# Debug matches the CubeIDE Debug configuration; Release is -O2 with symbols.
# Set as cache entries (not *_INIT), because CMake appends its own -O3 to the
# *_INIT values, and the last -O wins.
set(CMAKE_C_FLAGS_DEBUG     "-O0 -g3" CACHE STRING "C flags, Debug")
set(CMAKE_ASM_FLAGS_DEBUG   "-g3"     CACHE STRING "ASM flags, Debug")
set(CMAKE_C_FLAGS_RELEASE   "-O2 -g"  CACHE STRING "C flags, Release")
set(CMAKE_ASM_FLAGS_RELEASE "-g"      CACHE STRING "ASM flags, Release")

# Only search the host for programs, never for target libraries or headers.
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
