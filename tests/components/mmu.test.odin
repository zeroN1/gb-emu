package components_test

import Comp "../../components"
import Sys "../../system"
import "core:log"
import T "core:testing"

setup_mmu_test :: proc(t: ^T.T) -> (^Sys.Container, ^Comp.Mmu, ^Comp.Rom) {
	cont, cont_err := new(Sys.Container)
	if cont_err != nil {
		T.fail_now(t, "container init failed")
	}
	mmu := Comp.init_mmu(cont)
	rom := Comp.init_rom(cont)
	return cont, mmu, rom
}

teardown_mmu_test :: proc(cont: ^Sys.Container, mmu: ^Comp.Mmu, rom: ^Comp.Rom) {
	Comp.deinit_mmu(mmu)
	Comp.deinit_rom(rom)
	free(cont)
}

@(test)
test_boot_rom_overlay_active_state :: proc(t: ^T.T) {
	log.info("testing boot rom overlay active state in memory range $00_00 - $00_FF")
	cont, mmu, rom := setup_mmu_test(t)
	defer teardown_mmu_test(cont, mmu, rom)

	// manually write to boot and game rom
	addr := u16(0x00_04)
	rom.boot_rom[addr] = u8(0x31)
	rom.game_rom[addr] = u8(0xEA)

	T.expectf(
		t,
		mmu.boot_rom_disabled == false,
		"pre: expected boot to be disabled; found %v",
		mmu.boot_rom_disabled,
	)
	value := Comp.read_mmu(mmu, addr)
	T.expectf(
		t,
		value == u8(0x31),
		"post: expected to read %X from boot rom address %X; found %X",
		u8(0x31),
		addr,
		value,
	)
	T.expect(t, mmu.boot_rom_disabled == false, "post: expected boot rom to remain disabled")
}

@(test)
test_ff50_non_zero_write_unmap_latch :: proc(t: ^T.T) {
	log.info("testing memory register $FF_50 with non-zero write and latch behavior")
	cont, mmu, rom := setup_mmu_test(t)
	defer teardown_mmu_test(cont, mmu, rom)

	addr := u16(0x00_04)
	ff50 := u16(0xFF_50)
	bbyte := u8(0x31)
	gbyte := u8(0xEA)
	rom.boot_rom[addr] = bbyte
	rom.game_rom[addr] = gbyte

	pre_v := Comp.read_mmu(mmu, addr)
	T.expectf(t, pre_v == bbyte, "pre: expected %X at rom address %X, got %X", bbyte, addr, pre_v)
	T.expectf(t, mmu.boot_rom_disabled == false, "pre: expected boot rom to be enabled")

	// trigger latching
	Comp.write_mmu(mmu, ff50, u8(0x01))
	post_v := Comp.read_mmu(mmu, addr)
	latched := Comp.read_mmu(mmu, ff50)

	T.expectf(t, mmu.boot_rom_disabled == true, "post: expected boot rom to be disabled")
	T.expectf(
		t,
		post_v == gbyte,
		"post: expected %X from game rom memory address %X, got %X",
		gbyte,
		addr,
		post_v,
	)
	T.expectf(
		t,
		latched == u8(0xFF),
		"post: expected latch to be enabled and allow game rom only access after write to %X",
		ff50,
	)
}

@(test)
test_ff50_one_way_latch_immutability :: proc(t: ^T.T) {
	log.info("testing if memory register $FF50 one way latching is immutable")
	cont, mmu, rom := setup_mmu_test(t)
	defer teardown_mmu_test(cont, mmu, rom)

	addr := u16(0x00_04)
	bbyte := u8(0x31)
	gbyte := u8(0xEA)
	ff50 := u16(0xFF_50)
	rom.boot_rom[addr] = bbyte
	rom.game_rom[addr] = gbyte
	Comp.write_mmu(mmu, ff50, u8(0x01))

	T.expectf(
		t,
		mmu.boot_rom_disabled == true,
		"pre: expected boot rom to be disabled after latching",
	)
	Comp.write_mmu(mmu, ff50, u8(0x00))
	v := Comp.read_mmu(mmu, addr)

	T.expect(t, mmu.boot_rom_disabled == true, "post: expected boot rom to remain disabled")
	T.expectf(
		t,
		v == gbyte,
		"post: expected %X at game rom memory address %X after latching, got %X",
		gbyte,
		addr,
		v,
	)
}

