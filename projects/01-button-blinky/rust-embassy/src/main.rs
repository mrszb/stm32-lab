//! Button blinky for the Blue Pill (STM32F103C8), with Embassy.
//!
//! Same behaviour as ../c-cmake:
//!  - PC15: button to GND, input with the internal pull-up, pressed = low
//!  - PC13: on-board LED (active low), toggled on every debounced press
//!  - PC14: toggles every 1 ms, a debug signal for the scope
//!
//! The C version samples the button in SysTick every 1 ms. Here the button
//! task sleeps until the EXTI interrupt reports an edge on PC15, and the
//! debounce is a timer: a level counts only after it has held for 20 ms.

#![no_std]
#![no_main]

use defmt::{info, unwrap};
use embassy_executor::Spawner;
use embassy_futures::select::{Either, select};
use embassy_stm32::exti::{self, ExtiInput};
use embassy_stm32::gpio::{Level, Output, Pull, Speed};
use embassy_stm32::mode::Async;
use embassy_stm32::{Peri, bind_interrupts, interrupt, peripherals};
use embassy_sync::blocking_mutex::raw::CriticalSectionRawMutex;
use embassy_sync::channel::Channel;
use embassy_time::{Duration, Instant, Ticker, Timer};
use {defmt_rtt as _, panic_probe as _};

// PC15 is on EXTI line 15. On the F103, lines 10 to 15 share one interrupt,
// EXTI15_10. This connects it to the HAL's handler, which wakes the task.
bind_interrupts!(struct Irqs {
    EXTI15_10 => exti::InterruptHandler<interrupt::typelevel::EXTI15_10>;
});

/// PC15 with its EXTI line, in async mode (the wait_for_* methods).
type Button = ExtiInput<'static, Async>;

/// How long a new button level must hold before it counts.
/// The C version needs 12 of 18 samples at 1 ms; 20 ms is in the same range.
const DEBOUNCE: Duration = Duration::from_millis(20);

#[derive(Clone, Copy, PartialEq, defmt::Format)]
enum BtnAction {
    Up,
    Down,
}

#[derive(Clone, Copy, defmt::Format)]
struct BtnEvent {
    action: BtnAction,
    time: Instant,
}

/// The event queue from the button task to main, 10 entries like the C
/// KeybQLen. A static Channel is safe to share: it locks internally.
static EVENTS: Channel<CriticalSectionRawMutex, BtnEvent, 10> = Channel::new();

/// Wait until the button has been at `level` for DEBOUNCE without a change.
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

#[embassy_executor::task]
async fn button_task(mut button: Button) {
    loop {
        wait_stable(&mut button, Level::Low).await;
        let event = BtnEvent { action: BtnAction::Down, time: Instant::now() };
        // try_send: if main falls 10 events behind, drop the new one,
        // like the C queue does when it is full.
        let _ = EVENTS.try_send(event);

        wait_stable(&mut button, Level::High).await;
        let event = BtnEvent { action: BtnAction::Up, time: Instant::now() };
        let _ = EVENTS.try_send(event);
    }
}

/// PC14 toggles every 1 ms: a 500 Hz square wave on the scope while the
/// executor and the time driver are running.
#[embassy_executor::task]
async fn scope_task(pin: Peri<'static, peripherals::PC14>) {
    let mut scope = Output::new(pin, Level::Low, Speed::Low);
    // A Ticker keeps a fixed period: the next tick is 1 ms after the last
    // tick, not 1 ms after this task happened to run.
    let mut ticker = Ticker::every(Duration::from_millis(1));
    loop {
        scope.toggle();
        ticker.next().await;
    }
}

#[embassy_executor::main]
async fn main(spawner: Spawner) {
    // Default config: 8 MHz internal HSI oscillator, as in the C version.
    // init() also enables the GPIO clocks before any pin is used.
    let p = embassy_stm32::init(Default::default());
    info!("button-blinky (Embassy) started");
    // Set by build.rs at build time.
    info!("built with {=str}", env!("RUSTC_VERSION"));

    // LED off at start: PC13 drives the LED's cathode, so high = off.
    let mut led = Output::new(p.PC13, Level::High, Speed::Low);
    let button = ExtiInput::new(p.PC15, p.EXTI15, Pull::Up, Irqs);

    spawner.spawn(unwrap!(button_task(button)));
    spawner.spawn(unwrap!(scope_task(p.PC14)));

    loop {
        let event = EVENTS.receive().await;
        info!("{} at {} ms", event.action, event.time.as_millis());
        if event.action == BtnAction::Down {
            led.toggle();
        }
    }
}
