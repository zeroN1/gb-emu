package peripheral

/*
	The Serial Transfer Interface
	-----------------------------
	The Serial Transfer component emulates the Game Boy's Game Link Cable hardware interface. 
	In physical hardware, it transfers 8 bits of data serially (bit-by-bit) between two Game Boys 
	or connected peripherals (like the Game Boy Printer).

	The hardware exposes two main 8-bit I/O registers in memory:
	- SB ($FF01 - Serial Transfer Data): Holds the 8-bit data byte to be transmitted or the byte being received.
	- SC ($FF02 - Serial Transfer Control): Controls the transfer operation and clock source:
		-- Bit 7 (Transfer Start Flag): 1 = Transfer requested/in-progress; 0 = No transfer / complete. (Automatically cleared when the transfer finishes).
		-- Bit 1 (Clock Speed): Game Boy Color only (1 = Fast 512 kHz clock, 0 = Normal 8192 Hz clock). Ignored on DMGs.
		-- Bit 0 (Shift Clock): Selects the clock source:
			--- 1 = Internal Clock (Master): The Game Boy drives the transfer clock (~8192 Hz on DMG).
			--- 0 = External Clock (Slave): The other connected device drives the clock.

	Functional Mechanics (Master vs. Slave)
	---------------------------------------
	Internal Clock (Master Mode):
		When the CPU writes a byte to SC with Bit 7 set (1) and Bit 0 set (1):
		- The Game Boy initiates a serial transfer using its internal clock.
		- At a rate of 8,192 Hz, 1 bit is shifted out of SB to the serial port, and 1 bit from the external line is shifted into SB from the bottom.
		- Because full byte transmission requires shifting 8 individual bits, a standard DMG transfer takes exactly 512 T-Cycles (128 M-Cycles / ~1 millisecond).

	External Clock (Slave Mode):
		When Bit 0 is 0, the Game Boy waits for an external clock signal from a connected cable. 
		In an offline/standalone emulator without netplay connected, an external transfer will never complete unless simulated by a fake external link helper.
	
	Usage Per Frame Cycle (Stepping Logic):
	In your integrated GB loop, the Serial component is stepped alongside the Timer and PPU after CPU opcode execution:
	- State Tracking: The Serial component maintains an internal bit-shifting progress counter or a remaining cycle countdown 
		(e.g., initialized to 512 T-Cycles when Bit 7 of SC is written).
	- Per-Instruction Step: On every iteration of the main loop, pass the T-Cycles consumed by the CPU to serial_step.
	- Countdown Processing: If a transfer is active (Bit 7 of SC is 1 and Bit 0 is 1), decrement the serial clock counter by the elapsed cycle count.
	- Completion Handling:
		-- When the cycle counter reaches 0 (after 512 T-Cycles):
			--- The transfer completes.
			--- SB is updated with the received byte (if disconnected, it typically receives dummy $FF).
			--- Bit 7 of SC is automatically cleared (0) to indicate the bus is now idle.

	Interrupt Signaling and Flag Updates:
		When a serial transfer completes:
		- Serial Interrupt Request: The Serial module immediately signals an interrupt.
		- SignalBus Integration: The Serial component sets the Serial Interrupt flag (Bit 3 in IF / $FF0F, or .Serial on your SignalBus).
		- Hardware Purpose: This notifies the CPU that SB now contains the newly received byte and that a new byte can safely be written to SB for the next transfer.

	Emulator Implementation Shortcut (Dummy Serial / Blargg Tests):
		For test ROM suites (such as Blargg's CPU/instruction tests), test output is printed directly to the Serial port:
		- Test ROMs write ASCII character bytes to SB, then trigger a transfer by writing 0x81 to SC.
		- Rather than waiting 512 T-Cycles bit-by-bit, standard emulators intercept writes to SC where Bit 7 is set, 
			immediately print the character in SB to standard output (console log or terminal debug buffer), reset Bit 7 of SC, 
			and immediately trigger the .Serial signal on the SignalBus.
*/

import S "../signal"
import Sys "../system"
import "core:fmt"

SerialTransfer :: struct {
	rem_cycle: u32, // a countdown for remaining cycles
	container: ^Sys.Container,
}

init_serialtransfer :: proc(container: ^Sys.Container) -> ^SerialTransfer {
	s, err := new(SerialTransfer)
	if err != nil {
		panic("serial transfer inital failed")
	}

	s.container = container

	return s
}

deinit_serialtransfer :: proc(s: ^SerialTransfer) {
	free(s)
}

// treat chunk as ASCII bytes
write_serial :: proc(s: ^SerialTransfer, chunk: u8) {
	fmt.printf("%c ", chunk) // dumping to stdout is considered transfer
	signal := cast(^S.SignalBus)s.container.signal
	signal.cflags -= {.SerialWrite}
	S.unset_flag(signal, S.SIFlags.Serial) // set to 0 to indicate transfer done
}

step_serial :: proc(s: ^SerialTransfer, cpu_steps: u32) -> u32 {
	signal := cast(^S.SignalBus)s.container.signal
	if S.SCFlags.SerialWrite in signal.cflags {
		// 0x81 written to $FF02;
	}

	return u32(0)
}
