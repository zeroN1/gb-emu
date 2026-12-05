package main

import Ad "./adapters"
import Comp "./components"
import "./system"

GbStepError :: enum {
	GraphicsAdapterError,
	CartridgeNotLoaded,
	InvalidOpcode,
}

/*
	An application wrapper that encapsulates the entire
	gameboy handheld and its component parts
*/
GB :: struct {
	cpu:       ^Comp.Cpu,
	mmu:       ^Comp.Mmu,
	timer:     ^Comp.Timer,
	signal:    ^Comp.SignalBus,
	jpad:      ^Comp.Joypad,
	st:        ^Comp.SerialTransfer,
	mbc:       ^Comp.Mbc,
	cartridge: ^Comp.Cartridge,
	ppu:       ^Comp.Ppu,
	apu:       ^Comp.Apu,
	ticker:    ^Comp.Ticker,
	rom:       ^Comp.Rom,
	ga:        ^Ad.GraphicsAdapter,
	sa:        ^Ad.SoundAdapter,
	ja:        ^Ad.JoypadAdapter,
	container: ^system.Container,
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
	g.ppu = Comp.init_ppu(container)
	g.apu = Comp.init_apu(container)
	g.ticker = Comp.init_ticker(container)
	g.rom = Comp.init_rom(container)
	g.ga = Ad.init_graphics_adapter(g.ppu)
	g.sa = Ad.init_sound_adapter(g.apu)
	g.ja = Ad.init_joypad_adapter(g.jpad)

	g.container = container

	return g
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
	Comp.deinit_ppu(g.ppu)
	Comp.deinit_apu(g.apu)
	Comp.deinit_ticker(g.ticker)
	Comp.deinit_rom(g.rom)
	Ad.deinit_graphics_adapter(g.ga)
	Ad.deinit_sound_adapter(g.sa)
	Ad.deinit_joypad_adapter(g.ja)
}

step_gb :: proc(g: ^GB) -> (u32, Maybe(GbStepError)) {
	// calls the step function for each component like CPU, MMU, APU, PPU, etc.,.
	// the order of execution is crucial and specific to GB
	// track the M-cycles of each step for SerialTransfer and Timer interfaces
	// that depend on M-cycle based counters
	// ideally, return an Error Union or nil from this outermost/master step proc
	// to decide on whether to stop the emulation loop or continue

	// 1. step cpu
	steps := Comp.step_cpu(g.cpu)

	// 2. advance master ticker
	Comp.advance_ticker(g.ticker, steps)

	// 3. sync all components
	Comp.sync_comp_cycles(g.ticker, .Timer)
	Comp.sync_comp_cycles(g.ticker, .Ppu)
	Comp.sync_comp_cycles(g.ticker, .Apu)
	Comp.sync_comp_cycles(g.ticker, .SerialTransfer)

	// 4. check for vblank
	if Comp.is_flag_set_signal(g.signal, .VBlank) {
		// frame_buffer have new data for rendering
		Ad.present_frame(g.ga)

		// unset flag
		Comp.unset_flag_signal(g.signal, .VBlank)
	}

	return steps, nil
}
