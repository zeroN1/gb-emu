package main

import Comp "./components"
import "./system"

/*
	An application wrapper that encapsulates the entire
	gameboy handheld and its component parts
*/
GB :: struct {
	iflag:     u8, // interupt flag
	cpu:       ^Comp.Cpu,
	mmu:       ^Comp.Mmu,
	timer:     ^Comp.Timer,
	signal:    ^Comp.SignalBus,
	jpad:      ^Comp.Joypad,
	st:        ^Comp.SerialTransfer,
	mbc:       ^Comp.Mbc,
	cartridge: ^Comp.Cartridge,
	container: ^system.Container,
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
	if err != nil {
		panic("gb init failed")
	}
	container, cerr := new(system.Container)
	if cerr != nil {
		panic("container init failed")
	}

	g.mmu = Comp.init_mmu(container)
	g.timer = Comp.init_timer(container)
	g.signal = Comp.init_signalbus(container)
	g.jpad = Comp.init_joypad(container)
	g.cpu = Comp.init_cpu(container)
	g.st = Comp.init_serialtransfer(container)
	g.mbc = Comp.init_mbc(container)
	g.cartridge = Comp.init_cartridge(container)

	g.container = container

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
	defer {
		free(g.container)
		free(g)
	}

	Comp.deinit_signalbus(g.signal)
	Comp.deinit_mmu(g.mmu)
	Comp.deinit_joypad(g.jpad)
	Comp.deinit_serialtransfer(g.st)
	Comp.deinit_cpu(g.cpu)
	Comp.deinit_timer(g.timer)
	Comp.deinit_mbc(g.mbc)
	Comp.deinit_cartridge(g.cartridge)
}

step_gb :: proc(g: ^GB) {
	// calls the step function for each component like CPU, MMU, APU, PPU, etc.,.
	// the order of execution is crucial and specific to GB
	// track the M-cycles of each step for SerialTransfer and Timer interfaces
	// that depend on M-cycle based counters
	// ideally, return an Error Union or nil from this outermost/master step proc
	// to decide on whether to stop the emulation loop or continue
}
