package components_test

import Comp "../../components"
import Sys "../../system"
import "core:log"
import "core:slice"
import "core:sys/posix"
import T "core:testing"

setup_rom_test :: proc(t: ^T.T) -> (^Sys.Container, ^Comp.Rom) {
	cont, cont_err := new(Sys.Container)
	if cont_err != nil {
		T.fail_now(t, "container init failed")
	}
	rom := Comp.init_rom(cont)

	return cont, rom
}

teardown_rom_test :: proc(cont: ^Sys.Container, rom: ^Comp.Rom) {
	Comp.deinit_rom(rom)
	free(cont)
}

@(test)
test_rom_init_memory_management :: proc(t: ^T.T) {
	log.info("testing init and memory allocation at init for game and boot rom arrays")
	cont, rom := setup_rom_test(t)
	defer teardown_rom_test(cont, rom)

	T.expect(t, cont.rom == rom, "expected container to have reference to rom")
	T.expect(
		t,
		len(rom.boot_rom) == 256,
		"expected boot rom to have 256 bytes static memory allocated",
	)
	game_rom_sz := len(rom.game_rom)
	T.expectf(
		t,
		game_rom_sz == Comp.MAX_ROM_SIZE,
		"expected %d ROM bytes allocated, got %d",
		Comp.MAX_ROM_SIZE,
		game_rom_sz,
	)
}

@(test)
test_boot_game_rom_memory_copying :: proc(t: ^T.T) {
	log.info("testing boot and game ROMs memory copying")
	cont, rom := setup_rom_test(t)
	dummy_boot_rom := [256]byte{}
	dummy_game_rom := new([Comp.MAX_ROM_SIZE]byte)
	slice.fill(dummy_boot_rom[:], u8(0xAA))
	slice.fill(dummy_game_rom[:], u8(0xAB))
	defer {
		teardown_rom_test(cont, rom)
		free(dummy_game_rom)
	}

	Comp.load_boot_rom_to_memory(rom, dummy_boot_rom[:])
	Comp.load_game_rom_to_memory(rom, dummy_game_rom[:], Comp.MAX_ROM_SIZE)

	unmatched, filt_err := slice.filter(rom.boot_rom[:], proc(e: u8) -> bool {
		return e != u8(0xAA)
	})
	if filt_err != nil {
		T.fail_now(t, "filter alloc error")
	}

	total_mismatches := len(unmatched)
	T.expectf(
		t,
		total_mismatches == 0,
		"expected all 256 bytes to match 0xAA, got %d mismatches",
		total_mismatches,
	)

	unmatched, filt_err = slice.filter(rom.game_rom[:], proc(e: u8) -> bool {
			return e != u8(0xAB)
		})
	if filt_err != nil {
		T.fail_now(t, "filter alloc error")
	}

	total_mismatches = len(unmatched)
	T.expectf(
		t,
		total_mismatches == 0,
		"expected all %d bytes to match 0xAB, got %d mismatches",
		Comp.MAX_ROM_SIZE,
		total_mismatches,
	)
}

@(test)
test_boot_rom_overlay_active :: proc(t: ^T.T) {
	log.info(
		"testing if boot ROM is enabled, overlay causes all MMU routed reads to be from boot ROM",
	)
	cont, rom := setup_rom_test(t)
	mmu := Comp.init_mmu(cont)
	defer {
		Comp.deinit_mmu(mmu)
		teardown_rom_test(cont, rom)
	}

	addr := u16(0x00_04)
	mmu.boot_rom_disabled = false
	rom.boot_rom[addr] = 0x55
	rom.game_rom[addr] = 0xAA

	value := Comp.read_mmu(mmu, addr)
	T.expectf(
		t,
		value == 0x55,
		"expected 0x55 to be read from boot ROM address %X when overlay is active, got %X",
		addr,
		value,
	)
}

@(test)
test_boot_rom_overlay_inactive :: proc(t: ^T.T) {
	log.info("testing if boot ROM overlay is disabled, MMU routed reads are from game ROM")
	cont, rom := setup_rom_test(t)
	mmu := Comp.init_mmu(cont)
	defer {
		Comp.deinit_mmu(mmu)
		teardown_rom_test(cont, rom)
	}

	addr := u16(0x00_04)
	mmu.boot_rom_disabled = true
	rom.boot_rom[addr] = 0x55
	rom.game_rom[addr] = 0xAA

	value := Comp.read_mmu(mmu, addr)
	T.expectf(
		t,
		value == 0xAA,
		"expected 0xAA to be read from game ROM address %X when overlay is inactive, got %X",
		addr,
		value,
	)
}

