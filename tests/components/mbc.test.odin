package components_test

import Comp "../../components"
import Sys "../../system"
import "core:fmt"
import "core:log"
import T "core:testing"

// byte values for setting MBC variants
BmbcNone :: u8(0x00)
Bmbc1 :: u8(0x03)
Bmbc2 :: u8(0x06)
Bmbc3 :: u8(0x0F)
Bmbc5 :: u8(0x1E)

setup_test_mbc :: proc(t: ^T.T) -> (^Sys.Container, ^Comp.Mbc) {
	cont, cont_err := new(Sys.Container)
	if cont_err != nil {
		T.fail_now(t, "container init failed")
	}
	mbc := Comp.init_mbc(cont)

	return cont, mbc
}

@(test)
test_mbc_init_deinit :: proc(t: ^T.T) {
	log.info("testing mbc init and deinit")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	T.expect(t, mbc != nil, "expected mbc pointer to be defined")
	T.expect(t, cont != nil, "expected container to be defined")
	T.expect(t, mbc == cont.mbc, "expected container referer")
}

@(test)
test_mbc_variant_parsing :: proc(t: ^T.T) {
	log.info("testing mbc variant parsing")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, BmbcNone) // None
	T.expect(t, mbc.variant == .None, "post: expected mbc.variant to be None")
	T.expect(t, mbc.cart_ram_enabled == false, "post: expected mbc.cart_ram_enabled to be false")
	T.expect(
		t,
		mbc.cart_battery_enabled == false,
		"post: expected mbc.cart_battery_enabled to be false",
	)

	Comp.set_mbc_variant(mbc, Bmbc1) // MBC1
	T.expect(t, mbc.variant == .Mbc1, "post: expected mbc.variant to be Mbc1")
	T.expect(t, mbc.cart_ram_enabled == true, "post: expected cart_ram to be enabled")
	T.expect(t, mbc.cart_battery_enabled == true, "post: expected cart_battery to be enabled")

	Comp.set_mbc_variant(mbc, Bmbc2) // MBC2
	T.expect(t, mbc.variant == .Mbc2, "post: expected mbc.variant to be Mbc2")
	T.expect(t, mbc.cart_ram_enabled == true, "post: expected cart_ram to be enabled")
	T.expect(t, mbc.cart_battery_enabled == false, "post: expected cart_battery to be disabled")

	Comp.set_mbc_variant(mbc, Bmbc3) // MBC3
	T.expect(t, mbc.variant == .Mbc3, "post: expected mbc.variant to be Mbc3")
	T.expect(t, mbc.cart_rtc_enabled == true, "post: expected cart_rtc to be enabled")
	T.expect(t, mbc.rtc != nil, "post: expected mbc.rtc to be defined")

	Comp.set_mbc_variant(mbc, Bmbc5) // MBC5
	T.expect(t, mbc.variant == .Mbc5, "post: expected mbc.variant to be Mbc5")
	T.expect(t, mbc.cart_ram_enabled == true, "post: expected cart_ram to be enabled")
	T.expect(t, mbc.cart_rumble_enabled == true, "post: expected cart_rumble to be enabled")
}

@(test)
test_ram_enable_disable :: proc(t: ^T.T) {
	log.info("testing mbc ram enable/disable")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	addr := u16(0x0A_00)
	Comp.set_mbc_variant(mbc, Bmbc1)
	T.expect(t, mbc.ram_enabled == false, "pre: expected ram to be disabled")
	Comp.write_mbc(mbc, addr, u8(0x0A))
	T.expect(t, mbc.ram_enabled == true, "post: expected ram to be enabled")
	Comp.write_mbc(mbc, addr, u8(0x00))
	T.expect(t, mbc.ram_enabled == false, "post: expected ram to be disabled")
	Comp.write_mbc(mbc, u16(0x1F_FF), u8(0xFA))
	T.expect(t, mbc.ram_enabled == true, "post: expected ram to be enabled")
}

@(test)
test_mbc2_8bit_addr_routing :: proc(t: ^T.T) {
	log.info("testing mbc2 address routing $00_00 - $1F_FF")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, Bmbc2)
	mbc.total_rom_banks = 16
	T.expect(t, mbc.ram_enabled == false, "pre: expected ram to be disabled")
	Comp.write_mbc(mbc, u16(0x00_00), u8(0x0A))
	T.expect(t, mbc.ram_enabled == true, "post: expected ram to be enabled after write")
	Comp.write_mbc(mbc, u16(0x01_00), u8(0x05))
	T.expect(t, mbc.ram_enabled == true, "post: expected ram to remain enabled after write")
	T.expect(t, mbc.selected_rom_bank == 5, "post: expected selected rom bank to 5 after write")
}

