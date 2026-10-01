package components

// Timer and Divider Registers
/*
	The Game Boy hardware runs on a base crystal oscillator operating at 4,194,304 Hz (4.19 MHz). This base clock signal is called a T-Cycle (Time Cycle).

	- T-Cycles (Dot Clock): The raw oscillator pulses 4.19 MHz
	- M-Cycles (Machine Cycles): The SM83 CPU processes data in internal steps where 1 M-Cycle = 4 T-Cycles. 
		The CPU's effective speed is 1.048576 MHz
	- Memory Bottleneck: Every external memory access (reading an instruction, reading RAM) takes exactly 1 M-Cycle = 4 T-Cycles

	- 1 T Cycle = 1 / 4.19 MHz ~= 238.4 ns
	- The CPU doesn't measure how long an instruction took on a host CPU — it simply looks up or calculates 
		the fixed number of M-Cycles the LR35902 hardware spec says that opcode takes
	
	- The 4 Timer Registers at a Glance

		Address |	Name 				| Symbol		| Bus Size		| Read/Write	|	Purpose
		$FF04	| Divider Register		| DIV			| 8-bit			| R/W*			| Increments constantly at 16,384 Hz. Writing ANY value resets it to 0x00
		$FF05	| Timer Counter			| TIMA			| 8-bit			| R/W			| Active timer counter. Increments at a rate set by TAC. Triggers an interrupt on overflow.
		$FF06	| Timer Modulo			| TMA			| 8-bit			| R/W			| When TIMA overflows (0xFF $\rightarrow$ 0x00), TIMA is reloaded with this value.
		$FF07	| Timer Control			| TAC			| 8-bit			| R/W			| Controls whether TIMA is running and selects its clock speed.
		
	1. DIV ($FF04) — The Divider
		DIV is simply the upper 8 bits (bits 15–8) of this internal 16-bit system counter.
		Because bit 8 flips every 256 T-Cycles (64 M-Cycles), DIV increments at: 4.19 MHz / 256 = 16,384 Hz
		Crucial Rule: Any write to $FF04 (regardless of the byte written) resets the entire internal 16-bit counter to 0x0000. 
			This resets both DIV and the internal clock dividers for TIMA.

	2. TAC ($FF07) - Timer Control
		Controls the behavior of TIMA using bits 0–2:
			- Bit 2 (Enable): 1 = TIMA is running; 0 = TIMA is stopped.
			- Bits 1–0 (Clock Select): Selects which bit of the internal 16-bit counter triggers a TIMA increment:

				Bits 1-0	| T-Cycle Division	| M-Cycle Division	| Frequency
					00		|	Every 1024 T	| 	Every 256M		| 4_096 	Hz
					01		|	Every 16 T		|	Every 4M		| 262_144 	Hz
					10		|	Every 64 T		|	Every 16M		| 65_536 	Hz
					11		|	Every 256 T		|	Every 64M		| 16_384 	Hz
	
	3. TIMA ($FF05) & TMA ($FF06) — Timer Counter & Modulo
		When enabled by TAC, TIMA increments at the frequency selected by TAC.
		When TIMA reaches 0xFF and increments, it overflows back to 0x00.
		Upon overflow, two things happen:
			- TIMA is reloaded with the value stored in TMA ($FF06).
			- The Timer Interrupt Flag (Bit 2 of IF / $FF0F) is set to 1.

	
	On real hardware, TIMA increments on a falling edge (1 -> 0) of the selected bit ANDed with the TAC 
	enable bit:

		Timer Signal = InternalCounter[Bit]  AND TAC.Enable

	When TAC.Enable goes from 1 to 0 (or when DIV is reset to 0), this signal can drop to 0 prematurely, triggering an unexpected TIMA increment. 
	This is the famous DIV write glitch on the Game Boy.
*/

import "../system"
import "core:math/bits"

Timer :: struct {
	ic:                          u16, // the internal 16-bit counter
	// div:                         u8,
	tac:                         u8,
	tima:                        u8,
	tma:                         u8,
	tima_overflow_delay_enabled: bool, // for M-Cycle delay in tima write when overflows 0xFF -> 0x00
	reload_just_occured:         bool, // for reload cycle delay
	container:                   ^system.Container,
}

TimerCounter :: enum u8 {
	IC,
	Div,
	Tac,
	Tima,
	Tma,
}

ClockFrequencies :: enum u32 {
	Zero  = u32(4_096),
	One   = u32(262_144),
	Two   = u32(65_536),
	Three = u32(16_384),
}

init_timer :: proc(container: ^system.Container) -> ^Timer {
	t, err := new(Timer)
	if err != nil {
		panic("timer init failed")
	}

	t.container = container
	container.timer = t

	return t
}