@(test)
test_fixed_rom_bank0_read :: proc(t: ^T.T) {
	log.info("testing reads in $01_00 - $$F_FF, fixed ROM bank 0")
	cont, rom := setup_rom_test(t)
	mmu := Comp.init_mmu(cont)
	mbc := Comp.init_mbc(cont)
	defer {
		Comp.deinit_mmu(mmu)
		Comp.deinit_mbc(mbc)
		teardown_rom_test(cont, rom)
	}

	a_0100 := u16(0x01_00)
	a_3fff := u16(0x3F_FF)
	v_0100 := u8(0x12)
	v_3fff := u8(0x34)

	rom.game_rom[a_0100] = v_0100
	rom.game_rom[a_3fff] = v_3fff

	// 1. overlay enabled
	mmu.boot_rom_disabled = false
	post_v_0100 := Comp.read_rom(rom, a_0100)
	post_v_3fff := Comp.read_rom(rom, a_3fff)
	T.expectf(
		t,
		post_v_0100 == v_0100,
		"expected %X at address %X when overlay is enabled, got %X",
		v_0100,
		a_0100,
		post_v_0100,
	)
	T.expectf(
		t,
		post_v_3fff == v_3fff,
		"expected %X at address %X when overlay is enabled, got %X",
		v_3fff,
		a_3fff,
		post_v_3fff,
	)

	// 2. overlay disabled; no change/effect
	mmu.boot_rom_disabled = true
	post_v_0100 = Comp.read_rom(rom, a_0100)
	post_v_3fff = Comp.read_rom(rom, a_3fff)
	T.expectf(
		t,
		post_v_0100 == v_0100,
		"expected %X at address %X when overlay is disabled, got %X",
		v_0100,
		a_0100,
		post_v_0100,
	)
	T.expectf(
		t,
		post_v_3fff == v_3fff,
		"expected %X at address %X when overlay is disabled, got %X",
		v_3fff,
		a_3fff,
		post_v_3fff,
	)
}

@(test)
test_swappable_bank_read :: proc(t: ^T.T) {
	log.info("testing read from swappable ROM bank for non-mbc5 zero guard")
	cont, rom := setup_rom_test(t)
	mmu := Comp.init_mmu(cont)
	mbc := Comp.init_mbc(cont)
	defer {
		Comp.deinit_mmu(mmu)
		Comp.deinit_mbc(mbc)
		teardown_rom_test(cont, rom)
	}

	// 1. Configure MBC1 with 128 banks (mask = 127 / 0x7F)
	Comp.set_mbc_variant(mbc, 0x01) // Mbc1
	mbc.total_rom_banks = 128

	// 2. Write 0x00 to $2000 -> zero-guard maps lower 5 bits to 0x01
	Comp.write_rom(rom, 0x2000, 0x00)

	// 3. Write 0x02 to $4000 in Mode 0 -> sets bits 5-6 (0x02 << 5 = 0x40)
	Comp.write_rom(rom, 0x4000, 0x02)

	// 4. Assert full remapped bank is 0x41 (0x40 | 0x01)
	T.expectf(
		t,
		mbc.selected_rom_bank == 0x41,
		"expected selected rom bank to be 0x41, got 0x%X",
		mbc.selected_rom_bank,
	)
}