@(test)
test_mbc1_zero_guard_cap_masking :: proc(t: ^T.T) {
	log.info("testing mbc1 zero-guard & capacity masking $20_00 - $3F_FF")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, Bmbc1)
	mbc.total_rom_banks = 16

	addr := u16(0x20_00)
	Comp.write_mbc(mbc, addr, u8(0x00))
	T.expect(t, mbc.selected_rom_bank == 1, "post: expected selected rom bank to be 1")
	Comp.write_mbc(mbc, addr, u8(0x05))
	T.expect(t, mbc.selected_rom_bank == 5, "post: expected selected rom bank to be 5")
	Comp.write_mbc(mbc, addr, u8(0x1F))
	T.expect(t, mbc.selected_rom_bank == 15, "post: expected selected rom bank to be 15")
}

@(test)
test_mbc3_7bit_bank_selection :: proc(t: ^T.T) {
	log.info("testing mbc3 7-bit bank selection")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, Bmbc3)
	mbc.total_rom_banks = 128

	Comp.write_mbc(mbc, u16(0x20_00), u8(0x00))
	T.expect(t, mbc.selected_rom_bank == 1, "post: expected selected rom bank to be 1")
	Comp.write_mbc(mbc, u16(0x20_00), u8(0x7F))
	T.expect(t, mbc.selected_rom_bank == 127, "post: expected selected rom bank to be 127")
}

@(test)
test_mbc5_9bit_rom_reg :: proc(t: ^T.T) {
	log.info("testing mbc5 9-bit rom registers")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, Bmbc5)
	mbc.total_rom_banks = 512

	addr := u16(0x20_00)
	Comp.write_mbc(mbc, addr, u8(0x00))
	T.expect(t, mbc.selected_rom_bank == 0, "post: expected selected rom bank to be 0")
	Comp.write_mbc(mbc, addr, u8(0xFF))
	T.expect(t, mbc.selected_rom_bank == 255, "post: expected selected rom bank to be 255")
	Comp.write_mbc(mbc, u16(0x30_00), u8(0x01))
	T.expect(
		t,
		mbc.selected_rom_bank == 511,
		"post: expected 9th bit set and selected rom bank to be 511",
	)
}

@(test)
test_mbc1_banking_modes :: proc(t: ^T.T) {
	log.info("testing mbc1 secondary bank selection")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, Bmbc1)
	mbc.total_rom_banks = 128
	mbc.total_ram_banks = 4
	addr := u16(0x40_00)

	// mode 0 ROM
	Comp.write_mbc(mbc, u16(0x20_00), u8(0x01))
	Comp.write_mbc(mbc, addr, u8(0x02))
	fmt.printfln("selected rom bank: %v\n", mbc.selected_rom_bank)
	T.expect(
		t,
		mbc.selected_rom_bank == u16(0x41),
		"post: expected selected rom bank to be 0x00_41",
	)
	T.expect(t, mbc.selected_ram_bank == 0, "post: expected selected ram bank to remain unchanged")

	// mode 1 RAM
	mbc.banking_mode = true
	Comp.write_mbc(mbc, addr, u8(0x03))
	T.expect(
		t,
		mbc.selected_ram_bank == 3,
		"post: expected selected ram bank to be 3 after mode change",
	)
}

@(test)
test_mbc3_ram_rtc_reg_switching :: proc(t: ^T.T) {
	log.info("testing mb3 ram vs. rtc registers switching")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, Bmbc3)
	mbc.total_ram_banks = 4
	T.expect(t, mbc.cart_rtc_enabled == true, "pre: expected rtc to be enabled")

	addr := u16(0x40_00)
	Comp.write_mbc(mbc, addr, u8(0x02))
	T.expect(
		t,
		mbc.selected_ram_bank == 2,
		"post: expected selected ram bank to be 2 after 0x02 write",
	)
	T.expect(t, mbc.rtc_reg_enabled == false, "post: expected rtc registers to be disabled")

	Comp.write_mbc(mbc, addr, u8(0x08))
	T.expect(
		t,
		mbc.selected_rtc_reg == u8(0x08),
		"post: expected selected rtc register to be 0x08",
	)
	T.expect(t, mbc.rtc_reg_enabled == true, "post: expected rtc registered to be enabled")

	Comp.write_mbc(mbc, addr, u8(0x0F))
	T.expect(t, mbc.rtc_reg_enabled == false, "post: expected rtc registers to be disabled")
}

@(test)
test_mbc5_rumble_state_toggle :: proc(t: ^T.T) {
	log.info("testing mbc5 rumble state toggle")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, Bmbc5)
	mbc.total_ram_banks = 8

	Comp.write_mbc(mbc, u16(0x40_00), u8(0x0B))
	T.expect(t, mbc.selected_ram_bank == 3, "post: expected selected ram bank to be 3 after write")
	T.expect(t, mbc.rumble_motor_state == true, "post: expected rumble motor state to be true")
}

