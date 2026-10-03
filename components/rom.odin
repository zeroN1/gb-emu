package components

import "core:log"
/*
	An abstraction for managing I/O to boot and game ROMs
*/

import Sys "../system"
import "core:mem"

MAX_ROM_SIZE :: 1024 * 1024 * 2 // 2MB

Rom :: struct {
	boot_rom:  [256]u8, // always fixed size; for dmg_boot.bin
	game_rom:  [MAX_ROM_SIZE]u8, // this can vary based on games from 512KB all the way upto 8MB
	container: ^Sys.Container,
}

init_rom :: proc(cont: ^Sys.Container) -> ^Rom {
	r, err := new(Rom)
	if err != nil {
		panic("rom init failed")
	}

	r.container = cont
	cont.rom = r

	return r
}

deinit_rom :: proc(r: ^Rom) {
	free(r)
}

read_rom :: proc(r: ^Rom, addr: u16) -> u8 {
	mmu := get_mmu(r.container)
	mbc := get_mbc(r.container)
	switch addr {
	case 0x00_00 ..= 0x00_FF:
		if !mmu.boot_rom_disabled do return r.boot_rom[addr]
		return r.game_rom[addr]
	case 0x01_00 ..= 0x3F_FF:
		// bank 0
		return r.game_rom[addr]

	case 0xA0_00 ..= 0xBF_FF:
		return read_mbc(mbc, addr)
	case 0x40_00 ..= 0x7F_FF:
		// swappable banks
		bank := mbc.selected_rom_bank
		if (mbc.variant != MbcVariant.Mbc5) && (bank == 0) do bank = 1
		if mbc.total_rom_banks > 0 do bank &= u16(mbc.total_rom_banks - 1)
		offset := (u32(bank) * 16384) + (u32(addr) - 0x40_00)
		return r.game_rom[offset]
	case:
		// silently ignore
		log.warn("rom memory access out of range; ignored")
		return u8(0xFF) // dummy value?
	}
}

write_rom :: proc(r: ^Rom, addr: u16, v: u8) {
	if addr < 0x00_00 || addr > 0x7F_FF do panic("unknown memory address")
	mbc := get_mbc(r.container)
	write_mbc(mbc, addr, v) // delegate to MBC which manages ROM states
}

load_game_rom_to_memory :: proc(r: ^Rom, src: []u8, size: int) {
	mem.copy(raw_data(r.game_rom[:]), raw_data(src[:]), size)
}

load_boot_rom_to_memory :: proc(r: ^Rom, src: []u8) {
	mem.copy(raw_data(r.boot_rom[:]), raw_data(src[:]), 256)
}
