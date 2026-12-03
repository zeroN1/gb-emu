package components

/*
	For handling Game ROMs and loading them on to memory
	Cartridge will delegate read/write and use MMU.rom to
	load the Game ROM and Boot Rom
*/
// TODO: fix the loading by delegating to ROM

import Sys "../system"
import "core:fmt"
import "core:log"
import "core:math"
import "core:mem"
import "core:os"

BOOT_ROM :: "dmg_boot.bin"
GAME_ROM :: "Tetris-World-Rev-1.gb"
GAME_ROM_SIZE :: 1024 * 32 // 32KB

GameRomInfo :: struct {
	title:     string,
	mbc_type:  u8,
	game_size: u32,
}

Cartridge :: struct {
	container: ^Sys.Container,
}

init_cartridge :: proc(cont: ^Sys.Container) -> ^Cartridge {
	c, err := new(Cartridge)
	if err != nil {
		panic("cartridge init failed")
	}

	c.container = cont
	cont.cartridge = c

	return c
}

deinit_cartridge :: proc(c: ^Cartridge) {
	free(c)
}

load_boot_rom :: proc(c: ^Cartridge) -> bool {
	mmu := get_mmu(c.container)
	wd, wd_err := os.get_working_directory(context.allocator)
	if wd_err != nil {
		log.error("could not get working directory")
		return false
	}
	rom_path, path_alloc_err := os.join_path([]string{wd, "roms", BOOT_ROM}, context.allocator)
	if path_alloc_err != nil {
		log.error("could not allocate boot rom path")
		return false
	}

	rom_abs_path, abs_path_err := os.get_absolute_path(rom_path, context.allocator)
	if abs_path_err != nil {
		log.errorf("error getting absoulte path to rom: %v\n", abs_path_err)
		return false
	}

	buff: [256]u8
	file, file_err := os.open(rom_abs_path, os.O_RDONLY)
	if file_err != nil {
		panic("could not open boot rom file")
	}
	defer {
		mem.delete_string(rom_path, context.allocator)
		mem.delete_string(rom_abs_path, context.allocator)
		mem.delete_string(wd, context.allocator)
		os.close(file)
	}

	bytes_read, read_err := os.read(file, buff[:])
	if read_err != nil {
		log.error("could not read boot rom file")
		return false
	}

	if bytes_read != 256 {
		log.error("corrupted boot rom file")
		return false
	}

	rom := get_rom(c.container)
	load_boot_rom_to_memory(rom, buff[:])

	log.debug("loaded boot rom to memory")

	return true
}

load_game_rom_from_disk :: proc(c: ^Cartridge) -> bool {
	wd, wd_err := os.get_working_directory(context.allocator)
	if wd_err != nil {
		log.errorf("could not get working directory: %v\n", wd_err)
		return false
	}
	rom_path, path_alloc_err := os.join_path([]string{wd, "roms", GAME_ROM}, context.allocator)
	if path_alloc_err != nil {
		log.error("could not get working directory")
		return false
	}

	rom_abs_path, abs_path_err := os.get_absolute_path(rom_path, context.allocator)
	if abs_path_err != nil {
		log.errorf("could not get absolute path to rom: %v\n", abs_path_err)
		return false
	}

	file, file_err := os.open(rom_abs_path, {.Read})
	if file_err != nil {
		log.errorf("could not open file: %v\n", file_err)
		return false
	}
	defer {
		mem.delete_string(wd, context.allocator)
		mem.delete_string(rom_path, context.allocator)
		mem.delete_string(rom_abs_path, context.allocator)
		os.close(file)
	}

	buff: [GAME_ROM_SIZE]u8
	bytes_read, read_err := os.read(file, buff[:])
	if read_err != nil {
		log.errorf("error while opening game ROM file: %v\n", read_err)
		return false
	}

	if !is_valid_game_rom(c, buff[:]) {
		log.error("invalid or corrupted game rom file")
		return false
	}

	mbc := get_mbc(c.container)
	setup_mbc_from_cart_header(mbc, buff[:])

	rom := get_rom(c.container)
	load_game_rom_to_memory(rom, buff[:], bytes_read)

	log.debug("loaded game rom to memory")

	return true
}

extract_rom_info :: proc(c: ^Cartridge, loaded_rom: []u8) -> ^GameRomInfo {

	title := string(loaded_rom[u16(0x01_34):u16(0x01_43)])
	mbc_type := loaded_rom[u16(0x01_47)]
	value := loaded_rom[u16(0x01_48)]
	total_rom_banks := u16(math.pow(f32(2), f32(value + 1)))
	game_rom_size := (1024 * 16) * u32(total_rom_banks) // 16 KB per bank
	info, err := new(GameRomInfo)
	if err != nil {
		panic("error allocating memory for RomInfo")
	}

	info.game_size = game_rom_size
	info.mbc_type = mbc_type
	info.title = title

	return info
}

is_valid_game_rom :: proc(c: ^Cartridge, loaded_rom: []u8) -> bool {
	rom := get_rom(c.container)

	// 1. match the 48 bytes Nintendo logo in boot rom with game rom
	i, j := u8(0xA8), u16(0x01_04) // starting position for logo on boot and game rom resp.
	for i <= u8(0xD7) && j <= u16(0x01_33) {
		if rom.boot_rom[i] != loaded_rom[j] {

			return false
		}
		i += 1
		j += 1
	}

	// 2. do the crc check
	sum := u8(0)
	j = u16(0x01_34)
	for j <= u16(0x_01_4C) {
		// underflow is expected
		sum = sum - loaded_rom[j] - 1
		j += 1
	}
	checksum_byte := loaded_rom[u16(0x01_4D)]
	if sum != checksum_byte {
		fmt.printf("failed to match checksum. sum = %d == checksum = %d\n", sum, checksum_byte)
		return false
	}

	// TODO: add optional global checksum check; not done in real hardware but maybe useful for debugging
	return true
}
