package memory

// MMU - Memory Management Unit
// The central abstraction that controls I/O to and from the main
// RAM (also ROM?) that is 64KB in size

/*
	The 64KB Memory Map Breakdown
	-----------------------------
	The 16-bit address space ($0000–$FFFF) is partitioned into distinct hardware regions:

	Address Range	|	Size	|	Hardware Region			|	Component Owner and function
	-----------------------------------------------------------------------------------------
	$0000–$3FFF		|	16KB	|	ROM Bank 0				|	Cartridge Fixed ROM (contains header & interrupt vectors)
	-----------------------------------------------------------------------------------------
	$4000–$7FFF		|	16KB	|	Switchable ROM Bank		|	Cartridge Switchable ROM (controlled via MBC chip)
	-----------------------------------------------------------------------------------------
	$8000–$97FF		|	6KB		|	VRAM: Tile Data			|	PPU: Stores raw $8 \times 8$ pixel bitmap data
	-----------------------------------------------------------------------------------------
	$9800–$9FFF		|	2KB		|	VRAM: Tile Maps			|	PPU: Maps background/window grids to Tile Data indices
	-----------------------------------------------------------------------------------------
	$A000–$BFFF		|	8KB		|	External RAM			|	Cartridge: Save files / extra battery-backed RAM
	-----------------------------------------------------------------------------------------
	$C000–$CFFF		|	4KB		|	Work RAM Bank 0 (WRAM)	|	Main CPU system RAM
	-----------------------------------------------------------------------------------------
	$D000–$DFFF		|	4KB		|	Work RAM Bank 1 (WRAM)	|	Main CPU system RAM (Switchable 1–7 on Game Boy Color)
	-----------------------------------------------------------------------------------------
	$E000–$FDFF		| 	7.5KB	|	Echo RAM				|	Prohibited. Mirror of $C000–$DDFF
	-----------------------------------------------------------------------------------------
	$FE00–$FE9F		|	160B	|	OAM (Object Attr Mem)	|	PPU: Stores 40 sprite attribute structures (X, Y, Tile, Flags)
	-----------------------------------------------------------------------------------------
	$FEA0–$FEFF		|	96B		|	Not Usable				|	Unmapped reserved area (Returns $FF or garbage on read)
	-----------------------------------------------------------------------------------------
	$FF00–$FF7F		|	128B	|	I/O Registers			|	MMU/PPU/APU/Timers/Joypad mapped control registers
	-----------------------------------------------------------------------------------------
	$FF80–$FFFE		|	127B	|	High RAM (HRAM)			|	Fast internal CPU work RAM (always accessible during DMA)
	-----------------------------------------------------------------------------------------
	$FFFF			|	1B		|	Interrupt Enable (IE)	|	CPU: Bitmask of enabled interrupts

	
	Patterns and Access Constraints
	-------------------------------
	- Read-Only Memory (ROM Writes): Writing to $0000–$7FFF does not modify ROM. On real cartridges, writes to this region are
		outed to the MBC (Memory Bank Controller) chip inside the cartridge to switch active ROM/RAM banks or enable battery save RAM

	- Hardware Register Side-Effects: Writing to I/O space ($FF00–$FF7F) triggers immediate hardware actions:
		-- DIV ($FF04): Writing any value resets the internal 16-bit counter to $0000
		-- OAM DMA ($FF46): Writing a byte XX initiates a 160-byte transfer from $XX00–$XX9F to $FE00–$FE9F
		-- JOYP ($FF00): Writes select matrix lines; reads return active button states

	- Echo RAM Mirroring: Reads and writes to $E000–$FDFF must be redirected automatically to $C000–$DDFF (address - 0x2000). 
		Games should not write here, but hardware supports it

	- PPU Locking Restrictions (Bus Conflicts): Depending on the PPU's rendering mode, parts of memory become physically inaccessible to the CPU:
		-- Mode 2 (OAM Search)		: The CPU cannot read or write OAM ($FE00–$FE9F). Reads return $FF, writes are ignored
		-- Mode 3 (Pixel Transfer)	: The CPU cannot access VRAM ($8000–$9FFF) or OAM
		-- During OAM DMA Transfer	: The CPU can only access HRAM ($FF80–$FFFE). Access to ROM, WRAM, VRAM, or OAM 
										is blocked while the DMA engine copies data

	Instructions & Components With Direct Memory Access (DMA)
	---------------------------------------------------------
	- Instruction Fetch			: Every single cycle step reads PC via mmu_read(c.pc)
	- Immediate Operands		: LD r8, u8 reads PC+1; LD r16, u16 or JP u16 reads PC+1 and PC+2
	- Indirect Loads/Stores		: LD A, (BC), LD A, (DE), LD A, (HL), LD (HL), A
	- High RAM Loads (Block 3)	: LDH (u8), A ($FF00 + u8) and LD A, (C) ($FF00 + C)
	- Absolute & Direct Memory	: LD (u16), A and LD A, (u16)
	- Stack Operations			: PUSH r16, POP r16, CALL u16, RET, RST n, and Interrupt Vectors write/read 16-bit values through SP

*/

import S "../signal"
import "../timer"