@(test)
test_wram_direct_read_write_access :: proc(t: ^T.T) {
	log.info("testing work ram direct I/O access in memory range $C0_00 - $DF_00")
	cont, mmu, rom := setup_mmu_test(t)
	defer teardown_mmu_test(cont, mmu, rom)

	start_addr := u16(0xC0_00)
	start_byte := u8(0xDE)
	end_addr := u16(0xDF_00)
	end_byte := u8(0xAD)
	wram_sz := len(mmu.wram)

	pre_start_v := Comp.read_mmu(mmu, start_addr)
	pre_end_v := Comp.read_mmu(mmu, end_addr)
	T.expectf(
		t,
		wram_sz == 8192,
		"pre: expected work ram size %d bytes, got %d bytes",
		8192,
		wram_sz,
	)
	T.expectf(t, pre_start_v == 0, "pre: expected 0x00 at wram address %X, got %X", pre_start_v)
	T.expectf(t, pre_end_v == 0, "pre: expected 0x00 at wram address %X, got %X", pre_end_v)

	Comp.write_mmu(mmu, start_addr, start_byte)
	Comp.write_mmu(mmu, end_addr, end_byte)

	post_start_v := Comp.read_mmu(mmu, start_addr)
	post_end_v := Comp.read_mmu(mmu, end_addr)
	wram_start_addr := u16(0x00_00)
	wram_end_addr := u16(0x1F_00)
	wram_post_start_v := mmu.wram[wram_start_addr]
	wram_post_end_v := mmu.wram[wram_end_addr]

	T.expectf(t, post_start_v == start_byte, "post: expected %X, got %X", start_addr, post_start_v)
	T.expectf(t, post_end_v == end_byte, "post: expected %X, got %X", start_addr, post_end_v)
	T.expectf(
		t,
		wram_post_start_v == start_byte,
		"post: expected %X in wram address %X as backup, got %X",
		start_byte,
		wram_start_addr,
		wram_post_start_v,
	)
	T.expectf(
		t,
		wram_post_end_v == end_byte,
		"post: expected %X in wram address %X as backup, got %X",
		end_byte,
		wram_end_addr,
		wram_post_end_v,
	)
}

@(test)
test_echo_ram_bidirectional_sync :: proc(t: ^T.T) {
	log.info("testing if echo ram write is duplicated to wram and vice versa")
	cont, mmu, rom := setup_mmu_test(t)
	defer teardown_mmu_test(cont, mmu, rom)

	for i in 0 ..< len(mmu.wram) {
		v := mmu.wram[i]
		T.expectf(t, v == 0, "pre: expected 0 in wram address %X, got %X", i, v)
	}

	c123 := u16(0xC1_23)
	e123 := u16(0xE1_23)
	pre_c123_v := Comp.read_mmu(mmu, c123)
	pre_e123_v := Comp.read_mmu(mmu, e123)
	T.expectf(t, pre_c123_v == 0, "pre: expected 0 at %X, got %X", c123, pre_c123_v)
	T.expectf(t, pre_e123_v == 0, "pre: expected 0 at %X, got %X", e123, pre_e123_v)

	// alternate the write-read pair for each address
	c123_byte := u8(0xA5)
	e123_byte := u8(0x5A)
	Comp.write_mmu(mmu, c123, c123_byte)
	post_e123_v := Comp.read_mmu(mmu, e123)
	Comp.write_mmu(mmu, e123, e123_byte)
	post_c123_v := Comp.read_mmu(mmu, c123)

	T.expectf(
		t,
		post_e123_v == c123_byte,
		"post: expected %X to be duplicated to echo ram address %X, got %X",
		c123_byte,
		e123,
		post_e123_v,
	)
	T.expectf(
		t,
		post_c123_v == e123_byte,
		"post: expected %X to be duplicated to echo ram address %X, got %X",
		e123_byte,
		c123,
		post_c123_v,
	)
}

@(test)
test_unmapped_memory_region_access :: proc(t: ^T.T) {
	log.info(
		"testing read from unmapped region return 0xFF and writes are silently ignored without panic",
	)
	cont, mmu, rom := setup_mmu_test(t)
	defer teardown_mmu_test(cont, mmu, rom)

	expected := u8(0xFF)
	start_addr := u16(0xFE_A0)
	end_addr := u16(0xFE_FF)
	start_v := Comp.read_mmu(mmu, start_addr)
	end_v := Comp.read_mmu(mmu, end_addr)
	T.expectf(
		t,
		start_v == expected,
		"pre: expected %X from unmapped region %X read, got %X",
		expected,
		start_addr,
		start_v,
	)
	T.expectf(
		t,
		end_v == expected,
		"pre: expected %X from unmapped region %X read, got %X",
		expected,
		end_addr,
		end_v,
	)

	Comp.write_mmu(mmu, start_addr, u8(0x43))
	Comp.write_mmu(mmu, end_addr, u8(0x43))

	start_v = Comp.read_mmu(mmu, start_addr)
	end_v = Comp.read_mmu(mmu, end_addr)
	T.expectf(
		t,
		start_v == expected,
		"post: expected %X to remain unchanged in unmapped region %X after write, got %X",
		expected,
		start_addr,
		start_v,
	)
	T.expectf(
		t,
		end_v == expected,
		"post: expected %X to remain unchanged in unmapped region %X after write, got %X",
		expected,
		end_addr,
		end_v,
	)
}

