# rust-embassy

The button blinky for the Blue Pill (STM32F103C8), written in Rust with
[Embassy](https://embassy.dev), an async framework for microcontrollers.
Built with `cargo`, flashed and debugged over the ST-Link with
[probe-rs](https://probe.rs), edited in VS Code. No STM32CubeIDE, no
Visual Studio, no admin rights needed.

Same behaviour as [c-cmake](../c-cmake/):

- LED: on-board LED on PC13, toggled on every debounced button press
- Button: PC15 to GND, input with internal pull-up, pressed when the pin is low
- PC14: toggles every 1 ms, a debug signal for the scope (500 Hz square wave)
- Each button press and release is printed in the terminal, with a timestamp

## How it differs from c-cmake

| c-cmake | rust-embassy |
|---|---|
| Hand-written register structs, which must be `volatile` (the c-cubeide bug) | The HAL's register access, generated from ST's register descriptions. Every access is volatile; you can't forget it |
| Pull-up by setting ODR bit 15 (the c-cubeide bug wrote bit 31) | `Pull::Up` passed to the constructor |
| Clock for GPIOC turned on by hand, and it must come first | `embassy_stm32::init()` turns on the clocks; a pin can't be used before it returns, because the pins come out of it |
| SysTick samples the button every 1 ms, 18-sample running total | The button task sleeps until the EXTI interrupt reports an edge, then waits for the level to hold for 20 ms |
| Event queue with two pointers shared by the ISR and the main loop (the `volatile` pointer bug) | `embassy_sync::Channel`, which locks internally |
| Timestamp from a millisecond counter (the c-cubeide bug read it too late) | `Instant::now()`, taken before the event is sent |
| Debug output: a scope on PC14 | Also log messages over the ST-Link (`defmt`), shown by `cargo run` |
| About 1 KB of flash | About 14 KB (executor, time driver, log formatting) |

Each bug from the [c-cubeide known issues](../README.md#known-issues) is
either impossible here or handled by the library.

## Files

| File | What it is |
|---|---|
| `src/main.rs` | The firmware |
| `Cargo.toml` | Package and dependencies (the crates and their features), build profiles |
| `Cargo.lock` | The exact version of every crate, so the build is the same everywhere |
| `.cargo/config.toml` | Default target (Cortex-M3), and `probe-rs` as the runner for `cargo run` |
| `build.rs` | Passes the linker scripts to the linker |
| `rust-toolchain.toml` | Pins the Rust version (1.100.1) and the target this folder needs |
| `.vscode/` | Settings for rust-analyzer, build and flash tasks, debug configurations |

`target/` is the build folder (like `build/` in c-cmake). It is not committed.

## Install (once, PowerShell, no admin)

Everything installs into your user folder: Rust into `%USERPROFILE%\.cargo`
and `%USERPROFILE%\.rustup`, probe-rs into `%USERPROFILE%\.cargo\bin`.

**1. Rust, with the GNU host toolchain.** Download `rustup-init.exe` from
<https://rustup.rs> (or directly from the link below) and run it:

```powershell
Invoke-WebRequest https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-msvc/rustup-init.exe -OutFile "$env:TEMP\rustup-init.exe"
```

```powershell
& "$env:TEMP\rustup-init.exe" -y --default-host x86_64-pc-windows-gnu --default-toolchain stable --target thumbv7m-none-eabi
```

- `--default-host x86_64-pc-windows-gnu`: Rust's own programs, and anything
  built to run on the PC during the build, use the GNU toolchain. It ships
  its own MinGW linker. The default, `msvc`, needs the Visual Studio C++
  Build Tools (several GB, admin rights) for that linker
- `--target thumbv7m-none-eabi`: the standard library for the Cortex-M3:
  `thumbv7m` is the instruction set (Thumb-2, ARMv7-M), `none` means no
  operating system, `eabi` is the ARM calling convention. No FPU, so no `hf`

The firmware is the same with either host: it is always compiled for
`thumbv7m-none-eabi`, and linked by Rust's own `rust-lld`.

If rustup stops with "it looks like you have an existing installation of
Rust", another Rust (for example from Chocolatey) is installed. Set
`$env:RUSTUP_INIT_SKIP_PATH_CHECK = 'yes'` and run it again, and see
[Another Rust on the PATH](#another-rust-on-the-path) below.

**2. probe-rs**, with its official installer. It also installs `cargo-flash`
and `cargo-embed`:

```powershell
irm https://github.com/probe-rs/probe-rs/releases/latest/download/probe-rs-tools-installer.ps1 | iex
```

**3. Open a new PowerShell window** so that it picks up the new PATH, then
check:

```powershell
cargo --version
```

```powershell
probe-rs list
```

`probe-rs list` should show `STLink V2 -- 0483:3748`. The ST-Link USB driver
that STM32CubeIDE installed is all probe-rs needs.

### Another Rust on the PATH

Windows puts the system PATH before the user PATH. If another Rust is on the
system PATH, for example Chocolatey's `rust-ms` in
`C:\ProgramData\chocolatey\bin`, then `cargo` runs that one, which has no
`thumbv7m-none-eabi` target, and the build fails with "can't find crate for
`core`". Check which one runs:

```powershell
Get-Command cargo
```

It should be `%USERPROFILE%\.cargo\bin\cargo.exe`. If it isn't, either
remove the other Rust (`choco uninstall rust-ms rust` in an admin
PowerShell), or put rustup's folder first in the current window:

```powershell
$env:PATH = "$env:USERPROFILE\.cargo\bin;$env:PATH"
```

The VS Code settings in this folder already do that for VS Code.

## Build and flash from PowerShell

1. Connect the ST-Link to the Blue Pill's SWD header (3.3V, SWDIO, SWCLK,
   GND) and to USB. Both BOOT jumpers on 0.
2. From this folder:

```powershell
cargo run --release
```

That builds, flashes over the ST-Link, resets the chip and then prints its
log messages until you press Ctrl+C:

```
    Finished `release` profile [optimized + debuginfo] target(s) in 0.73s
     Running `probe-rs run --chip STM32F103C8 target\thumbv7m-none-eabi\release\button-blinky`
     Finished in 1.48s
0.000052 [INFO ] button-blinky (Embassy) started (button_blinky rust-embassy/src/main.rs:109)
0.000193 [INFO ] built with rustc 1.100.1 (20ddd0171 2026-11-25) (button_blinky rust-embassy/src/main.rs:111)
59.084194 [INFO ] Down at 59084 ms (button_blinky rust-embassy/src/main.rs:122)
59.223933 [INFO ] Up at 59223 ms (button_blinky rust-embassy/src/main.rs:122)
60.626696 [INFO ] Down at 60626 ms (button_blinky rust-embassy/src/main.rs:122)
60.694498 [INFO ] Up at 60694 ms (button_blinky rust-embassy/src/main.rs:122)
```

The first build downloads and compiles all the crates and takes a minute or
two; after that only `main.rs` is recompiled. The program keeps running on
the board after Ctrl+C.

Other commands:

| Command | What it does |
|---|---|
| `cargo build --release` | Build only. Output: `target\thumbv7m-none-eabi\release\button-blinky` (an ELF file, without the `.elf` suffix) |
| `cargo run` | Debug build, then flash and log. Larger and slower than release, easier to step through |
| `cargo clippy` | Lint: warnings about suspicious or non-idiomatic code |
| `cargo fmt` | Format the code |
| `cargo clean` | Delete `target\` |
| `probe-rs reset --chip STM32F103C8` | Reset the board |
| `probe-rs erase --chip STM32F103C8` | Erase the whole flash |

Only one program can use the ST-Link at a time: stop `cargo run` (Ctrl+C), a
VS Code debug session or CubeIDE before starting another.

## VS Code

**Extensions:** install
[rust-analyzer](https://marketplace.visualstudio.com/items?itemName=rust-lang.rust-analyzer)
(code completion, errors as you type, go to definition, inline types) and
[probe-rs Debugger](https://marketplace.visualstudio.com/items?itemName=probe-rs.probe-rs-debugger)
(flash and debug over the ST-Link). From PowerShell:

```powershell
code --install-extension rust-lang.rust-analyzer
```

```powershell
code --install-extension probe-rs.probe-rs-debugger
```

VS Code also offers them when you open the folder, from
`.vscode/extensions.json`.

**Open this folder**, not the repository root: rust-analyzer looks for
`Cargo.toml` in the folder you open, and the `.vscode` settings only apply
there.

```powershell
code projects\01-button-blinky\rust-embassy
```

If VS Code was already running when you installed Rust, close every VS Code
window first, so it sees the new PATH. The first time, rust-analyzer needs
a minute to index the crates (the progress is in the status bar).

### Build and flash: tasks

**Ctrl+Shift+B** builds release. All tasks are under Terminal > Run Task...:

| Task | Command |
|---|---|
| build (release) | `cargo build --release`, the default build task |
| build (debug) | `cargo build` |
| flash and log (release) | `cargo run --release`: build, flash, show the log in a terminal. Click in it and press Ctrl+C to stop |
| flash and log (debug) | `cargo run` |

Compiler errors appear in the Problems panel and are underlined in the code
(`"problemMatcher": ["$rustc"]`).

### Debugging: launch.json

Run and Debug (Ctrl+Shift+D), pick a configuration, F5:

| Configuration | What it does |
|---|---|
| probe-rs: debug build | Builds debug, flashes, runs. Best for stepping: variables are not optimised away |
| probe-rs: release build | The same with the release build |
| probe-rs: attach (no flashing) | Connects to the program already running on the board |

Breakpoints, stepping, the call stack and variables work as in CubeIDE. The
defmt log appears in the Debug Console
(`"rttEnabled": true`). For example, set a breakpoint on `led.toggle();` and
press the button.

The important lines of `.vscode/launch.json`:

```json
"type": "probe-rs-debug",
"request": "launch",
"preLaunchTask": "build (debug)",
"chip": "STM32F103C8",
"flashingConfig": { "flashingEnabled": true, "haltAfterReset": false },
"coreConfigs": [{
    "programBinary": "${workspaceFolder}/target/thumbv7m-none-eabi/debug/button-blinky",
    "rttEnabled": true
}]
```

`preLaunchTask` builds first, `flashingEnabled` flashes before starting, and
`haltAfterReset: false` lets it run to the first breakpoint instead of
stopping at the reset vector.

Each configuration also names probe-rs by its full path:

```json
"runtimeExecutable": "${env:USERPROFILE}\\.cargo\\bin\\probe-rs.exe",
```

so debugging works even if VS Code doesn't see probe-rs on its PATH (for
example when it was started before probe-rs was installed).

**"probe-rs doesn't seem to be installed"**: the extension shows this when
it starts and can't run `probe-rs.exe` from the PATH. That check ignores
`launch.json`. Don't click Install (probe-rs is already there); instead
tell the extension where it is in your user settings (Ctrl+Shift+P,
"Preferences: Open User Settings (JSON)"):

```json
"probe-rs-debugger.debuggerExecutable": "C:\\Users\\<you>\\.cargo\\bin\\probe-rs.exe"
```

then Ctrl+Shift+P, "Developer: Reload Window". The setting only takes a
literal path, so it goes in the user settings rather than in this folder.

### settings.json

```json
"rust-analyzer.cargo.target": "thumbv7m-none-eabi",
"rust-analyzer.cargo.allTargets": false,
"rust-analyzer.check.allTargets": false,
"rust-analyzer.check.command": "clippy",
```

rust-analyzer checks the code for the Cortex-M3 only. Without these lines it
would also check for the PC, where `#![no_std]` firmware makes no sense, and
mark errors such as a missing panic handler. `check.command` runs clippy on
every save, so its warnings show up in the editor too.

```json
"rust-analyzer.server.extraEnv": { "PATH": "${env:USERPROFILE}\\.cargo\\bin;${env:PATH}" },
"terminal.integrated.env.windows": { "PATH": "${env:USERPROFILE}\\.cargo\\bin;${env:PATH}" },
```

Puts rustup's `cargo` first for rust-analyzer and the terminals (tasks.json
does the same for the tasks). See
[Another Rust on the PATH](#another-rust-on-the-path). Without another Rust
installed these lines change nothing.

## The code, explained

`src/main.rs`, quoted with its line numbers.

### No standard library, no `main()`

```rust
#![no_std]
#![no_main]
```

`no_std`: there is no operating system, so no files, threads or heap. Only
`core` is available (types, traits, `Option`, iterators, formatting). `no_main`:
the program doesn't start at a normal `fn main()`. `cortex-m-rt` provides the
vector table and the reset handler, which copies `.data`, zeroes `.bss` (the
job of `startup_stm32f103c8tx.s` in the C version) and then calls the entry
point that `#[embassy_executor::main]` creates.

```rust
use {defmt_rtt as _, panic_probe as _};
```

(line 25) Links two crates that are never called by name: `defmt_rtt` sends
log messages to the ST-Link, and `panic_probe` is the panic handler. On a
panic (an `unwrap()` of an error, an index out of range) it prints the
message and location in the `cargo run` terminal and stops.

### The interrupt binding

```rust
bind_interrupts!(struct Irqs {
    EXTI15_10 => exti::InterruptHandler<interrupt::typelevel::EXTI15_10>;
});
```

(lines 29-31) PC15 is on EXTI line 15. On the F103, lines 10 to 15 share
one interrupt vector, `EXTI15_10`. This macro writes the `EXTI15_10`
interrupt handler (the C version would need a function named
`EXTI15_10_IRQHandler`) and makes it call the HAL's handler, which wakes up
the task waiting on the pin. `Irqs` is then passed to `ExtiInput::new`: if
the binding were missing or for the wrong line, the program wouldn't
compile.

### Setup

```rust
let p = embassy_stm32::init(Default::default());
```

(line 108) Sets up the clocks (default: the 8 MHz internal HSI oscillator,
the same as the C version), turns on the GPIO clocks, starts the time
driver, and returns `p`, which holds one value for each peripheral and pin:
`p.PC13`, `p.PC15`, `p.EXTI15` and so on. Each can be moved out once. Using
`p.PC13` for two things is a compile error, so two parts of the program
can't fight over a pin.

```rust
info!("button-blinky (Embassy) started");
// Set by build.rs at build time.
info!("built with {=str}", env!("RUSTC_VERSION"));
```

(lines 109-111) Two log lines at start-up. The second prints the compiler
that built this firmware, for example `rustc 1.100.1 (20ddd0171
2026-11-25)`, so the log shows which build is on the board. `env!` reads an
environment variable while compiling and puts its value in the program as
a string; `build.rs` sets `RUSTC_VERSION` (see below). `{=str}` tells defmt
the value is a string, so it sends it as text.

```rust
let mut led = Output::new(p.PC13, Level::High, Speed::Low);
let button = ExtiInput::new(p.PC15, p.EXTI15, Pull::Up, Irqs);
```

(lines 114-115) The LED pin as a push-pull output, high at start. The LED is
connected between 3.3 V and PC13, so high = off. The button pin as an input
with the pull-up, connected to EXTI line 15. This one line replaces the
CRH, ODR and clock writes of the C version, and the `Pull::Up` here is the
bit that c-cubeide got wrong.

`Speed::Low` is the output slew rate (2 MHz on the F1). Enough for an LED,
and it keeps the edges soft.

### Tasks

```rust
spawner.spawn(unwrap!(button_task(button)));
spawner.spawn(unwrap!(scope_task(p.PC14)));
```

(lines 117-118) Starts two tasks next to `main`. A task is an `async fn`
marked `#[embassy_executor::task]`. The executor runs whichever task is
ready until it reaches an `.await` on something that isn't ready yet (a
timer, a pin edge, an empty queue), then switches to another task. When no
task is ready, it sleeps the CPU with `WFE` until an interrupt arrives. It
is cooperative multitasking: no RTOS, no stacks per task. Each task's state
is a fixed-size `static`, worked out at compile time.

`unwrap!` stops with an error if the task couldn't be started (each task
can run once at a time, unless `pool_size` says more).

### The debounce

```rust
async fn wait_stable(button: &mut Button, level: Level) {
    loop {
        // Sleep until the pin is at `level` (returns at once if it is).
        match level {
            Level::Low => button.wait_for_low().await,
            Level::High => button.wait_for_high().await,
        }
        // Then it has to stay there. Any edge first means it bounced.
        match select(button.wait_for_any_edge(), Timer::after(DEBOUNCE)).await {
            Either::First(()) => continue,
            // Read once more: an edge just before the wait above was armed
            // would not have been seen.
            Either::Second(()) if button.get_level() == level => return,
            Either::Second(()) => continue,
        }
    }
}
```

(lines 57-73) `wait_for_low()` sets up the EXTI line for a falling edge and
sleeps until the interrupt fires. A pressed button bounces: the contacts
open and close for a few milliseconds. So after the first edge,
`select(a, b)` waits for whichever comes first: another edge (it bounced,
start over), or 20 ms of quiet (the level is stable, return). The
`get_level()` check covers an edge between the two waits, which neither
would see.

The C version gets the same result differently: it samples the pin every
1 ms and keeps a running total of the last 18 samples, with a 1/3 and 2/3
threshold. That uses the CPU every millisecond whether the button is
touched or not. Here the CPU sleeps until the button moves.

```rust
const DEBOUNCE: Duration = Duration::from_millis(20);
```

(line 38) The C version reports a press once 12 of the last 18 samples are
low, about 12-18 ms; 20 ms is in the same range. Try 1 ms to see bouncing
in the log as several `Down`/`Up` pairs per press (depends on the button).

### The button task and the event queue

```rust
static EVENTS: Channel<CriticalSectionRawMutex, BtnEvent, 10> = Channel::new();
```

(line 54) The queue from the button task to `main`, 10 events long like
`KeybQLen`. `CriticalSectionRawMutex` means it briefly disables interrupts
while it changes the queue. That makes it safe to use from tasks and from
interrupt handlers, and it's the part the C queue's `volatile` pointers
tried to provide. A plain `static mut` queue wouldn't compile without
`unsafe`.

```rust
async fn button_task(mut button: Button) {
    loop {
        wait_stable(&mut button, Level::Low).await;
        let event = BtnEvent { action: BtnAction::Down, time: Instant::now() };
        ...
        let _ = EVENTS.try_send(event);
```

(lines 76-87) Waits for a stable press, builds the event with its timestamp
first (the order c-cubeide got wrong), and puts it in the queue. Then the
same for the release. `try_send` drops the event when the queue is full,
which is what the C queue does too. `send(event).await` would instead wait
for room.

### The main loop

```rust
loop {
    let event = EVENTS.receive().await;
    info!("{} at {} ms", event.action, event.time.as_millis());
    if event.action == BtnAction::Down {
        led.toggle();
    }
}
```

(lines 120-126) The C main loop spins, checking the queue over and over.
`receive().await` sleeps until an event arrives. `info!` is defmt's log
macro: only an index to the format string and the two values are sent over
the ST-Link, and probe-rs looks up the text in the `.elf`. So logging takes
a few bytes and microseconds on the chip, and the strings don't take up
flash.

### The scope signal

```rust
let mut ticker = Ticker::every(Duration::from_millis(1));
loop {
    scope.toggle();
    ticker.next().await;
}
```

(lines 97-101) Toggles PC14 every 1 ms, as the C SysTick handler does. A
`Ticker` keeps a fixed period: each tick is due 1 ms after the previous one,
not 1 ms after the task last ran, so a late tick doesn't shift the ones
after it. The square wave on the scope shows that the executor and time
driver are running, and its jitter shows how long other tasks hold the CPU.

The timer behind `Timer` and `Ticker` is TIM4 (`time-driver-any` in
`Cargo.toml` lets the HAL pick a free one), at 1 MHz (`tick-hz-1_000_000`).
SysTick isn't used.

## The build files, explained

### Cargo.toml

```toml
embassy-stm32 = { version = "0.6.0", features = ["defmt", "stm32f103c8", "memory-x", "time-driver-any", "exti"] }
```

(line 10) The HAL. Features switch parts of a crate on:

- `stm32f103c8`: the chip. It selects the registers, pins, interrupts and
  memory sizes. Like `STM32F103C8Tx` in the CubeIDE settings
- `memory-x`: write the `memory.x` linker file (flash at 0x08000000, 64 KB;
  RAM at 0x20000000, 20 KB), the part of `STM32F103C8TX_FLASH.ld` that
  differs per chip
- `time-driver-any`: use a hardware timer for `embassy-time`
- `exti`: the `ExtiInput` driver
- `defmt`: HAL types can be printed with `info!`

```toml
embassy-time = { version = "0.5.2", features = ["defmt", "defmt-timestamp-uptime", "tick-hz-1_000_000"] }
```

(line 14) `tick-hz-1_000_000`: time counts in microseconds, so 1 ms is
exactly 1000 ticks. `defmt-timestamp-uptime`: each log line starts with the
time since reset, in seconds.

```toml
[profile.dev]
opt-level = "s"

[profile.release]
debug = 2
lto = "fat"
codegen-units = 1
```

(lines 28-36) `cargo build` uses the `dev` profile, `cargo build --release`
the `release` profile. Unoptimised Rust (`opt-level = 0`) is many times
larger than optimised, so even the debug build is optimised for size.
`debug = 2` keeps full debug information in the release `.elf`; as in C, it
doesn't end up in flash. `lto` and `codegen-units = 1` let the compiler
optimise across all crates at once, which makes the binary smaller.

The crate versions are the newest on 2026-12-20. `Cargo.lock` records the
exact versions of the more than 100 crates in the build, so a build next
year is the same.
`cargo update` moves to newer compatible versions.

### .cargo/config.toml

```toml
[build]
target = "thumbv7m-none-eabi"

[target.thumbv7m-none-eabi]
runner = "probe-rs run --chip STM32F103C8"

[env]
DEFMT_LOG = "info"
```

`target`: always build for the Cortex-M3, so you never have to type
`--target`. `runner`: what `cargo run` does with the built program. For a PC
program it would start it; here it hands it to `probe-rs run`, which
flashes, resets, and prints the log. `DEFMT_LOG`: log levels below `info`
(`debug!`, `trace!`) are left out of the build entirely. Set it to `trace`
to see the HAL's own messages.

### build.rs

```rust
println!("cargo:rustc-link-arg-bins=-Tlink.x");
println!("cargo:rustc-link-arg-bins=-Tdefmt.x");
println!("cargo:rustc-link-arg-bins=--nmagic");
```

Cargo runs `build.rs` on the PC before compiling the firmware (this is the
"helper code" that needs a PC linker, hence the GNU host toolchain). It
passes linker arguments, and records the compiler version. `link.x` from cortex-m-rt is the linker
script: the vector table at the start of flash, then `.text`, `.rodata`,
`.data` and `.bss`. It includes `memory.x` for the sizes. Together they do
the job of `STM32F103C8TX_FLASH.ld`. `defmt.x` keeps the log strings in a
section of the `.elf` that isn't loaded into flash.

```rust
let rustc = std::env::var("RUSTC").unwrap_or_else(|_| "rustc".into());
let version = Command::new(rustc)
    .arg("-V")
    ...
println!("cargo:rustc-env=RUSTC_VERSION={version}");
```

Cargo tells `build.rs` which compiler it uses in the `RUSTC` variable.
`build.rs` runs it with `-V` and hands the output to the compiler as the
`RUSTC_VERSION` variable, which `env!` in `main.rs` reads. A different
compiler version rebuilds everything anyway, so the line is always current.

### rust-toolchain.toml

```toml
[toolchain]
channel = "1.100.1"
targets = ["thumbv7m-none-eabi"]
components = ["rustfmt", "clippy"]
```

When you run `cargo` in this folder, rustup reads this file first and uses
Rust 1.100.1, whatever your default is. Pinning the version means the
firmware is built by the same compiler next year as today, like the
`Cargo.lock` for the crates. To move to a newer Rust, change the version
here, build, and test.

The host part (GNU on Windows) isn't in the file: it comes from
`--default-host` when rustup was installed, so the file works on Linux and
macOS too. On a PC without 1.100.1, install it once from this folder:

```powershell
rustup toolchain install
```

That reads the file and installs the version, target and components.
(Current rustup still installs a missing toolchain by itself on the first
`cargo build`, but warns that this will stop working.) On a new PC, rustup
plus probe-rs is all you need to install.

## What to try next

- 72 MHz: the Blue Pill has an 8 MHz crystal. Set up `embassy_stm32::Config`
  with `rcc.hse`, the PLL (×9) and the bus dividers before `init()`. Nothing
  else changes: timers and delays keep their meaning
- Debounce in the log: set `DEBOUNCE` to 1 ms and watch the `Down`/`Up`
  pairs a single press gives
- Breakpoint on `led.toggle();` in VS Code, then press the button

## Verified on hardware

Tested on a Blue Pill on 2026-12-20, button from PC15 to GND, no external
pull-up, release build flashed with `cargo run --release`: each press
toggles the LED, and the log shows one `Down` and one `Up` per press, with
no bounce.

## How it boots

The Cortex-M3 reads the initial stack pointer and the reset vector from the
first two words of flash at 0x08000000, the same as in the
[C version](../c-cubeide/README.md#how-it-boots). Here `cortex-m-rt` provides
both: its reset handler initialises RAM and jumps to the entry point that
`#[embassy_executor::main]` generates, which starts the executor and spawns
`main` as the first task. For the ST-Link and SWD see
[Programming and debugging](../../../boards/blue-pill/README.md#programming-and-debugging-st-link--swd)
in the board README.
