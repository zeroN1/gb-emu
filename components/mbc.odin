package components

import "core:fmt"
import "core:log"
import "core:math"
/*
	Memory Bank Controller (MBC)
	----------------------------
	A Memory Bank Controller (MBC) is a physical microchip embedded inside Game Boy cartridges to bypass the console’s 
	16-bit address bus limit (which natively addresses up to 32 KB of ROM and 8 KB of SRAM).

	The Game Boy maps cartridge addresses to 0000–7FFF (ROM) and A000–BFFF (External RAM). The MBC dynamically redirects
	CPU reads/writes within these ranges to larger physical flash/RAM chips inside the cartridge using internal registers.
	- Fixed ROM Bank 0 (0000–3FFF): Hardwired to the first 16 KB of the cartridge ROM (00000–03FFF). It remains static so system routines, 
		interrupt vectors, and bank-switching code remain accessible at all times.
	- Swappable ROM Bank N (4000–7FFF): A 16 KB window that maps to any valid 16 KB bank in the ROM file buffer.
	- External RAM Bank N (A000–BFFF): An 8 KB window for cartridge SRAM, used for save states or extra memory space.
	- RAM Enable Guard: Cartridge RAM defaults to disabled upon power-up. Attempting to access A000–BFFF while disabled 
		returns open-bus values (FF) and ignores writes to prevent accidental data corruption.

*/

import Sys "../system"

MbcVariant :: enum u8 {
	None, // No MBC, Plain 32 KB ROM
	Mbc1, // Standard, +RAM, +Battery
	Mbc2, // Built-in 512*4-bit RAM
	Mbc3, // +RTC, +RAM, +Battery
	Mbc5, // +Rumble, +RAM, +Battery
}

// Real-time clock; only available for Mbc3
Rtc :: struct {
	s:             u8, // seconds (0-59)
	m:             u8, // minutes (0-59)
	h:             u8, // hour (0-23)
	dl:            u8, // Lower 8 bits of Day Counter (0–255)
	dh:            u8, // Control / Upper Day Register
	copy:          [5]u8, // a 5 bytes buffer for a dup copy to enable latching behavior
	latch_status:  u8, // saves the last read value; 0x00 -> 0x01 is the trigger to enable it when write is at 0x60_00 - 0x7FF_FF
	last_t_cycles: u64, // Value of ticker.master_t_cycles on last sync
	acc_cycles:    u64, // Accumulated T-cycles towards the next second
}

Mbc :: struct {
	container:            ^Sys.Container,
	cart_ram_enabled:     bool, // whether the cartridge has RAM in it
	cart_battery_enabled: bool, // whether cartridge has battery; this keep SRAM data during power cycle for save game state
	cart_rtc_enabled:     bool, // real-time clock
	cart_rumble_enabled:  bool, // physical haptic force-feedback motor built directly into specialized Game Boy cartridges
	rom_size:             u32,
	variant:              MbcVariant,
	selected_rom_bank:    u16,
	selected_ram_bank:    u8,
	selected_rtc_reg:     u8,
	banking_mode:         bool, // false = ROM mode; true = RAM mode
	total_rom_banks:      u16, // read from $0x0148 address in cartridge ROM
	total_ram_banks:      u16, // read from $0x0149 address in cartridge ROM
	sram:                 [32768]u8, // SRAM; shared by Mbc cartridges with upto 32KB of it
	ram_enabled:          bool,
	rtc:                  Maybe(Rtc),
	rtc_reg_enabled:      bool,
	rumble_motor_state:   bool, // 1 = ON, 0 = OFF; ignored if cart_rumble_enabled == false
}

init_mbc :: proc(cont: ^Sys.Container) -> ^Mbc {
	m, err := new(Mbc)
	if err != nil {
		panic("mbc init failed")
	}

	m.container = cont
	cont.mbc = m

	return m
}