@(test)
test_swappable_bank_boundray_reads :: proc(t: ^T.T) {
	log.info("testing swappable bank reads around boundaries of memory region $40_00 - $7F_FF")
	cont, rom := setup_rom_test(t)
	mmu := Comp.init_mmu(cont)
	mbc := Comp.init_mbc(cont)
	defer {
		Comp.deinit_mbc(mbc)
		Comp.deinit_mmu(mmu)
		teardown_rom_test(cont, rom)
	}

	Comp.set_mbc_variant(mbc, 0x01)
	mbc.total_rom_banks = 16
	mbc.selected_rom_bank = 2
	v_start := u8(0x02)
	v_end := u8(0x89)
	a_start := u16(32_768)
	a_end := u16(49_151)
	rom.game_rom[a_start] = v_start
	rom.game_rom[a_end] = v_end

	T.expectf(
		t,
		rom.game_rom[a_start] == v_start,
		"pre: expected %X in addr %X in game ROM, got %X",
		v_start,
		a_start,
		rom.game_rom[a_start],
	)
	T.expectf(
		t,
		rom.game_rom[a_end] == v_end,
		"pre: expected %X in addr %X in game ROM, got %X",
		v_end,
		a_end,
		rom.game_rom[a_end],
	)

	post_start_v := Comp.read_rom(rom, u16(0x40_00))
	post_end_v := Comp.read_rom(rom, u16(0x7F_FF))
	T.expectf(
		t,
		mbc.selected_rom_bank == 2,
		"post: expected mbc.selected_rom_bank to remain at 2, got %X",
		mbc.selected_rom_bank,
	)
	T.expectf(
		t,
		post_start_v == v_start,
		"post: expected %X at ROM address 0x40_00, got %X",
		v_start,
		post_start_v,
	)
	T.expectf(
		t,
		post_end_v == v_end,
		"post: expected %X at ROM address 0x40_00, got %X",
		v_end,
		post_end_v,
	)
}

@(test)
test_mbc5_swappable_bank0_access :: proc(t: ^T.T) {
	log.info("testing mbc5 swappable bank 0 access in memory region $40_00 - $7F_FF")
	cont, rom := setup_rom_test(t)
	mmu := Comp.init_mmu(cont)
	mbc := Comp.init_mbc(cont)
	defer {
		Comp.deinit_mmu(mmu)
		Comp.deinit_mbc(mbc)
		teardown_rom_test(cont, rom)
	}

	Comp.set_mbc_variant(mbc, 0x19)
	mbc.total_rom_banks = 16
	mbc.selected_rom_bank = 0
	rom.game_rom[0] = 0x77
	rom.game_rom[16_384] = 0xBB

	T.expectf(t, mbc.variant == .Mbc5, "pre: expected mbc variant to be Mbc5, got %v", mbc.variant)
	T.expectf(
		t,
		mbc.selected_rom_bank == 0,
		"pre: expected selected rom bank to be 0, got %d",
		mbc.selected_rom_bank,
	)

	v := Comp.read_rom(rom, 0x40_00)
	T.expectf(
		t,
		v == 0x77,
		"post: expected 0x77 to be read since mbc5 allows writing to bank 0, got %X",
		v,
	)
}

@(test)
test_bank_masking_cap_limit :: proc(t: ^T.T) {
	log.info("testing bank masking for non-power-of-2 capacity limit (odd)")
	cont, rom := setup_rom_test(t)
	mmu := Comp.init_mmu(cont)
	mbc := Comp.init_mbc(cont)
	defer {
		Comp.deinit_mmu(mmu)
		Comp.deinit_mbc(mbc)
		teardown_rom_test(cont, rom)
	}

	Comp.set_mbc_variant(mbc, 0x01)
	mbc.total_rom_banks = 16
	mbc.selected_rom_bank = 18
	rom.game_rom[32_768] = 0x33

	v := Comp.read_rom(rom, 0x40_00)
	T.expectf(t, v == 0x33, "expected 0x33 from address $40_00, got %X", v)
	T.expectf(
		t,
		mbc.selected_rom_bank == 18,
		"expected selected rom bank to be 18, got %X",
		mbc.selected_rom_bank,
	)
}

@(test)
test_ext_ram_read_delegation :: proc(t: ^T.T) {
	log.info("testing if read to memory region $A0_00 - $BF_00 delegates to external mbc ram")
	cont, rom := setup_rom_test(t)
	mmu := Comp.init_mmu(cont)
	mbc := Comp.init_mbc(cont)
	defer {
		Comp.deinit_mmu(mmu)
		Comp.deinit_mbc(mbc)
		teardown_rom_test(cont, rom)
	}

	Comp.set_mbc_variant(mbc, 0x02)
	mbc.sram[0] = 0x42
	mbc.ram_enabled = true
	T.expect(t, mbc.cart_ram_enabled == true, "expected cart ram to be enabled on MBC")

	v := Comp.read_rom(rom, 0xA0_00)
	T.expectf(t, v == 0x42, "post: expected 0x42 to be read from sram, got %X", v)
}

