package components

/*
	For handling Game ROMs and loading them on to memory
	Cartridge will delegate read/write and use MMU.rom to
	load the Game ROM and Boot Rom
*/

import Sys "../system"
import "core:fmt"
import "core:log"
import "core:math"
import "core:mem"
import "core:os"

BOOT_ROM :: "dmg_boot.bin"
GAME_ROM :: "Tetris-World-Rev-1.gb"
GAME_ROM_SIZE :: 1024 * 32 // 32KB

RomInfo :: struct {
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

load_boot_rom :: proc(c: ^Cartridge) {
	mmu := get_mmu(c.container)
	wd, wd_err := os.get_working_directory(context.allocator)
	if wd_err != nil {
		panic("could not get working directory")
	}
	rom_path, path_alloc_err := os.join_path([]string{wd, "roms", BOOT_ROM}, context.allocator)
	if path_alloc_err != nil {
		panic("could not allocate boot rom path")
	}

	rom_abs_path, abs_path_err := os.get_absolute_path(rom_path, context.allocator)
	if abs_path_err != nil {
		fmt.eprint(abs_path_err)
		panic("could not get absolute path to rom")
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
		panic("could not read boot rom file")
	}

	if bytes_read != 256 {
		panic("corrupted boot rom file")
	}

	// copy to memory
	mem.copy(raw_data(mmu.boot_rom[:]), raw_data(buff[:]), bytes_read)
}

load_game_rom :: proc(c: ^Cartridge) {
	mmu := get_mmu(c.container)
	wd, wd_err := os.get_working_directory(context.allocator)
	if wd_err != nil {
		panic("could not get working directory")
	}
	rom_path, path_alloc_err := os.join_path([]string{wd, "roms", GAME_ROM}, context.allocator)
	if path_alloc_err != nil {
		panic("could not allocate boot rom path")
	}

	rom_abs_path, abs_path_err := os.get_absolute_path(rom_path, context.allocator)
	if abs_path_err != nil {
		fmt.eprint(abs_path_err)
		panic("could not get absolute path to rom")
	}

	file, file_err := os.open(rom_abs_path, {.Read})
	if file_err != nil {
		panic("could not open file")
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
		fmt.eprintf("error while opening game ROM file: %v\n", read_err, true)
		panic("could not read game rom")
	}

	mem.copy(raw_data(mmu.game_rom[:]), raw_data(buff[:]), bytes_read)

	if is_valid_game_rom(c) {
		fmt.printfln("logo check worked")
	} else {
		fmt.println("logo check failed")
	}

	extract_rom_info(c)
}

extract_rom_info :: proc(c: ^Cartridge) -> ^RomInfo {
	mmu := get_mmu(c.container)
	title := string(mmu.game_rom[u16(0x01_34):u16(0x01_43)])
	mbc_type := mmu.game_rom[u16(0x01_47)]
	value := mmu.game_rom[u16(0x01_48)]
	total_rom_banks := u16(math.pow(f32(2), f32(value + 1)))
	game_rom_size := (1024 * 16) * u32(total_rom_banks) // 16 KB per bank
	info, err := new(RomInfo)
	if err != nil {
		panic("error allocating memory for RomInfo")
	}

	info.game_size = game_rom_size
	info.mbc_type = mbc_type
	info.title = title

	return info
}

is_valid_game_rom :: proc(c: ^Cartridge) -> bool {
	mmu := get_mmu(c.container)

	// 1. match the 48 bytes Nintendo logo in boot rom with game rom
	i, j := u8(0xA8), u16(0x01_04) // starting position for logo on boot and game rom resp.
	for i <= u8(0xD7) && j <= u16(0x01_33) {
		if mmu.boot_rom[i] != mmu.game_rom[j] {
			fmt.printf(
				"failed to match bytes at boot_rom[%X] = %X with game_rom[%X] = %X\n",
				i,
				mmu.boot_rom[i],
				j,
				mmu.game_rom[j],
			)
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
		sum = sum - mmu.game_rom[j] - 1
		j += 1
	}
	checksum_byte := mmu.game_rom[u16(0x01_4D)]
	if sum != checksum_byte {
		fmt.printf("failed to match checksum. sum = %d == checksum = %d\n", sum, checksum_byte)
		return false
	}

	// TODO: add optional global checksum check; not done in real hardware but maybe useful for debugging

	return true
}