setup_mbc_from_cart_header :: proc(m: ^Mbc, header: []u8) {
	// decode the header bytes of the cartridge and setup the MBC
	// this is for enabling RTC and setting up RAM size and banks initially
	cart_type := header[0x01_47]
	set_mbc_variant(m, cart_type)

	rom_sz_code := header[0x01_48]
	m.total_rom_banks = u16(math.pow(f16(2), f16(rom_sz_code + 1)))

	ram_sz_code := header[0x01_49]
	switch ram_sz_code {
	case 0x00 ..= 0x01:
		m.total_ram_banks = 0
	case 0x02:
		m.total_ram_banks = 1
	case 0x03:
		m.total_ram_banks = 4
	case 0x04:
		m.total_ram_banks = 16
	case 0x05:
		m.total_ram_banks = 8
	case:
		log.errorf("unknown ram_sz_code = %v", ram_sz_code)
		panic("error setting up mbc from cart header")
	}
}

deinit_mbc :: proc(m: ^Mbc) {
	free(m)
}

write_mbc :: proc(m: ^Mbc, addr: u16, v: u8) {
	if m.variant == MbcVariant.None do return
	switch addr {
	case 0x00_00 ..= 0x1F_FF:
		// ram enable
		#partial switch m.variant {
		case .Mbc1, .Mbc3, .Mbc5:
			m.ram_enabled = (v & 0x0F) == 0x0A
		case .Mbc2:
			if (addr & 0x0100) == 0 {
				m.ram_enabled = (v & 0x0F) == 0x0A
			} else {
				// route write to ROM bank select register
				bank := u16(v & 0x0F)
				bank = 0x00_01 if bank == 0x00_00 else bank
				if m.total_rom_banks > 0 {
					bank &= (m.total_rom_banks - 1)
				}
				// Ensure swappable bank at 0x4000–0x7FFF is never 0
				bank = 0x00_01 if bank == 0x00_00 else bank
				m.selected_rom_bank = bank
			}
		}

	case 0x20_00 ..= 0x3F_FF:
		// rom bank select
		#partial switch m.variant {
		case .Mbc1:
			bank := u16(v & 0x1F)
			bank = 0x00_01 if bank == 0x00_00 else bank

			// keep bits 5-6 and add the new selected bank
			full_bank := (m.selected_rom_bank & u16(0x60)) | bank
			if full_bank & 0x1F == 0x00 {
				full_bank = 0x00_01
			}

			if m.total_rom_banks > 0 {
				full_bank &= (m.total_rom_banks - 1)
			}
			if full_bank == 0x00_00 {
				full_bank = 0x00_01
			}

			m.selected_rom_bank = full_bank

		case .Mbc2:
			if (addr & 0x01_00) != 0 {
				bank := u16(v & 0x0F)
				bank = 0x00_01 if bank == 0x00_00 else bank

				if m.total_rom_banks > 0 {
					bank &= (m.total_rom_banks - 1)
				}
				bank = 0x00_01 if bank == 0x00_00 else bank
				m.selected_rom_bank = bank
			}

		case .Mbc3:
			bank := u16(v & 0x7F)
			bank = 0x00_01 if bank == 0x00_00 else bank
			if m.total_rom_banks > 0 {
				bank &= (m.total_rom_banks - 1)
			}
			bank = 0x00_01 if bank == 0x00_00 else bank
			m.selected_rom_bank = bank

		case .Mbc5:
			bank: u16
			if addr >= 0x20_00 && addr <= 0x2F_FF {
				bank = (m.selected_rom_bank & u16(0xFF_00)) | u16(v)
			} else if addr >= 0x30_00 && addr <= 0x3F_FF {
				bank = (m.selected_rom_bank & u16(0xFE_FF)) | (u16(v & 0x01) << 8)
			}
			if m.total_rom_banks > 0 {
				bank &= (m.total_rom_banks - 1)
			}
			m.selected_rom_bank = bank
		}

	case 0x40_00 ..= 0x5F_FF:
		#partial switch m.variant {
		case .None, .Mbc2:
			// write ignored
			return
		case .Mbc1:
			if m.banking_mode {
				m.selected_ram_bank = v & 0x03
				if m.total_ram_banks > 0 {
					m.selected_ram_bank &= (u8(m.total_ram_banks) - 1)
				}

			} else {
				// Mode 0: ROM Banking Mode
				// Keep lower 5 bits (0-4) and set bits 5-6 from the written value
				lo_5bits := m.selected_rom_bank & 0x1F
				hi_2bits := u16(v & 0x03) << 5
				full_bank := hi_2bits | lo_5bits

				// Zero-Bank Guard: If lower 5 bits are 0x00 (e.g., banks 0x00, 0x20, 0x40, 0x60),
				// hardware automatically remapped them to +1 (0x01, 0x21, 0x41, 0x61).
				if (full_bank & 0x1F) == 0x00 {
					full_bank += 1
				}

				// Mask against physical total ROM banks capacity
				if m.total_rom_banks > 0 {
					full_bank &= (m.total_rom_banks - 1)
				}

				// Final safety guard: Bank 0 can never be mapped into $4000-$7FFF
				if full_bank == 0 {
					full_bank = 1
				}

				m.selected_rom_bank = full_bank

				// In ROM mode, RAM bank access is locked to Bank 0
				m.selected_ram_bank = 0
			}

		case .Mbc3:
			if v <= 0x03 {
				m.selected_ram_bank = v
				if m.total_ram_banks > 0 {
					m.selected_ram_bank &= u8(m.total_ram_banks - 1)
				}
				m.rtc_reg_enabled = false

			} else if (v >= 0x08 && v <= 0x0C) && m.cart_rtc_enabled {
				m.selected_rtc_reg = v
				m.rtc_reg_enabled = true

			} else {
				m.rtc_reg_enabled = false
			}

		case .Mbc5:
			if m.cart_rumble_enabled {
				m.selected_ram_bank = v & 0x07
				m.rumble_motor_state = (v & 0x08) != 0
			} else {
				m.selected_ram_bank = v & 0x0F
			}

			if m.total_ram_banks > 0 {
				m.selected_ram_bank &= u8(m.total_ram_banks - 1)
			}

		}

	case 0x60_00 ..= 0x7F_FF:
		// Mode Select / RTC Latch Command
		#partial switch m.variant {
		case .Mbc2, .Mbc5, .None:
			return
		case .Mbc1:
			m.banking_mode = (v & 0x01) != 0
		case .Mbc3:
			if m.cart_rtc_enabled {
				rtc := &m.rtc.? or_else panic("unexpected; rtc should not be undefined")
				if rtc.latch_status == 0x00 && v == 0x01 {
					latch_rtc(m, rtc)
				}
				rtc.latch_status = v
			}
		}

	case:
		panic("memory address out of range")
	}
}