@(test)
test_mb1_banking_mode_toggle :: proc(t: ^T.T) {
	log.info("testing banking mode select for mbc1 $60_00 - $7F_FF")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, Bmbc1)
	addr := u16(0x60_00)
	Comp.write_mbc(mbc, addr, u8(0x01))
	T.expect(
		t,
		mbc.banking_mode == true,
		"post: expected banking mode to toggle to true after 1 write",
	)
	Comp.write_mbc(mbc, addr, u8(0x00))
	T.expect(
		t,
		mbc.banking_mode == false,
		"post: expected banking mode to toggle to false after 0 write",
	)
}

@(test)
test_mbc3_rtc_latch_transition :: proc(t: ^T.T) {
	log.info("testing mbc3 rtc latch transition 0x00 -> 0x01")
	cont, mbc := setup_test_mbc(t)
	ticker := Comp.init_ticker(cont)
	defer {
		Comp.deinit_mbc(mbc)
		Comp.deinit_ticker(ticker)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, Bmbc3)
	rtc := &mbc.rtc.?
	rtc.s = 45

	addr := u16(0x60_00)
	Comp.write_mbc(mbc, addr, u8(0x00))
	T.expect(t, rtc.latch_status == 0, "post: expected rtc.latch_status to be 0 after 0 write")
	Comp.write_mbc(mbc, addr, u8(0x01))
	T.expect(t, rtc.latch_status == 1, "post: expected rtc.latch_status to be 1 after 1 write")
	T.expect(
		t,
		rtc.copy[0] == 45,
		"post: expected rtc latch transition to copy rtc.regs to shadow registers",
	)
	Comp.write_mbc(mbc, addr, u8(0x01))
	T.expect(t, rtc.latch_status == 1, "post: expected rtc.latch_status to remain unchanged")
	T.expect(t, rtc.copy[0] == 45, "post: expected rtc shadow register value to remain unchanged")
}

@(test)
test_disabled_ram_access :: proc(t: ^T.T) {
	log.info("testing disabled ram guards")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, Bmbc1)
	mbc.ram_enabled = false

	value := Comp.read_mbc(mbc, u16(0xA0_00))
	T.expect(
		t,
		value == u8(0xFF),
		"post: expected RAM read when ram is disabled to return 0xFF sentinel value",
	)
}

@(test)
test_mbc2_4bit_nibble_masking :: proc(t: ^T.T) {
	log.info("testing mbc2 4-bit nibble masking on read/write")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, Bmbc2)
	// 1. Enable RAM via standard register write (Bit 8 of address must be 0)
	Comp.write_mbc(mbc, u16(0x0000), u8(0x0A))
	T.expect(t, mbc.ram_enabled == true, "post: expected ram_enabled to be true after 0x0A write")
	mbc.sram[0] = u8(0x09)
	T.expect(t, mbc.cart_ram_enabled == true, "pre: expected mbc2 to have ram enabled")
	value := Comp.read_mbc(mbc, u16(0xA0_00))
	T.expect(t, value == u8(0xF9), "post: expected sram[0] to return 0xF9 with upper nibble high")
}

@(test)
test_mbc3_latched_rtc_read_sram_read :: proc(t: ^T.T) {
	log.info("testing mbc3 latched rtc read vs sram read")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, u8(0x10))
	T.expect(t, mbc.cart_rtc_enabled == true, "pre: expected rtc to be enabled")

	// 1. Enable RAM via standard register write ($0000-$1FFF)
	Comp.write_mbc(mbc, u16(0x0000), u8(0x0A))
	T.expect(t, mbc.ram_enabled == true, "post: expected ram_enabled to be true after 0x0A write")

	// Select RTC Register 0x08
	Comp.write_mbc(mbc, u16(0x40_00), u8(0x08))
	rtc := &mbc.rtc.?
	rtc.copy[0] = 30

	// Read RTC register via read_mbc
	value := Comp.read_mbc(mbc, u16(0xA0_00))
	T.expect(
		t,
		value == 30,
		"post: expected read at 0xA0_00 to return shadow register value from s",
	)

	// 2. Select RAM bank 0 and deactivate RTC registers (write 0x00 to $4000-$5FFF)
	Comp.write_mbc(mbc, u16(0x40_00), u8(0x00))

	// Write directly to SRAM array (since write_mbc only accepts $0000-$7FFF)
	mbc.sram[0] = u8(0x42)

	// Read SRAM via read_mbc ($A000)
	value = Comp.read_mbc(mbc, 0xA0_00)
	T.expect(t, value == 0x42, "post: expected fallback to sram after selected rtc 0x00 write")
}