Mmu :: struct {
	rom:              []u8, // this can vary based on games from 512KB all the way upto 8MB
	vram:             [8_192]u8, // 8KB video ram (unified 6KB and 2KB)
	eram:             [8_192]u8, // 8KB external ram for cartridge
	wram:             [8_192]u8, // unified 8KB work RAM (Bank 0 and Bank 1)
	oam:              [160]u8,
	hram:             [127]u8,
	ioreg:            [128]u8, // I/O Register
	ie:               u8, // interupt enable bitmask
	current_rom_bank: u16,
	timer:            ^timer.Timer,
	signal:           ^S.SignalBus,
	// TODO: add apu, ppu, io(joypad),
}

init_mmu :: proc() -> ^Mmu {
	m, err := new(Mmu)
	if err != nil {
		panic("mmu init failed")
	}

	return m
}

deinit_mmu :: proc(m: ^Mmu) {
	free(m)
}

// entry to MMU loop iteration; return consumed M-cycles
step_mmu :: proc(m: ^Mmu) -> u32 {
	return u32(0)
}

io_read :: proc(m: ^Mmu, addr: u16) -> u8 {
	switch addr {
	case 0xFE_A0 ..= 0xFE_FF:
		// garbage; always return this value
		return u8(0xFF)
	case 0xFF_00:
		// Joypad; check buttons and returns states (pressed or not)
		// TODO: implement
		return u8(0)
	case 0xFF_01 ..= 0xFF_02:
		// Reads serial data bytes or link-cable transfer status flags
		// Bits 1–6 of $FF02 are unused and always read back as 1s (0x7E)
		return m.ioreg[u8(0x02)]

	case 0xFF_04 ..= 0xFF_07:
		// Returns live timer values, such as the current upper bits of the divider counter (DIV),
		// active timer counter (TIMA), timer modulo (TMA), or control settings (TAC)
		// TODO: implement
		return u8(0)
	case 0xFF_10 ..= 0xFF_3F:
		// APU
		// Returns active sound register settings, envelope values, or raw wave pattern RAM data for channels 1 through 4
		// TODO: implement
		return u8(0)
	case 0xFF_40 ..= 0xFF_4B:
		// PPU
		// Reads display control flags (LCDC), current scanline positions (LY), display status modes (STAT),
		// background palette settings (BGP), or scroll positions (SCX, SCY)
		// TODO: implement
		return u8(0)


	case 0xFF_FF:
		// TODO: check if we need IF register separately or does it work
		return m.ie

	case:
		panic("memory address out of range")

	}
}

io_write :: proc(m: ^Mmu, addr: u16, v: u8) {
	switch addr {
	case 0xFE_A0 ..= 0xFE_FF:
	// garbage; always return this value

	case 0xFF_00:
	// TODO: implement

	case 0xFF_01 ..= 0xFF_02:
		// Write to Serial Transfer
		if addr == 0xFF_02 {
			is_bit7_set := ((v >> u8(7)) & 1) == 1
			if is_bit7_set {
				m.ioreg[0x02] = v | 0x7E // mask bits 1-6 to 1 since unused
				m.signal.cflags += {S.SCFlags.SerialWrite}
				// The Serial component starts its internal 512 T-Cycle countdown.
				// Once 512 cycles elapse, Serial updates io_reg[0x02] to clear Bit 7 (SC &= ~0x80) and sets .Serial on the SignalBus.
			}
		} else {
			// write to 0xFF_01 = SB
			m.ioreg[0x01] = v
		}

	case 0xFF_04 ..= 0xFF_07:
	// TODO: implement

	case 0xFF_10 ..= 0xFF_3F:
	// APU
	// TODO: implement

	case 0xFF_40 ..= 0xFF_4B:
	// PPU
	// TODO: implement


	case 0xFF_FF:
	// TODO: check if we need IF register separately or does it work

	case:
		panic("memory address out of range")
	}
}

read_mmu :: proc(m: ^Mmu, addr: u16) -> u8 {
	switch addr {
	case 0x00_00 ..= 0x3F_FF:
		return m.rom[addr] // Bank 0
	case 0x40_00 ..= 0x7F_FF:
		offset := u32(addr - 0x40_00)
		bank_start := u32(m.current_rom_bank) * 0x40_00
		return m.rom[bank_start + offset]
	case 0x80_00 ..= 0x9F_FF:
		return m.vram[addr - 0x80_00]
	case 0xA0_00 ..= 0xBF_FF:
		return m.eram[addr - 0xA0_00]
	case 0xC0_00 ..= 0xDF_FF:
		return m.wram[addr - 0xC0_00]
	case 0xE0_00 ..= 0xFD_FF:
		return m.wram[addr - 0xE0_00] // echo ram; mirror of wram
	case 0xFE_00 ..= 0xFE_9F:
		return m.oam[addr - 0xFE_00]
	case 0xFF_80 ..= 0xFF_FE:
		return m.hram[addr - 0xFF_80]
	case:
		// I/O Register
		return io_read(m, addr)
	}
}


// write_mem :: proc(m: ^Mmu, add: u16, v: u8) {
// 	m.mem[add] = v
// }