read_mbc :: proc(m: ^Mbc, addr: u16) -> u8 {
	if !m.ram_enabled do return u8(0xFF)
	switch m.variant {
	case .Mbc2:
		offset := (addr - 0xA0_00) & 0x01_FF
		return m.sram[offset] | 0xF0
	case .Mbc3:
		if m.rtc_reg_enabled && m.selected_rtc_reg >= 0x08 && m.selected_rtc_reg <= 0x0C {
			rtc := m.rtc.?
			return rtc.copy[m.selected_rtc_reg - 0x08]
		}

		if !m.cart_ram_enabled do return u8(0xFF)
		offset := (u32(m.selected_ram_bank) * 8192) + (u32(addr) - 0xA0_00)
		offset %= u32(len(m.sram))
		return m.sram[offset]
	case .Mbc1, .Mbc5:
		if !m.cart_ram_enabled do return u8(0xFF)
		offset := (u32(m.selected_ram_bank) * 8192) + (u32(addr) - 0xA0_00)
		offset %= u32(len(m.sram))
		return m.sram[offset]
	case .None:
		return u8(0xFF)
	}

	return u8(0xFF)
}

set_mbc_variant_helper :: proc(
	m: ^Mbc,
	var: MbcVariant,
	has_ram: bool,
	has_battery: bool,
	has_rtc: bool = false,
	has_rumble: bool = false,
) {
	m.variant = var
	m.cart_battery_enabled = has_battery
	m.cart_ram_enabled = has_ram
	m.cart_rtc_enabled = has_rtc
	m.cart_rumble_enabled = has_rumble
	if has_rtc && m.rtc == nil {
		m.rtc = Rtc{}
	}
}

