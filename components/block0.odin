package components

import "core:math/bits"
import Sys "../system"

SpecialCmds :: enum u8 {
	rlca = 0,
	rrca,
	rla,
	rra,
	daa,
	cpl,
	scf,
	ccf,
}

/*
	Checks the jump condition for conditional jump
*/
check_jump_condition :: proc(c: ^Cpu, y: u8) -> bool {
	switch y {
	case 4:
		return is_flag_set(c, FlagBit.Zero) == false
	case 5:
		return is_flag_set(c, FlagBit.Zero) == true
	case 6:
		return is_flag_set(c, FlagBit.Carry) == false
	case 7:
		return is_flag_set(c, FlagBit.Carry) == true
	case:
		panic("unknown jump condition")
	}
}

/* 
	Unsets the decoding flags and cache
*/
unset_decoding16_state :: proc(c: ^Cpu) {
	c.pending = PendingOp.None
	c.decoding_imm16_reg = 0
	c.imm16_b1_loaded = false
	c.imm16_b2_loaded = false
	c.imm16_bytes = {0, 0}
}

/*
	Does not perform any op or flag update
	Just increments pc. PC overflow and wrap around
	is okay.
	TODO: 
		- Note: takes 4 T-Cycles (1 M-cycle); consider later to timing delays
*/
NOP :: proc(c: ^Cpu) {
	// step_cpu's fetch already advanced PC past this 1-byte instruction
}

/*
	Increments an 8-bit register (or memory at HL) and updates flags
*/
INCR :: proc(c: ^Cpu, reg: Register8) {
	mmu := get_mmu(c.container)
	old := get_register8_or_hl(c, mmu, reg)
	old_c := is_flag_set(c, FlagBit.Carry)
	half_carry := (old & 0x0F) == 0x0F
	new_v := old + 1
	set_register8_or_hl(c, mmu, reg, new_v)
	update_flags(c, new_v == 0, false, half_carry, old_c)
}

/*
	Decrements an 8-bit register (or memory at HL) and updates flags
*/
DECR :: proc(c: ^Cpu, reg: Register8) {
	mmu := get_mmu(c.container)
	old := get_register8_or_hl(c, mmu, reg)
	new_v := old - 1
	old_c := is_flag_set(c, FlagBit.Carry)
	half_borrow := (old & 0x0F) == 0x00
	set_register8_or_hl(c, mmu, reg, new_v)
	update_flags(c, new_v == 0, true, half_borrow, old_c)
}

/*
	Increments a 16-bit register
*/
INC_RR :: proc(c: ^Cpu, reg: Register16) {
	new_v := get_register16(c.r, c.r16, reg) + 1
	set_register16(c.r, c.r16, reg, new_v)
}

/*
	Decrements a 16-bit register
*/
DEC_RR :: proc(c: ^Cpu, reg: Register16) {
	new_v := get_register16(c.r, c.r16, reg) - 1
	set_register16(c.r, c.r16, reg, new_v)
}


/*
	Stop cpu execution cycle. Reads one more byte in the immediate
	cycle before going to sleep. Only joypad interrupts wakes cpu
*/
STOP :: proc(c: ^Cpu) {
	if !c.stopped && !c.stop_read_next {
		c.stop_read_next = true
	}
}

/*
	Conditional relative jump of PC.
	Returns extra T-cycles beyond the fetch: 8 (taken) or 4 (not taken).
*/
JR_COND :: proc(c: ^Cpu, y: u8) -> u32 {
	cond := check_jump_condition(c, y)
	mmu := get_mmu(c.container)
	next_byte := read_mmu(mmu, c.pc)
	c.pc += 1
	if cond {
		signed := i8(next_byte)
		c.pc = u16(i16(c.pc) + i16(signed))
		return Sys.C_1M * 2 // taken: 3 M-cycles total
	}
	return Sys.C_1M // not taken: 2 M-cycles total
}

/*
	Unconditional relative jump of PC
*/
JR_UNCOND :: proc(c: ^Cpu) {
	mmu := get_mmu(c.container)
	next_byte := read_mmu(mmu, c.pc)
	c.pc += 1 // advance past the operand byte
	signed := i8(next_byte)
	c.pc = u16(i16(c.pc) + i16(signed))
}

/*
	Load
*/
LD_RR :: proc(c: ^Cpu, y: u8) {
	if c.pending != .LD_RR {
		c.pending = PendingOp.LD_RR
		c.decoding_imm16_reg = y >> 1
		return
	} else {
		mmu := get_mmu(c.container)
		if !c.imm16_b1_loaded {
			c.imm16_bytes[0] = read_mmu(mmu, c.pc)
			c.imm16_b1_loaded = true
		} else {
			c.imm16_bytes[1] = read_mmu(mmu, c.pc)
			c.imm16_b2_loaded = true
		}
	}

	c.pc += 1
}

