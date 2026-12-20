# stm32-lab

Learning and documenting embedded development on STM32, from bare-metal C
written in an IDE up to modern CMake and Rust workflows.

Each project is one small, self-contained exercise. A project can have
several implementations side by side, so the same behaviour can be compared
across toolchains and styles.

## Layout

```
stm32-lab/
├── boards/            Notes per board (pinout, quirks, flashing)
│   └── blue-pill/
├── docs/              Cross-project notes: toolchains, debugging, setup
├── hardware/          Wiring diagrams, schematics, photos
└── projects/
    └── 01-button-blinky/
        ├── c-cubeide/     Original STM32CubeIDE bare-metal project
        └── c-cmake/       Same firmware, CMake + Ninja build, bugs fixed
```

Planned implementations per project:

| Folder         | What it is                                         |
|----------------|----------------------------------------------------|
| `c-cubeide/`   | Original STM32CubeIDE project, kept as written     |
| `c-cmake/`     | Same C code with bugs fixed, built with CMake + arm-none-eabi-gcc |
| `rust-embassy/`| Rust rewrite using Embassy                         |

## Projects

| #  | Project                                         | Board     | Implementations |
|----|-------------------------------------------------|-----------|-----------------|
| 01 | [button-blinky](projects/01-button-blinky/)     | Blue Pill | c-cubeide       |

## Host platforms

Builds target native Windows first. Linux (Ubuntu) is supported too, and CI
runs on Ubuntu.
