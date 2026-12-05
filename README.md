# GB-Emu - An emulator for Gameboy DMG

> **Disclaimer:** This is an unofficial, open-source emulator project developed for educational purposes. It is not affiliated with or endorsed by Nintendo. The author assumes no responsibility for any misuse of this software, including but not limited to the use of copyrighted ROMs or any other activity that may violate applicable laws. Users are solely responsible for ensuring their use of this software complies with all relevant laws and regulations in their jurisdiction.

## Introduction

![Tetris gameplay on GB-Emu](docs/gameplay.png)

I have been wondering about emulators since I found the Youtube channel for [Modern-Vintage-Gamer](https://www.youtube.com/@ModernVintageGamer) for the last few years. An emulator seemed like the perfect way to explore underlying hardware architecture, understanding their nitty-gritty details and working close to the metal. For me, with all my professional experience being in web backend development, this was a daunting endeavor. At times, I felt extremely unprepared and found it difficult to understand nuances and implementation details. While I wrote many parts of the code myself since it was also an attempt in learning Odin and this is my first Odin project, I had to delegate some parts to Claude and use Gemini for distilling documentation I found online and blog posts. I used an implementation spec that I generated and used that as my starting point for development. Along the way, I had snippets and parts of my code checked and reviewed by Claude and Gemini as I added them.

The most excruciating part was getting the timing right for Blargg's timing test and understanding several memory access bugs. Here, work was delegated to Claude to fix the timing measurements (specfically, T-Cycles returned from instruction calls and execute cycles) to return correct consumed T-Cycle counts.

## Overview

The project was developed in Odin as I wanted to complete a project in Odin to explore the language and low-level programming. I really enjoyed working with Odin. This project has no external dependency other than `raylib` which provides the adapter for sound, graphics and joypad. `raylib` needs to be installed to build the project locally. What this repo includes:

- **.github/**: For CI workflow
- **adapters/**: For sound, graphics and joypad integration code for raylib
- **gb.odin**: The main interface for managing emulator components
- **components/**: For hardware components that were emulated including CPU, PPU, APU, etc.,.
- **system/**: Shared types and helpers
- **opcodes/**: Early attempts to load opcodes from JSON; deprecated and not used
- **main.odin**: Entry point for the emulator
- **tests/**: Unit tests and Blarggs test suite
- **run_tests.sh**: Test runner script

## System Components

| Component     | Description                                                                                                    |
| ------------- | -------------------------------------------------------------------------------------------------------------- |
| **CPU**       | Emulates the Sharp SM83 (LR35902) processor, handling instruction decoding, execution, and interrupt servicing |
| **PPU**       | Picture Processing Unit responsible for rendering backgrounds, windows, and sprites to a 160x144 display       |
| **APU**       | Audio Processing Unit generating sound through two pulse channels, a wave channel, and a noise channel         |
| **MMU**       | Memory Management Unit mapping the 64KB address space across ROM, RAM, VRAM, and I/O registers                 |
| **Timer**     | Implements the DIV, TIMA, TMA, and TAC registers driving the system clock divider and programmable timer       |
| **Cartridge** | Handles loading of boot and game ROMs into memory                                                              |
| **MBC**       | Memory Bank Controller for bank-switching ROM and external RAM on cartridges larger than 32KB                  |
| **Joypad**    | Reads the 2x4 button matrix (D-pad and action buttons) via the P1/JOYP register                                |
| **Serial**    | Emulates the Game Link Cable serial transfer interface for data exchange                                       |

## Roms

To use the emulator with actual game ROMs, a copy of `dmg_boot.bin` GB system ROM will be needed. It needs to be a `roms/` directory at the root of the emulator. Game ROM paths are passed via CLI. This repo does not include any system or game ROMs.

## Usage

```
./gb-emu <PATH_TO_GAME_ROM>
```

## References

- Rylev. [DMG-01: How to Emulate a Game Boy](https://rylev.github.io/DMG-01/public/book/). A step-by-step guide to building a Game Boy emulator from scratch.

- gbdev.io. [Game Boy Opcode Table](https://gbdev.io/gb-opcodes/optables/). Interactive reference table for all SM83 CPU opcodes.

- RGBDS. [GBZ80 CPU Instruction Set Reference](https://rgbds.gbdev.io/docs/v1.0.3/gbz80.7). Detailed documentation of every Game Boy CPU instruction, flags, and timing.

- Gekkio. [DMG-CPU-06 Schematics](https://github.com/Gekkio/gb-schematics/blob/main/DMG-CPU-06/schematic/DMG-CPU-06.pdf). Reverse-engineered schematics of the original Game Boy DMG CPU board.

- AntonioND. [GiiBiiAdvance Documentation](https://github.com/AntonioND/giibiiadvance/tree/master/docs). Technical documentation covering Game Boy hardware behavior and edge cases.

- Eater, B. [Build an 8-Bit Computer from Scratch](https://eater.net/8bit). A series on building a programmable computer on breadboards, useful for understanding low-level hardware concepts.

- Blargg. [Blargg's Game Boy Test ROMs](https://github.com/retrio/gb-test-roms). A collection of test ROMs for verifying Game Boy emulator accuracy including CPU instructions, timing, and audio.

## What works?

1. Boot ROM loads properly (tested)
2. Game ROM loads properly (tested)
3. Gameplay works (played Tetris-Rev1)

## Issues

1. Sound is still a bit garbled (due to speed or mixing). Need to investigate further and fix.

## License

Relased under MIT license