@(test)
test_mbc1_multi_bank_sram_offset :: proc(t: ^T.T) {
	log.info("Test 6.4: Multi-Bank SRAM Offset Calculation")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	// Setup: Variant set to .Mbc1, ram_enabled = true, cart_ram_enabled = true, selected_ram_bank = 1
	Comp.set_mbc_variant(mbc, u8(0x03)) // MBC1 + RAM + Battery
	mbc.total_ram_banks = 4
	mbc.ram_enabled = true
	mbc.cart_ram_enabled = true
	mbc.selected_ram_bank = 1

	// Execution: Store 0xEE at m.sram[8192]. Call read_mbc(m, 0xA000)
	mbc.sram[8192] = u8(0xEE)
	val := Comp.read_mbc(mbc, u16(0xA0_00))

	// Assertion: Returns 0xEE (Index calculated as (1 * 8192) + 0)
	T.expectf(
		t,
		val == u8(0xEE),
		"expected read_mbc(0xA000) to return 0xEE from sram[8192], got 0x%02X",
		val,
	)
}

@(test)
test_rtc_one_second_accumulation :: proc(t: ^T.T) {
	log.info("Test 7.1: One-Second Accumulation Step")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	// Setup: Variant set to .Mbc3, cart_rtc_enabled = true. Initialize rtc.s = 0, acc_cycles = 0, last_t_cycles = 0
	Comp.set_mbc_variant(mbc, u8(0x0F)) // MBC3 + TIMER + BATTERY
	rtc := &mbc.rtc.?
	rtc.s = 0
	rtc.acc_cycles = 0
	rtc.last_t_cycles = 0

	// Execution: Call sync_rtc_time(m, 4_194_304)
	Comp.sync_rtc_time(mbc, 4_194_304)

	// Assertions
	T.expectf(t, rtc.s == 1, "expected rtc.s to be 1, got %d", rtc.s)
	T.expectf(t, rtc.acc_cycles == 0, "expected rtc.acc_cycles to be 0, got %d", rtc.acc_cycles)
	T.expectf(
		t,
		rtc.last_t_cycles == 4_194_304,
		"expected rtc.last_t_cycles to be 4_194_304, got %d",
		rtc.last_t_cycles,
	)
}

@(test)
test_rtc_clock_overflow_cascade :: proc(t: ^T.T) {
	log.info("Test 7.2: Clock Overflow Cascade")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, u8(0x0F))
	rtc := &mbc.rtc.?

	// Setup: rtc.s = 59, rtc.m = 59, rtc.h = 23, rtc.dl = 255, rtc.dh = 0
	rtc.s = 59
	rtc.m = 59
	rtc.h = 23
	rtc.dl = 255
	rtc.dh = 0
	rtc.last_t_cycles = 0
	rtc.acc_cycles = 0

	// Execution: Advance master_t_cycles by 4_194_304 and execute sync_rtc_time
	Comp.sync_rtc_time(mbc, 4_194_304)

	// Assertions
	T.expectf(t, rtc.s == 0, "expected rtc.s to reset to 0, got %d", rtc.s)
	T.expectf(t, rtc.m == 0, "expected rtc.m to reset to 0, got %d", rtc.m)
	T.expectf(t, rtc.h == 0, "expected rtc.h to reset to 0, got %d", rtc.h)
	T.expectf(t, rtc.dl == 0, "expected rtc.dl to be 0 after day roll, got %d", rtc.dl)
	T.expectf(
		t,
		(rtc.dh & 0x01) == 1,
		"expected rtc.dh bit 0 to be 1 (Day count = 256), got %d",
		rtc.dh & 0x01,
	)
}

@(test)
test_rtc_halted_clock_guard :: proc(t: ^T.T) {
	log.info("Test 7.3: Halted Clock Guard")
	cont, mbc := setup_test_mbc(t)
	defer {
		Comp.deinit_mbc(mbc)
		free(cont)
	}

	Comp.set_mbc_variant(mbc, u8(0x0F))
	rtc := &mbc.rtc.?

	// Setup: Set bit 6 of rtc.dh (rtc.dh |= 0x40), rtc.s = 10
	rtc.dh |= 0x40
	rtc.s = 10
	rtc.last_t_cycles = 0
	rtc.acc_cycles = 0

	// Execution: Advance master_t_cycles by 40_000_000 (10 seconds) and execute sync_rtc_time
	Comp.sync_rtc_time(mbc, 40_000_000)

	// Assertions
	T.expectf(t, rtc.s == 10, "expected rtc.s to remain 10 while halted, got %d", rtc.s)
	T.expectf(
		t,
		rtc.last_t_cycles == 40_000_000,
		"expected rtc.last_t_cycles to update to 40_000_000, got %d",
		rtc.last_t_cycles,
	)
}
