
package components

import "core:time"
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

	Address Range     | Hardware Owner       | Delegate Read/Write? | Handling Strategy
	-------------------------------------------------------------------------------------------------------
	$0000–$7FFF       | Cartridge / MBC      | YES                  | Reads fetch from ROM; Writes route to MBC registers
	$8000–$9FFF       | PPU                  | YES                  | Reads/Writes access VRAM (Gated by PPU LCD mode)
	$A000–$BFFF       | Cartridge / MBC      | YES                  | Reads/Writes access External RAM (Gated by RAM enable)
	$C000–$DFFF       | MMU                  | NO                   | Managed natively by MMU (Main WRAM)
	$E000–$FDFF       | MMU                  | NO                   | Redirected internally to WRAM ($C000–$DDFF)
	$FE00–$FE9F       | PPU                  | YES                  | Reads/Writes access OAM (Gated by OAM Search / DMA)
	$FEA0–$FEFF       | MMU                  | NO                   | Reserved/Unmapped (Reads return $FF; Writes ignored)
	$FF00–$FF7F       | Dedicated I/O Regs   | YES                  | Route to Joypad, Timer, APU, PPU, Serial
	$FF80–$FFFE       | MMU                  | NO                   | Managed natively by MMU (HRAM)
	$FFFF             | CPU / Signal Bus     | NO (or CPU)          | Interrupt Enable Register (IE)

*/


import Sys "../system"

MAX_ROM_SIZE :: 1024 * 1024 * 2 // 2MB

Mmu :: struct {
	boot_rom:         [256]u8, // always fixed size; for dmg_boot.bin
	game_rom:         [MAX_ROM_SIZE]u8, // this can vary based on games from 512KB all the way upto 8MB
	vram:             [8_192]u8, // 8KB video ram (unified 6KB and 2KB)
	eram:             [8_192]u8, // 8KB external ram for cartridge
	wram:             [8_192]u8, // unified 8KB work RAM (Bank 0 and Bank 1)
	oam:              [160]u8,
	hram:             [127]u8,
	ie:               u8, // interupt enable bitmask
	current_rom_bank: u16,
	container:        ^Sys.Container,
	// TODO: add apu, ppu, io(joypad),
	// TODO: $FF50 is the hardware register which is used by Boot ROM to signal
	// TODO: checks passed and to load from Game ROM; decide whether to add this here or not
}

init_mmu :: proc(container: ^Sys.Container) -> ^Mmu {
	m, err := new(Mmu)
	if err != nil {
		panic("mmu init failed")
	}

	m.container = container
	container.mmu = m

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
	case 0xFE_00 ..= 0xFE_9F:
		return m.oam[addr - u16(0xFE_00)]

	case 0xFE_A0 ..= 0xFE_FF:
		// garbage; always return this value
		return u8(0xFF)

	case 0xFF_00:
		// Joypad; check buttons and returns states (pressed or not)
		jpad := get_joypad(m.container)
		return read_joypad(jpad)

	case 0xFF_01:
		// TODO: delegate to read_serialtransfer
		// return m.ioreg[u8(0x01)] // SB
		return u8(0)

	case 0xFF_02:
		// TODO: delegate to read_serialtransfer
		// return m.ioreg[u8(0x02)] // SC
		return u8(0)

	case 0xFF_04 ..= 0xFF_07:
		// Timer Registers (DIV, TIMA, TMA, TAC)
		t := get_timer(m.container)
		// TODO: delegate to read_timer
		return get_div(t)

	case 0xFF_0F:
		signal := get_signalbus(m.container)
		return 0xE0 | (signal.iflag & 0x1F)

	case 0xFF10 ..= 0xFF_3F:
		// APU
		apu := get_apu(m.container)
		return read_apu(apu, addr)

	case 0xFF_40 ..= 0xFF_4B:
		// PPU & LCD controls
		// TODO: delegate to read_ppu
		return u8(0xFF)

	case 0xFF_4C ..= 0xFF_7F:
		// unmapped
		return u8(0xFF)

	case 0xFF_80 ..= 0xFF_FE:
		// hram
		return m.hram[addr - u16(0xFF_80)]

	case 0xFF_FF:
		return m.ie // IE

	case:
		return u8(0xFF)

	}
}

io_write :: proc(m: ^Mmu, addr: u16, v: u8) {
	switch addr {
	case 0xFF_00:
		jpad := get_joypad(m.container)
		write_joypad(jpad, v)
	//TODO: gb must check signal and set IF flag accordingly
	case 0xFF_04:
		timer := get_timer(m.container)
		reset_div_ic(timer)

	case 0xFF_05:
	// TIMA Timer Counter

	case 0xFF_06:
	// TMA (Timer Modulo)

	case 0xFF_07:
		// TAC
		timer := get_timer(m.container)
		write_tac(timer, v)

	case 0xFF_0F:
		// IF (Interrupt Flag)
		signal := get_signalbus(m.container)
		new_v := v & u8(0x1F) // set the lower 5 bits
		signal.iflag = new_v

	case 0xFF10 ..= 0xFF_3F:
		// APU
		apu := get_apu(m.container)
		write_apu(apu, addr, v)

	case:
		panic("memory address out of range")
	}
}

read_mmu :: proc(m: ^Mmu, addr: u16) -> u8 {
	switch addr {
	case 0x00_00 ..= 0x3F_FF:
		return m.game_rom[addr] // Bank 0
	case 0x40_00 ..= 0x7F_FF:
		offset := u32(addr - 0x40_00)
		bank_start := u32(m.current_rom_bank) * 0x40_00
		return m.game_rom[bank_start + offset]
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


write_mmu :: proc(m: ^Mmu, addr: u16, v: u8) {
	switch addr {
	case 0x00_00 ..= 0x3F_FF:
		m.game_rom[addr] = v
	case 0x40_00 ..= 0x7F_FF:
		offset := u32(addr - 0x40_00)
		bank_start := u32(m.current_rom_bank) * 0x40_00
		m.game_rom[bank_start + offset] = v
	case 0x80_00 ..= 0x9F_FF:
		m.vram[addr - 0x80_00] = v
	case 0xA0_00 ..= 0xBF_FF:
		m.eram[addr - 0xA0_00] = v
	case 0xC0_00 ..= 0xDF_FF:
		m.wram[addr - 0xC0_00] = v
	case 0xE0_00 ..= 0xFD_FF:
		m.wram[addr - 0xE0_00] = v
	case 0xFE_00 ..= 0xFE_9F:
		m.oam[addr - 0xFE_00] = v
	case 0xFF_80 ..= 0xFF_FE:
		m.hram[addr - 0xFF_80] = v
	case:
		io_write(m, addr, v)
	}
}