latch_rtc :: proc(m: ^Mbc, rtc: ^Rtc) {
	// 1. Update with live time values
	ticker := get_ticker(m.container)
	sync_rtc_time(m, ticker.master_t_cycles)

	// 2. Snapshot
	rtc.copy[0] = rtc.s
	rtc.copy[1] = rtc.m
	rtc.copy[2] = rtc.h
	rtc.copy[3] = rtc.dl
	rtc.copy[4] = rtc.dh
}

sync_rtc_time :: proc(m: ^Mbc, master_t_cycles: u64) {
	rtc := &m.rtc.?

	// If clock is halted (Bit 6 of dh is set), do not advance time
	if (rtc.dh & 0x40) != 0 {
		rtc.last_t_cycles = master_t_cycles
		return
	}

	// 1. Compute elapsed T-cycles since last sync
	elapsed := master_t_cycles - rtc.last_t_cycles
	rtc.last_t_cycles = master_t_cycles

	// 2. Accumulate cycles
	rtc.acc_cycles += elapsed

	// 3. 4,194,304 T-cycles = 1 second
	CYCLES_PER_SECOND :: 4_194_304

	for rtc.acc_cycles >= CYCLES_PER_SECOND {
		rtc.acc_cycles -= CYCLES_PER_SECOND

		// Advance Seconds
		rtc.s += 1
		if rtc.s < 60 do continue
		rtc.s = 0

		// Advance Minutes
		rtc.m += 1
		if rtc.m < 60 do continue
		rtc.m = 0

		// Advance Hours
		rtc.h += 1
		if rtc.h < 24 do continue
		rtc.h = 0

		// Advance Days
		day_count := u16(rtc.dl) | (u16(rtc.dh & 0x01) << 8)
		day_count += 1

		if day_count > 511 {
			day_count = 0
			rtc.dh |= 0x80 // Set Day Overflow Flag (Bit 7)
		}

		rtc.dl = u8(day_count & 0xFF)
		rtc.dh = (rtc.dh & 0xFE) | u8((day_count >> 8) & 0x01)
	}

}

set_mbc_variant :: proc(m: ^Mbc, c_byte: u8) {
	// byte is read from rom[0x0147] in the cartridge
	// that is part of the cartridge header
	switch c_byte {
	// no mbc
	case 0x00, 0x08, 0x09:
		set_mbc_variant_helper(m, MbcVariant.None, false, false)

	// mbc1
	case 0x01:
		set_mbc_variant_helper(m, MbcVariant.Mbc1, false, false)
	case 0x02:
		set_mbc_variant_helper(m, MbcVariant.Mbc1, true, false)
	case 0x03:
		set_mbc_variant_helper(m, MbcVariant.Mbc1, true, true)

	// mbc2
	case 0x05, 0x06:
		set_mbc_variant_helper(m, MbcVariant.Mbc2, true, false)

	// mbc3
	case 0x0F:
		set_mbc_variant_helper(m, MbcVariant.Mbc3, false, true, true)
	case 0x10:
		set_mbc_variant_helper(m, MbcVariant.Mbc3, true, true, true)
	case 0x11:
		set_mbc_variant_helper(m, MbcVariant.Mbc3, false, false)
	case 0x12:
		set_mbc_variant_helper(m, MbcVariant.Mbc3, true, false)
	case 0x13:
		set_mbc_variant_helper(m, MbcVariant.Mbc3, true, true)

	// mbc5
	case 0x19:
		set_mbc_variant_helper(m, MbcVariant.Mbc5, false, false)
	case 0x1A:
		set_mbc_variant_helper(m, MbcVariant.Mbc5, true, false)
	case 0x1B:
		set_mbc_variant_helper(m, MbcVariant.Mbc5, true, true)
	case 0x1C:
		set_mbc_variant_helper(m, MbcVariant.Mbc5, false, false, false, true)
	case 0x1D:
		set_mbc_variant_helper(m, MbcVariant.Mbc5, true, false, false, true)
	case 0x1E:
		set_mbc_variant_helper(m, MbcVariant.Mbc5, true, true, false, true)

	}
}
