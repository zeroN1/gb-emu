package main

import C "cpu"
import M "memory"
import T "timer"
/*
	An application wrapper that encapsulates the entire
	gameboy handheld and its component parts
*/
GB :: struct {
	cpu:   ^C.Cpu,
	r8:    ^M.Registers8,
	r16:   ^M.Registers16,
	mmu:   ^M.Mmu,
	timer: ^T.Timer,
	iflag: u8, // interupt flag
	// TODO: add apu, ppu and other components
}

/*
	Bits: [ 	7 6 5 	| 		4 		| 		3 		| 		2 		| 		1		 | 		0 		]
				unused	|		joypad	|		serial	|		timer	|		Lcd Stat |		VBlank		
*/
IFlags :: enum u8 {
	VBlank = 0,
	LcdStat,
	Timer,
	Serial,
	Joypad,
}

IFlag :: struct {
	vblank:  bool,
	lcdstat: bool,
	timer:   bool,
	serial:  bool,
	joypad:  bool,
}

init_gb :: proc() -> ^GB {
	g, err := new(GB)
	g.r8 = new(M.Registers8)
	g.r16 = new(M.Registers16)
	g.mmu = new(M.Mmu)
	g.timer = new(T.Timer)

	g.cpu = new(C.Cpu)
	g.cpu.r = g.r8
	g.cpu.r16 = g.r16
	g.cpu.mmu = g.mmu
	g.mmu.timer = g.timer

	return g
}

get_iflags :: proc(g: ^GB, f: ^IFlag) {
	f.vblank = g.iflag & 1 == 1
	f.lcdstat = ((g.iflag >> IFlags.LcdStat) & 1) == 1
	f.timer = ((g.iflag >> IFlags.Timer) & 1) == 1
	f.serial = ((g.iflag >> IFlags.Serial) & 1) == 1
	f.joypad = ((g.iflag >> IFlags.Joypad) & 1) == 1
}

set_iflag :: proc(g: ^GB, flag: IFlags) {
	g.iflag = g.iflag | (1 << flag)
}

is_iflag_set :: proc(g: ^GB, flag: IFlags) -> bool {
	return ((g.iflag >> flag) & 1) == 1
}

deinit_gb :: proc(g: ^GB) {
	defer free(g)

	M.deinit_mmu(g.mmu)
	C.deinit_cpu(g.cpu)
	T.deinit_timer(g.timer)
}