@(test)
test_unmapped_io_register_range :: proc(t: ^T.T) {
	log.info("testing unmapped I/O registers range $FF_4C - $FF_7F")
	cont, mmu, rom := setup_mmu_test(t)
	defer teardown_mmu_test(cont, mmu, rom)

	expected := u8(0xFF)
	start_addr := u16(0xFF_4C)
	end_addr := u16(0xFF_7F)
	start_v := Comp.read_mmu(mmu, start_addr)
	end_v := Comp.read_mmu(mmu, end_addr)
	T.expectf(
		t,
		start_v == expected,
		"pre: expected %X from I/O register %X read, got %X",
		expected,
		start_addr,
		start_v,
	)
	T.expectf(
		t,
		end_v == expected,
		"pre: expected %X from I/O register %X read, got %X",
		expected,
		end_addr,
		end_v,
	)

	Comp.write_mmu(mmu, start_addr, u8(0x12))
	Comp.write_mmu(mmu, end_addr, u8(0x12))
	start_v = Comp.read_mmu(mmu, start_addr)
	end_v = Comp.read_mmu(mmu, end_addr)
	T.expectf(
		t,
		start_v == expected,
		"post: expected %X from I/O register %X read, got %X",
		expected,
		start_addr,
		start_v,
	)
	T.expectf(
		t,
		end_v == expected,
		"post: expected %X from I/O register %X read, got %X",
		expected,
		end_addr,
		end_v,
	)
}

@(test)
test_cartridge_mbc_delegation :: proc(t: ^T.T) {
	log.info(
		"testing delegation to cartridge in memory range $00_00 - $7F_FF and mbc in memory range $A0_00 - $BF_FF",
	)
	cont, mmu, rom := setup_mmu_test(t)
	mbc := Comp.init_mbc(cont)
	defer {
		Comp.deinit_mbc(mbc)
		teardown_mmu_test(cont, mmu, rom)
	}

	mmu.boot_rom_disabled = true
	Comp.set_mbc_variant(mbc, u8(0x02))
	mbc.ram_enabled = false
	mbc.selected_rom_bank = 1

	Comp.write_mmu(mmu, 0x00_00, 0x0A)
	Comp.write_mmu(mmu, 0x20_00, 0x03)
	value := Comp.read_mmu(mmu, 0x40_00) // read from swappable rom bank 3

	T.expect(t, mbc.ram_enabled == true, "post: expected mbc ram to be enabled after write")
	T.expectf(
		t,
		mbc.selected_rom_bank == 3,
		"post: expected selected_rom_bank = 3, got %d",
		mbc.selected_rom_bank,
	)
	T.expectf(t, value == 0, "post: expected 0 in rom bank 3, got %d", value)
	for addr in u16(0x00_00) ..= u16(0x20_00) {
		value = Comp.read_mmu(mmu, addr)
		T.expectf(
			t,
			value == 0,
			"post: expected 0 (unchanged) in memory range $00_00 - $20_00, got %d",
		)
	}
}

@(test)
test_ppu_vram_oam_delegation :: proc(t: ^T.T) {
	// TODO: complete after ppu is added
}

@(test)
test_io_registers_routing :: proc(t: ^T.T) {
	log.info("testing hardware I/O registers subsystem routing")
	cont, mmu, rom := setup_mmu_test(t)
	jpad := Comp.init_joypad(cont)
	st := Comp.init_serialtransfer(cont)
	timer := Comp.init_timer(cont)
	apu := Comp.init_apu(cont)
	signal := Comp.init_signalbus(cont)
	defer {
		Comp.deinit_joypad(jpad)
		Comp.deinit_serialtransfer(st)
		Comp.deinit_timer(timer)
		Comp.deinit_apu(apu)
		Comp.deinit_signalbus(signal)
		teardown_mmu_test(cont, mmu, rom)
	}

	// TODO: add write/read for each component and verify correct values and side-effects
	// TODO: check no leaks to wram or hram
}
