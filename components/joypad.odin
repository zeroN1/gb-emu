package components

/*
	Joypad Input
	------------
	FF00 — P1/JOYP: Joypad
	
	The eight Game Boy action/direction buttons are arranged as a 2×4 matrix. 
	Select either action or direction buttons by writing to this register, then read out the bits 0-3.

	P1 | 	7	6	|		5		|		4		|		3		|		2		|		1		|		0		|
	-----------------------------------------------------------------------------------------------------------------
	   |	unused	| 	Sel buttons	|	Sel D-Pad	|	Start/Down	|	Select/Up	|	B/Left		|	A/Right		|
	   
	- Select buttons: If this bit is 0, then buttons (SsBA) can be read from the lower nibble.
	- Select d-pad: If this bit is 0, then directional keys can be read from the lower nibble.
	- The lower nibble is Read-only. Note that, rather unconventionally for the Game Boy, a button being pressed is seen as the corresponding bit being 0, not 1.
	- If neither buttons nor d-pad is selected ($30 was written), then the low nibble reads $F (all buttons released).

	Note:
	-----
	Most programs read from this port several times in a row (the first reads are used as a short delay, 
	allowing the inputs to stabilize, and only the value from the last read is actually used).
*/

import Sys "../system"
import "core:math/bits"

JoypadInput :: enum u8 {
	A,
	B,
	Select,
	Start,
	Right,
	Left,
	Up,
	Down,
}

Joypad :: struct {
	flag:      u8,
	selected:  bit_set[JoypadInput],
	container: ^Sys.Container,
}

init_joypad :: proc(container: ^Sys.Container) -> ^Joypad {
	j, err := new(Joypad)
	if err != nil {
		panic("joypad init failed")
	}

	j.container = container
	container.jpad = j
	j.flag = 0x30 // both input rows deselected at start

	return j
}

step_joypad :: proc(j: ^Joypad) -> u32 {
	return u32(0)
}

read_joypad :: proc(j: ^Joypad) -> u8 {
	res := u8(0x0F) // if all btns are unpressed, lower 4 bits set to 1

	// Bit 5 == 0 -> Action Buttons selected
	buttons_selected := (j.flag & (1 << 5)) == 0
	if buttons_selected {
		if .A in j.selected do res &= ~(u8(1) << 0)
		if .B in j.selected do res &= ~(u8(1) << 1)
		if .Select in j.selected do res &= ~(u8(1) << 2)
		if .Start in j.selected do res &= ~(u8(1) << 3)
	}

	// Bit 4 == 0 -> Directional Pad selected
	dpad_selected := (j.flag & (1 << 4)) == 0
	if dpad_selected {
		if .Right in j.selected do res &= ~(u8(1) << 0)
		if .Left in j.selected do res &= ~(u8(1) << 1)
		if .Up in j.selected do res &= ~(u8(1) << 2)
		if .Down in j.selected do res &= ~(u8(1) << 3)
	}

	// Preserve CPU's select bits (bits 4 & 5), keep bits 6 & 7 high (0xC0), combine with inputs
	return 0xC0 | (j.flag & 0x30) | res
}

/*
	- Masking Write-Protected Bits
		The CPU is only allowed to write to bits 4 and 5 (the select lines). The lower 4 bits (bits 0–3) are read-only input pins 
		driven directly by physical button switches, while bits 6 and 7 are completely unmapped.
		-- Filter the Input: Take the incoming byte from the CPU write and isolate bits 4 and 5 using a bitmask (0x30)
		-- Preserve Internal State: Update only the select line state in your Joypad struct with these two bits, 
			discarding any values the CPU attempts to write to bits 0–3 or 6–7.

	- Falling-Edge Detection for Interrupts
		The Game Boy triggers a Joypad Interrupt (Bit 4 of IF) whenever a button input transitions from high (1, unpressed) to low (0, pressed). 
		Writing new select lines can alter which buttons are active and instantly create a falling edge.
		-- Evaluate Pre-Write State: Calculate what the lower 4 input bits (0–3) were immediately before the write.
		-- Evaluate Post-Write State: Calculate what the lower 4 input bits become after updating the select lines with the new byte.
		-- Detect High-to-Low Transitions: Compare each bit (0 through 3). If any bit was 1 before the write and becomes 0 after the write, trigger a Joypad signal on SignalBu

	- Handling Low-Power STOP Mode Wakeup
		Games frequently write 0x00 to $FF00 right before executing the STOP instruction to enable all button matrix line
		-- Ensuring your write logic immediately recalculates the lower 4 bits and emits an interrupt signal on a falling edge guarantees that 
			any subsequent button press (or an existing press revealed by enabling a select line) will wake the CPU from its sleep state.
*/
write_joypad :: proc(j: ^Joypad, v: u8) {
	old := read_joypad(j) & 0x0F // lower 4 bits
	j.flag = 0xC0 | (v & 0x30)
	new_v := read_joypad(j) & 0x0F

	if (old & ~new_v) != 0 {
		signal := get_signalbus(j.container)
		set_flag_signal(signal, .Joypad)
	}
}

button_pressed_joypad :: proc(j: ^Joypad, input: JoypadInput) {
	old := read_joypad(j) & 0x0F
	j.selected += {input}
	new_v := read_joypad(j) & 0x0F

	if (old & ~new_v) != 0 {
		signal := get_signalbus(j.container)
		set_flag_signal(signal, .Joypad)
	}
}

button_released_joypad :: proc(j: ^Joypad, input: JoypadInput) {
	j.selected -= {input}
}

deinit_joypad :: proc(j: ^Joypad) {
	free(j)
}
