package components

import "../system"

SignalBus :: struct {
	/*
		Follows the same flag bitmask as iflag in GB

		Bits: [ 	7 6 5 	| 		4 		| 		3 		| 		2 		| 		1		 | 		0 		]
					unused	|		joypad	|		serial	|		timer	|		Lcd Stat |		VBlank		
	*/
	flag:      u8,
	ie:        u8,
	cflags:    bit_set[SCFlags],
	container: ^system.Container,
}

// same as IFlags and duplicates IFlags
SIFlags :: enum u8 {
	VBlank,
	LcdStat,
	Timer,
	Serial,
	Joypad,
}

// used to signal between components for bi-directional messaging
// these are cases that are not covered by interupt flags
SCFlags :: enum u8 {
	SerialWrite,
}

init_signalbus :: proc(container: ^system.Container) -> ^SignalBus {
	s, err := new(SignalBus)
	if err != nil {
		panic("failed signal bus init")
	}

	s.container = container
	container.signal = s

	return s
}

step_signal :: proc(s: ^SignalBus) -> u32 {
	return u32(0)
}

deinit_signalbus :: proc(s: ^SignalBus) {
	free(s)
}

set_flag_signal :: proc(s: ^SignalBus, flag: SIFlags) {
	s.flag = s.flag | (1 << u8(flag))
}

unset_flag_signal :: proc(s: ^SignalBus, flag: SIFlags) {
	s.flag = s.flag & ~u8(1 << u8(flag))
}

is_flag_set_signal :: proc(s: ^SignalBus, flag: SIFlags) -> bool {
	return ((s.flag >> u8(flag)) & 1) == 1
}

read_signalbus :: proc(s: ^SignalBus, addr: u16) -> u8 {
	if addr == 0xFF_0F {
		return 0xE0 | (s.flag & 0x1F)
	}
	return 0xE0 | (s.ie & 0x1F)
}

write_signalbus :: proc(s: ^SignalBus, addr: u16, v: u8) {
	if addr == 0xFF_0F {
		new_flags := v & 0x1F // keep the lower 5 bits
		s.flag = new_flags
	} else {
		new_flags := v & 0x1F // keep the lower 5 bits
		s.ie = new_flags
	}

}

get_flags_signal :: proc(s: ^SignalBus) -> bit_set[SIFlags] {
	set: bit_set[SIFlags]
	if is_flag_set_signal(s, SIFlags.VBlank) {
		set += {.VBlank}
	}
	if is_flag_set_signal(s, SIFlags.LcdStat) {
		set += {.LcdStat}
	}
	if is_flag_set_signal(s, SIFlags.Timer) {
		set += {.Timer}
	}
	if is_flag_set_signal(s, SIFlags.Serial) {
		set += {.Serial}
	}
	if is_flag_set_signal(s, SIFlags.Joypad) {
		set += {.Joypad}
	}

	return set
}