@(test)
test_out_of_range :: proc(t: ^T.T) {
	log.info("testing to see out of range memory read from rom is ignored with a warning")
	cont, rom := setup_rom_test(t)
	mmu := Comp.init_mmu(cont)
	mbc := Comp.init_mbc(cont)
	defer {
		Comp.deinit_mmu(mmu)
		Comp.deinit_mbc(mbc)
		teardown_rom_test(cont, rom)
	}

	expected := u8(0xFF)
	vram_read := Comp.read_rom(rom, 0x80_00)
	wram_read := Comp.read_rom(rom, 0xC0_00)
	ie_read := Comp.read_rom(rom, 0xFF_FF)

	T.expectf(
		t,
		vram_read == expected,
		"post: expected 0xFF from VRAM region out of range read at address 0x80_00, got %X",
		vram_read,
	)
	T.expectf(
		t,
		wram_read == expected,
		"post: expected 0xFF from WRAM region out of range read at address 0xC0_00, got %X",
		wram_read,
	)
	T.expectf(
		t,
		ie_read == expected,
		"post: expected 0xFF from IE region out of range read at address 0xFF_FF, got %X",
		ie_read,
	)
}

@(test)
test_write_delegation_to_mbc :: proc(t: ^T.T) {
	log.info("testing write delegation to MBC ")
	cont, rom := setup_rom_test(t)
	mbc := Comp.init_mbc(cont)
	mmu := Comp.init_mmu(cont)
	defer {
		Comp.deinit_mbc(mbc)
		Comp.deinit_mmu(mmu)
		teardown_rom_test(cont, rom)
	}

	Comp.set_mbc_variant(mbc, 0x01)
	mbc.ram_enabled = false
	for i in 0x00_00 ..= 0x00_04 {
		rom.game_rom[i] = 0xCC
	}

	T.expect(t, mbc.ram_enabled == false, "pre: expected mbc.ram_enabled to be false")
	Comp.write_rom(rom, 0x00_00, 0x0A)
	T.expect(t, mbc.ram_enabled == true, "post: expected 0x0A write to 0x00_00 enable RAM")
	got := rom.game_rom[0x00_00]
	T.expectf(
		t,
		got == 0xCC,
		"post: expected 0xCC at 0x00_00; write_rom to delegate to MBC for 0x00_00 address I/O; got %v",
		got,
	)
}

@(test)
test_write_to_out_of_bounds_addr :: proc(t: ^T.T) {
	log.info("testing write to out of bounds memory address")
	cont, rom := setup_rom_test(t)

	// this is required for this test since it panics
	// and defer will not cleanup
	T.cleanup(t, proc(c_ptr: rawptr) {
			c := (^Sys.Container)(c_ptr)
			teardown_rom_test(c, (^Comp.Rom)(c.rom))
		}, cont)

	// catch illegal instruction signal
	T.expect_signal(t, posix.SIGILL)
	addr := u16(0x80_00) // out of bounds since last address space is $7F_FF
	Comp.write_rom(rom, addr, 0x12)
}

@(test)
test_partial_overlap_read_transition :: proc(t: ^T.T) {
	log.info("testing partial overlap of memory and read behavior during transition")
	cont, rom := setup_rom_test(t)
	mbc := Comp.init_mbc(cont)
	mmu := Comp.init_mmu(cont)
	defer {
		Comp.deinit_mbc(mbc)
		Comp.deinit_mmu(mmu)
		teardown_rom_test(cont, rom)
	}

	mmu.boot_rom_disabled = false
	rom.boot_rom[0xFF] = 0x11
	rom.game_rom[0xFF] = 0x12
	rom.game_rom[0x01_00] = 0x13

	v_ff := Comp.read_rom(rom, 0xFF)
	v_1000 := Comp.read_rom(rom, 0x01_00)

	T.expectf(t, v_ff == 0x11, "post: expected 0x11 at 0xFF in boot_rom, got %v", v_ff)
	T.expectf(t, v_1000 == 0x13, "post: expected 0x33 at 0x01_00 in game_rom, got %v", v_1000)
}
