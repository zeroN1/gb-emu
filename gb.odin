package main

import C "cpu"
import M "memory"
import S "signal"
import T "timer"

/*
	An application wrapper that encapsulates the entire
	gameboy handheld and its component parts
*/
GB :: struct {
	cpu:    ^C.Cpu,
	mmu:    ^M.Mmu,
	timer:  ^T.Timer,
	iflag:  u8, // interupt flag
	signal: ^S.SignalBus,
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
	g.mmu = M.init_mmu()
	g.timer = T.init_timer()
	g.signal = S.init_signalbus()
	g.cpu = C.init_cpu()

	g.mmu.signal = g.signal
	g.timer.signal = g.signal
	g.cpu.signal = g.signal

	return g
}

get_iflags :: proc(g: ^GB, f: ^IFlag) {
	f.vblank = g.iflag & 1 == 1
	f.lcdstat = ((g.iflag >> u8(IFlags.LcdStat)) & 1) == 1
	f.timer = ((g.iflag >> u8(IFlags.Timer)) & 1) == 1
	f.serial = ((g.iflag >> u8(IFlags.Serial)) & 1) == 1
	f.joypad = ((g.iflag >> u8(IFlags.Joypad)) & 1) == 1
}

set_iflag :: proc(g: ^GB, flag: IFlags) {
	g.iflag = g.iflag | (1 << u8(flag))
}

is_iflag_set :: proc(g: ^GB, flag: IFlags) -> bool {
	return ((g.iflag >> u8(flag)) & 1) == 1
}

deinit_gb :: proc(g: ^GB) {
	defer free(g)

	S.deinit_signalbus(g.signal)
	M.deinit_mmu(g.mmu)
	C.deinit_cpu(g.cpu)
	T.deinit_timer(g.timer)
}

step_gb :: proc(g: ^GB) {
	// calls the step function for each component like CPU, MMU, APU, PPU, etc.,.
	// the order of execution is crucial and specific to GB
	// track the M-cycles of each step for SerialTransfer and Timer interfaces
	// that depend on M-cycle based counters
	// ideally, return an Error Union or nil from this outermost/master step proc
	// to decide on whether to stop the emulation loop or continue
}
