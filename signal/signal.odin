package signal

SignalBus :: struct {
	/*
		Follows the same flag bitmask as iflag in GB

		Bits: [ 	7 6 5 	| 		4 		| 		3 		| 		2 		| 		1		 | 		0 		]
					unused	|		joypad	|		serial	|		timer	|		Lcd Stat |		VBlank		
	*/
	flag: u8,
}

// same as IFlags
SFlags :: enum u8 {
	VBlank = 0,
	LcdStat,
	Timer,
	Serial,
	Joypad,
}

init_signalbus :: proc() -> ^SignalBus {
	s, err := new(SignalBus)
	if err != nil {
		panic("failed signal bus init")
	}

	return s
}

deinit_signalbus :: proc(s: ^SignalBus) {
	free(s)
}

set_flag :: proc(s: ^SignalBus, flag: SFlags) {
	s.flag = s.flag | (1 << u8(flag))
}

is_flag_set :: proc(s: ^SignalBus, flag: SFlags) -> bool {
	return ((s.flag >> u8(flag)) & 1) == 1
}