deinit_timer :: proc(t: ^Timer) {
	free(t)

}

read_timer :: proc(t: ^Timer, addr: u16) -> u8 {
	switch addr {
	case 0xFF_04:
		// DIV; any writes resets it
		return get_div(t)
	case 0xFF_05:
		// TIMA
		return t.tima
	case 0xFF_06:
		// TMA
		return t.tma
	case 0xFF_07:
		// TAC
		return t.tac | 0xF8
	case:
		panic("unknown address range")
	}
}

write_timer :: proc(t: ^Timer, addr: u16, v: u8) {
	switch addr {
	case 0xFF_04:
		// DIV; any writes resets it
		reset_div_ic(t)
	case 0xFF_05:
		// TIMA
		set_tima(t, v)
	case 0xFF_06:
		// TMA
		set_tma(t, v)
	case 0xFF_07:
		// TAC
		set_tac(t, v)
	case:
		panic("unknown address range")
	}
}

/*
	Params:
		- elapsed: u32 -- T-Cycles elapsed
*/
step_timer :: proc(t: ^Timer, elapsed: u32) {
	remaining := elapsed
	t.reload_just_occured = false
	for remaining > 0 {
		remaining -= 4

		// 1. Process any pending overflow reload from the previous M-cycle
		if t.tima_overflow_delay_enabled {
			t.tima_overflow_delay_enabled = false
			t.tima = t.tma
			signal := get_signalbus(t.container)
			set_flag_signal(signal, SIFlags.Timer)
			t.reload_just_occured = true
		}

		// 2. Step the system counter by 4 T-cycles (1 M-cycle)
		old_signal := get_timer_signal(t)
		t.ic += 4
		new_signal := get_timer_signal(t)

		// 3. Check for a falling-edge clock transition to increment TIMA
		if old_signal && !new_signal {
			incr_tima(t)
		}
	}

}

get_timer_signal :: proc(t: ^Timer) -> bool {
	// if timer is disable, always false
	if !is_tac_enabled(t) do return false

	// Select bit of ic based on TAC frequency (bits 0..1)
	bit_idx: u8
	switch t.tac & 0x03 {
	case 0:
		bit_idx = 9 // 4KHz
	case 1:
		bit_idx = 3 // 262KHz
	case 2:
		bit_idx = 5 // 65KHz
	case 3:
		bit_idx = 7 // 16KHz
	}

	return ((t.ic >> bit_idx) & 1) == 1
}

get_div :: proc(t: ^Timer) -> u8 {
	// top 8 bits of the counter
	return u8(t.ic >> 8)
}

reset_div_ic :: proc(t: ^Timer) {
	// ANY write to this register (regardless of the value written) resets DIV to 0x00.
	// - Resets the CPU’s underlying 16-bit internal system counter to $0x0000$
	// - Can trigger an accidental TIMA increment (or "falling edge glitch") if
	//		the bit controlling the current TIMA clock frequency transitions from 1 to 0 upon reset
	//
	// Note: div and ic are always reset at the same time

	old := get_timer_signal(t)

	t.ic = 0

	new_sig := get_timer_signal(t)

	if old && !new_sig {
		incr_tima(t)
	}
}

incr_tima :: proc(t: ^Timer) {
	if t.tima == u8(0xFF) {
		// enable M-Cycle wait before update
		// reload from tma

		// On real hardware, during the 1 M-cycle delay state between an overflow and a TMA reload, reading TIMA ($FF05) must return 0x00
		t.tima = 0x00
		t.tima_overflow_delay_enabled = true
		return
	} else {
		t.tima += 1
	}
}

is_tac_enabled :: proc(t: ^Timer) -> bool {
	return ((t.tac >> 2) & 1) == 1
}

set_tac :: proc(t: ^Timer, v: u8) {
	old := get_timer_signal(t)
	t.tac = v
	new_sig := get_timer_signal(t)

	if old && !new_sig {
		incr_tima(t)
	}
}

get_selected_clock :: proc(t: ^Timer) -> u32 {
	if !is_tac_enabled(t) do return 0

	sel := u8(t.tac & 0x03)
	return u32(ClockFrequencies(sel))
}

get_tma :: proc(t: ^Timer) -> u8 {
	return t.tma
}

set_tma :: proc(t: ^Timer, v: u8) {
	t.tma = v
	if t.reload_just_occured {
		t.tima = v
	}
}

set_tima :: proc(t: ^Timer, v: u8) {
	if t.reload_just_occured do return
	t.tima = v

	if t.tima_overflow_delay_enabled {
		// new cpu write during overflow delay cycle;
		// cancel the reload; set the new value as tima
		t.tima_overflow_delay_enabled = false

	}
}
