# Motion black box

A flight recorder for motion, on an STM32F446RE. It reads an MPU-6500
accelerometer and gyroscope **1000 times a second, all the time**, and when it
feels a knock it keeps **the second before and the second after**. A command
line over USB serial shows its health, and a small Python tool draws the saved
knock.

It runs on [Baton](https://github.com/purushothdl/baton-rtos), a preemptive
real-time kernel I wrote from scratch, and uses no vendor library: only
register definitions.

![A knock: acceleration and rotation, one second either side](docs/images/knock-graph.png)

## How it works

```
TIM3, every 1 ms ──► DMA read of the sensor over SPI (15 bytes)
                       │
                       ▼ DMA interrupt
                    tray (Baton queue, 16 readings)
                       │
        Record (priority 3) ── saves into a 2000-reading loop; after a knock it
                       │        runs on 1000 more readings, then freezes
                       ▼
                    Detect's tray (16)
                       │
        Detect (priority 2) ── jump = change in acceleration over 1 ms, X+Y+Z;
                                3500 mg or more is a knock

        Talk (priority 1) ──── the command line; tends the watchdog
```

- **Interrupts only move data.** Every decision is made in a task.
- **Every reading carries its number** (the timer beat that started it), so a
  gap shows up wherever it happens: `missing`, `lost`, `dropped`.
- **Each shared value has one writer.** Where two values must change together,
  a critical section.
- **The watchdog checks progress, not just that something runs.** Talk restarts
  it only if Record received a reading and Detect took one (or had nothing to
  do). So a task that spins *and* a task that waits forever both reset the board.

## Measured

All at `-O2`.

- **11 minutes at 1 kHz, 666,921 readings, 0 missing.**
- **CPU load 1.1%** while recording.
- A hard knock reaches 14 g; the sensor runs at ±16 g and ±2000 deg/s.

## Fault tests

Each fault is made on purpose from the command line, and the counters show what
broke and what did not.

| Fault | Result |
|---|---|
| Unplug the sensor, plug it back | `GONE`, then `OK`: the sensor is reset and set up again, readings resume, 0 missing |
| `flood 2000`: typing at the full 115200 baud | 35% of typed characters dropped, **0 readings lost** (the echo fills the output first) |
| `stuck talk 5` | the board resets: watchdog |
| `stuck detect 5` | the board resets: watchdog (without it: Detect drops 4983 readings while recording continues) |
| `stuck record 5` | the board resets: watchdog (without it: 4983 readings lost, 5000 minus the 16-reading tray) |
| `stuck timer 5`: readings stop, every task still runs | the board resets: no progress |
| `dump`: 8 s of printing | no reset: Talk tends the watchdog between lines |

`status` shows why the board last reset (`watchdog`, `reset pin`, `power on`,
`software`).

## Hardware

- NUCLEO-F446RE (STM32F446RE, Cortex-M4F at 180 MHz)
- MPU-6500 module on SPI1 at 703 kHz (the sensor's limit is 1 MHz):

| MPU-6500 | Nucleo |
|---|---|
| VCC | 3V3 |
| GND | GND |
| SCL (SCLK) | PB3 (D3) |
| SDA (SDI) | PB5 (D4), MOSI |
| AD0 (SDO) | PB4 (D5), MISO |
| NCS | PB6 (D10) |

The command line is USART2 at 115200 baud, through the board's ST-LINK USB port.

## Build and run

Needs `arm-none-eabi-gcc`, `probe-rs`, `tio` and `python3`.

```bash
git clone --recurse-submodules https://github.com/purushothdl/motion-black-box.git
cd motion-black-box
make flash          # build at -O2 and flash over SWD (OPT=0 to debug)
make monitor        # the command line; quit with Ctrl-t q
```

| Command | Does |
|---|---|
| `status` | uptime, last reset, CPU load, free stack, readings received and missing, sensor state, biggest jump, the latest reading |
| `knock` | whether a knock is saved, and the readings around it |
| `dump` | the saved 2000 readings as CSV |
| `arm` | forget the knock and wait for the next |
| `flood <n>`, `stuck <task> <s>` | fault tests (above) |

To draw the saved knock, quit the monitor and run `make graph`. It fetches the
recording, checks that no line went missing, saves a CSV and an HTML page in
`build/graphs/`, and opens it. `python3 tools/graph.py file.csv` redraws a saved
one.

## Layout

```
src/            the application: sampler, recorder, detect, talk, watchdog
src/faults/     fault tests: flood (TIM5 types into the UART), stuck tasks
lib/core/       drivers: clock, UART, SPI, command line, number printing
lib/devices/    the MPU-6500: registers, the DMA read, units
board/          startup code, linker script, CMSIS headers
baton/          the kernel (git submodule)
tools/          graph.py: fetch and draw a knock (Python standard library only)
```

## Known limits

- The recording is in RAM: a reset loses it.
- A loose wire can give garbled readings that are not all zeros, so they are
  not caught as a missing sensor; they can look like a knock.
- CPU load is measured over 1 second, so right after a `dump` it still shows the
  dump.
- A large paste into the terminal can freeze the ST-LINK's USB serial link on
  macOS (the board keeps running); `flood` tests the same thing on the board.
