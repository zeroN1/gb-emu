package components

import "../system"

get_cpu :: proc(c: ^system.Container) -> ^Cpu {
	return cast(^Cpu)c.cpu
}

get_mmu :: proc(c: ^system.Container) -> ^Mmu {
	return cast(^Mmu)c.mmu
}

get_timer :: proc(c: ^system.Container) -> ^Timer {
	return cast(^Timer)c.timer
}

get_signalbus :: proc(c: ^system.Container) -> ^SignalBus {
	return cast(^SignalBus)c.signal
}

get_serialtransfer :: proc(c: ^system.Container) -> ^SerialTransfer {
	return cast(^SerialTransfer)c.st
}

get_joypad :: proc(c: ^system.Container) -> ^Joypad {
	return cast(^Joypad)c.jpad
}

get_apu :: proc(c: ^system.Container) -> ^Apu {
	return cast(^Apu)c.apu
}

get_ticker :: proc(c: ^system.Container) -> ^Ticker {
	return cast(^Ticker)c.ticker
}

get_mbc :: proc(c: ^system.Container) -> ^Mbc {
	return cast(^Mbc)c.mbc
}

get_cartridge :: proc(c: ^system.Container) -> ^Cartridge {
	return cast(^Cartridge)c.cartridge
}

get_ppu :: proc(c: ^system.Container) -> ^Ppu {
	return cast(^Ppu)c.ppu
}

get_rom :: proc(c: ^system.Container) -> ^Rom {
	return cast(^Rom)c.rom
}

SIF_FLAGS_LIST :: [5]SIFlags{.VBlank, .LcdStat, .Timer, .Serial, .Joypad}
IEH_VECTOR :: [5]u16{0x00_40, 0x00_48, 0x00_50, 0x00_58, 0x00_60}