/*
	Add a 16-bit register to HL
*/
ADD_HL :: proc(c: ^Cpu, y: u8) {
	reg := y >> 1
	v := get_register16(c.r, c.r16, Register16(reg))
	hl_v := get_register16(c.r, c.r16, Register16.hl)

	half_carry := (hl_v & 0x0F_FF) + (v & 0x0F_FF) > 0x0F_FF
	sum, did_overflow := bits.overflowing_add(v, hl_v)
	set_register16(c.r, c.r16, Register16.hl, sum)

	z := true if is_flag_set(c, FlagBit.Zero) else false
	update_flags(c, z, false, half_carry, did_overflow)
}

/*
	Rotate A left
*/
RLCA :: proc(c: ^Cpu) {
	v := get_register8(c.r, Register8.a)
	b7 := v & 0x80
	v = (v << 1) | (b7 >> 7)
	set_register8(c.r, Register8.a, v)
	update_flags(c, false, false, false, b7 != 0)
}

/*
	Rotate A right circular (bit 0 → carry and bit 7)
*/
RRCA :: proc(c: ^Cpu) {
	v := get_register8(c.r, Register8.a)
	b0 := v & 0x01
	v = (v >> 1) | (b0 << 7)
	set_register8(c.r, Register8.a, v)
	update_flags(c, false, false, false, b0 != 0)
}

RLA :: proc(c: ^Cpu) {
	old_carry := u8(0x01) if is_flag_set(c, FlagBit.Carry) else u8(0x00)
	v := get_register8(c.r, Register8.a)
	b7 := v & 0x80
	v = (v << 1) | old_carry
	set_register8(c.r, Register8.a, v)
	update_flags(c, false, false, false, b7 != 0)
}

RRA :: proc(c: ^Cpu) {
	old_carry := u8(0x01) if is_flag_set(c, FlagBit.Carry) else u8(0x00)
	v := get_register8(c.r, Register8.a)
	b0 := v & 0x01
	v = (v >> 1) | (old_carry << 7)
	set_register8(c.r, Register8.a, v)
	update_flags(c, false, false, false, b0 != 0)
}

DAA :: proc(c: ^Cpu) {
	n := u8(0) if !is_flag_set(c, FlagBit.Subtraction) else 1
	h := u8(0) if !is_flag_set(c, FlagBit.HalfCarry) else 1
	carry := u8(0) if !is_flag_set(c, FlagBit.Carry) else 1
	v := get_register8(c.r, Register8.a)
	new_v := v
	did_carry := false

	if n == 0 {
		// add: high correction first (Pan Docs order), then low on updated value
		if carry == 1 || v > 0x99 {
			new_v += 0x60
			did_carry = true
		}
		if h == 1 || (new_v & 0x0F) > 9 {
			new_v += 0x06
		}
	} else {
		// sub: only adjust when flag was set
		if carry == 1 {
			new_v -= 0x60
			did_carry = true
		}
		if h == 1 {
			new_v -= 0x06
		}
	}

	set_register8(c.r, Register8.a, new_v)
	update_flags(c, new_v == 0, n == 1, false, did_carry)
}

CPL :: proc(c: ^Cpu) {
	v := get_register8(c.r, Register8.a)
	v = ~v
	set_register8(c.r, Register8.a, v)
	z := false if !is_flag_set(c, FlagBit.Zero) else true
	carry := false if !is_flag_set(c, FlagBit.Carry) else true
	update_flags(c, z, true, true, carry)
}

SCF :: proc(c: ^Cpu) {
	z := false if !is_flag_set(c, FlagBit.Zero) else true
	update_flags(c, z, false, false, true)
}

CCF :: proc(c: ^Cpu) {
	carry := false if !is_flag_set(c, FlagBit.Carry) else true
	z := false if !is_flag_set(c, FlagBit.Zero) else true
	carry = !carry
	update_flags(c, z, false, false, carry)
}

LD_SP :: proc(c: ^Cpu) {
	if c.pending != .LD_SP {
		c.pending = PendingOp.LD_SP
		return
	}

	mmu := get_mmu(c.container)
	if !c.imm16_b1_loaded {
		c.imm16_bytes[0] = read_mmu(mmu, c.pc)
		c.imm16_b1_loaded = true
	} else {
		c.imm16_bytes[1] = read_mmu(mmu, c.pc)
		c.imm16_b2_loaded = true
	}

	c.pc += 1
}
