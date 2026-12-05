package components

import "core:math/bits"
JP_UNCOND_CB :: proc(c: ^Cpu) {
	mmu := get_mmu(c.container)
	if c.pending != .JP_UNCOND {
		c.pending = .JP_UNCOND
		return
	} else if !c.imm16_b1_loaded {
		c.imm16_bytes[0] = read_mmu(mmu, c.pc)
		c.imm16_b1_loaded = true
	} else if !c.imm16_b2_loaded {
		c.imm16_bytes[1] = read_mmu(mmu, c.pc)
		c.imm16_b2_loaded = true
	} else {
		addr := (u16(c.imm16_bytes[1]) << 8) | u16(c.imm16_bytes[0])
		c.pc = addr
		unset_decoding16_state(c)
		return
	}

	c.pc += 1
}

POP :: proc(c: ^Cpu, y: u8) {
	mmu := get_mmu(c.container)
	sp := get_register16(c.r, c.r16, Register16.sp)

	if c.pending != .POP {
		c.pending = .POP
		lo := read_mmu(mmu, sp)
		c.imm16_bytes[0] = lo
		c.imm16_b1_loaded = true
		c.decoding_imm16_reg = y >> 1 // p
		set_register16(c.r, c.r16, Register16.sp, sp + 1)
	} else if !c.imm16_b2_loaded {
		hi := read_mmu(mmu, sp)
		c.imm16_bytes[1] = hi
		c.imm16_b2_loaded = true
		set_register16(c.r, c.r16, Register16.sp, sp + 1)
	} else {
		v := (u16(c.imm16_bytes[1]) << 8) | u16(c.imm16_bytes[0])
		if c.decoding_imm16_reg == 3 {
			// af
			set_register16(c.r, c.r16, Register16.af, v & 0xFF_F0)
		} else {
			reg := Register16(c.decoding_imm16_reg)
			set_register16(c.r, c.r16, reg, v)
		}

		unset_decoding16_state(c)
	}

}

PUSH :: proc(c: ^Cpu, y: u8) {
	mmu := get_mmu(c.container)
	sp := get_register16(c.r, c.r16, Register16.sp)

	if c.pending != .PUSH {
		c.pending = .PUSH
		p := y >> 1
		c.decoding_imm16_reg = p
		reg := Register16.af if p == 3 else Register16(p)
		v := get_register16(c.r, c.r16, reg)
		set_register16(c.r, c.r16, Register16.sp, sp - 1)
		sp = get_register16(c.r, c.r16, Register16.sp)
		c.imm16_b1_loaded = true
		write_mmu(mmu, sp, u8(v >> 8))

	} else if !c.imm16_b2_loaded {
		p := c.decoding_imm16_reg
		reg := Register16.af if p == 3 else Register16(p)
		v := get_register16(c.r, c.r16, reg)
		set_register16(c.r, c.r16, Register16.sp, sp - 1)
		sp = get_register16(c.r, c.r16, Register16.sp)
		write_mmu(mmu, sp, u8(v & 0x00_FF))

		unset_decoding16_state(c)
	}
}

CALL_COND :: proc(c: ^Cpu, y: u8) {
	if c.pending == .None {
		switch y {
		case 0:
			if is_flag_set(c, FlagBit.Zero) {
				c.pc += 2
				return
			}
		case 1:
			if !is_flag_set(c, FlagBit.Zero) {
				c.pc += 2
				return
			}
		case 2:
			if is_flag_set(c, FlagBit.Carry) {
				c.pc += 2
				return
			}
		case 3:
			if !is_flag_set(c, FlagBit.Carry) {
				c.pc += 2
				return
			}
		}

		c.pending = .CALL_COND
		c.decoding_imm16_reg = y
		return
	}

	if c.pending == .CALL_COND {
		c.pending = .None
	}

	CALL_UNCOND(c, y)


}

CALL_UNCOND :: proc(c: ^Cpu, y: u8) {
	mmu := get_mmu(c.container)
	sp := get_register16(c.r, c.r16, Register16.sp)

	if c.pending != .CALL_UNCOND {
		// 1st
		c.pending = .CALL_UNCOND
		c.imm16_bytes[0] = read_mmu(mmu, c.pc)
		c.imm16_b1_loaded = true
		c.pc += 1
	} else if !c.imm16_b2_loaded {
		// 2nd
		c.imm16_bytes[1] = read_mmu(mmu, c.pc)
		c.imm16_b2_loaded = true
		c.pc += 1
	} else {
		// * 3rd + 4th
		// * Note: this affects timing; 3 M-cycles for 2 stack ops
		// * and one cycle for setting PC. sync should fix this later
		set_register16(c.r, c.r16, Register16.sp, sp - 1)
		sp = get_register16(c.r, c.r16, Register16.sp)
		write_mmu(mmu, sp, u8(c.pc >> 8))

		set_register16(c.r, c.r16, Register16.sp, sp - 1)
		sp = get_register16(c.r, c.r16, Register16.sp)
		write_mmu(mmu, sp, u8(c.pc & 0x00_FF))

		// set pc
		c.pc = (u16(c.imm16_bytes[1]) << 8) | u16(c.imm16_bytes[0])
		unset_decoding16_state(c)
	}
}

RET_COND :: proc(c: ^Cpu, y: u8) {
	if c.pending == .None {
		switch y {
		case 0:
			if is_flag_set(c, FlagBit.Zero) {
				return
			}
		case 1:
			if !is_flag_set(c, FlagBit.Zero) {
				return
			}
		case 2:
			if is_flag_set(c, FlagBit.Carry) {
				return
			}
		case 3:
			if !is_flag_set(c, FlagBit.Carry) {
				return
			}

		}

		c.pending = .RET_COND
		c.decoding_imm16_reg = y
		return
	}

	mmu := get_mmu(c.container)
	sp := get_register16(c.r, c.r16, Register16.sp)

	if !c.imm16_b1_loaded {
		lo := read_mmu(mmu, sp)
		c.imm16_bytes[0] = lo
		c.imm16_b1_loaded = true
	} else if !c.imm16_b2_loaded {
		hi := read_mmu(mmu, sp + 1)
		c.imm16_bytes[1] = hi
		c.imm16_b2_loaded = true
	} else {
		addr := (u16(c.imm16_bytes[1]) << 8) | u16(c.imm16_bytes[0])
		c.pc = addr
		set_register16(c.r, c.r16, Register16.sp, sp + 2)
		unset_decoding16_state(c)
	}
}

IMM_ALU :: proc(c: ^Cpu, y: u8) {
	if c.pending != .IMM_ALU {
		mmu := get_mmu(c.container)
		c.pending = .IMM_ALU
		c.decoding_imm8_reg = y
		c.imm16_bytes[0] = read_mmu(mmu, c.pc)
		c.pc += 1
		return
	} else {
		switch y {
		case 0:
			IMM_ADD(c)
		case 1:
			IMM_ADC(c)
		case 2:
			IMM_SUB(c)
		case 3:
			IMM_SBC(c)
		case 4:
			IMM_AND(c)
		case 5:
			IMM_XOR(c)
		case 6:
			IMM_OR(c)
		case 7:
			IMM_CP(c)
		}

		unset_decoding16_state(c)
	}
}

// IMM Helpers
IMM_ADD :: proc(c: ^Cpu) {
	v := c.imm16_bytes[0]
	a := get_register8(c.r, Register8.a)

	h := ((a & 0x0F) + (v & 0x0F)) > 0x0F
	sum, overflowed := bits.overflowing_add(a, v)
	set_register8(c.r, Register8.a, sum)
	update_flags(c, sum == 0, false, h, overflowed)
}

IMM_ADC :: proc(c: ^Cpu) {
	low_mask := u8(0x0F)
	a := get_register8(c.r, Register8.a)
	v := c.imm16_bytes[0]

	carry := u8(1) if is_flag_set(c, FlagBit.Carry) else 0
	h := ((a & low_mask) + (v & low_mask) + carry) > low_mask
	full_sum := u16(a) + u16(v) + u16(carry)
	sum := u8(full_sum)

	set_register8(c.r, Register8.a, sum)
	update_flags(c, sum == 0, false, h, full_sum > 0xFF)
}

IMM_SUB :: proc(c: ^Cpu) {
	a := get_register8(c.r, Register8.a)
	v := c.imm16_bytes[0]

	h := (a & 0x0F) < (v & 0x0F)
	diff, overflowed := bits.overflowing_sub(a, v)
	set_register8(c.r, Register8.a, diff)
	update_flags(c, diff == 0, true, h, overflowed)
}

IMM_SBC :: proc(c: ^Cpu) {
	v := c.imm16_bytes[0]
	cy := u8(1) if is_flag_set(c, FlagBit.Carry) else 0
	a := get_register8(c.r, Register8.a)

	h := (a & 0x0F) < ((v & 0x0F) + cy)
	carry := u16(a) < (u16(v) + u16(cy))
	full_diff := u16(a) - u16(v) - u16(cy)
	diff := u8(full_diff)

	set_register8(c.r, Register8.a, diff)
	update_flags(c, diff == 0, true, h, carry)
}

IMM_AND :: proc(c: ^Cpu) {
	v := c.imm16_bytes[0]
	a := get_register8(c.r, Register8.a)
	v &= a

	set_register8(c.r, Register8.a, v)
	update_flags(c, v == 0, false, true, false)
}

IMM_XOR :: proc(c: ^Cpu) {
	a := get_register8(c.r, Register8.a)
	v := c.imm16_bytes[0]
	v ~= a

	set_register8(c.r, Register8.a, v)
	update_flags(c, v == 0, false, false, false)
}

IMM_OR :: proc(c: ^Cpu) {
	a := get_register8(c.r, Register8.a)
	v := c.imm16_bytes[0]
	v |= a

	set_register8(c.r, Register8.a, v)
	update_flags(c, v == 0, false, false, false)
}

IMM_CP :: proc(c: ^Cpu) {
	a := get_register8(c.r, Register8.a)
	v := c.imm16_bytes[0]

	diff := i16(a) - i16(v)
	h := (a & 0x0F) < (v & 0x0F)
	update_flags(c, diff == 0, true, h, a < v)
}

LDH :: proc(c: ^Cpu, y: u8) {
	a := get_register8(c.r, Register8.a)
	mmu := get_mmu(c.container)
	v := read_mmu(mmu, c.pc)
	addr := u16(0xFF_00) + u16(v)
	write_mmu(mmu, addr, a)
	c.pc += 1
}

ADD_SP :: proc(c: ^Cpu, y: u8) {
	mmu := get_mmu(c.container)
	v := read_mmu(mmu, c.pc)
	sp := get_register16(c.r, c.r16, Register16.sp)
	h := ((u8(sp) & 0x0F) + (v & 0x0F)) > 0x0F
	carry := (u16(u8(sp)) + u16(v)) > 0xFF
	sum := u16(i16(sp) + i16(i8(v)))

	set_register16(c.r, c.r16, Register16.sp, sum)
	c.pc += 1
	update_flags(c, false, false, h, carry)
}

LDH_A :: proc(c: ^Cpu, y: u8) {
	mmu := get_mmu(c.container)
	v := read_mmu(mmu, c.pc)
	addr := u16(0xFF_00) + u16(v)
	new_a := read_mmu(mmu, addr)
	set_register8(c.r, Register8.a, new_a)
	c.pc += 1
}

LD_HL :: proc(c: ^Cpu, y: u8) {
	mmu := get_mmu(c.container)
	v := read_mmu(mmu, c.pc)
	sp := get_register16(c.r, c.r16, Register16.sp)
	h := ((u8(sp) & 0x0F) + (v & 0x0F)) > 0x0F
	carry := (u16(u8(sp)) + u16(v)) > 0xFF

	sum := u16(i16(sp) + i16(i8(v)))
	set_register16(c.r, c.r16, Register16.hl, sum)
	update_flags(c, false, false, h, carry)
	c.pc += 1
}

RET :: proc(c: ^Cpu) {
	mmu := get_mmu(c.container)
	sp := get_register16(c.r, c.r16, Register16.sp)

	if c.pending != .RET {
		c.pending = .RET
		lo := read_mmu(mmu, sp)
		c.imm16_bytes[0] = lo
		set_register16(c.r, c.r16, Register16.sp, sp + 1)
	} else {
		hi := read_mmu(mmu, sp)
		addr := (u16(hi) << 8) | u16(c.imm16_bytes[0])
		c.pc = addr
		set_register16(c.r, c.r16, Register16.sp, sp + 1)

		unset_decoding16_state(c)
	}
}

RETI :: proc(c: ^Cpu) {
	if c.pending != .RETI {
		c.pending = .None
		RET(c)
		c.pending = .RETI
	} else {
		c.pending = .RET
		RET(c)
		c.ime = true

		unset_decoding16_state(c)
	}
}

JP_HL :: proc(c: ^Cpu) {
	hl := get_register16(c.r, c.r16, Register16.hl)
	c.pc = hl
}

LD_SP_HL :: proc(c: ^Cpu, y: u8) {
	hl := get_register16(c.r, c.r16, Register16.hl)
	set_register16(c.r, c.r16, Register16.sp, hl)
}

JP_COND :: proc(c: ^Cpu, y: u8) {
	if c.pending == .None {
		switch y {
		case 0:
			if is_flag_set(c, FlagBit.Zero) {
				c.pc += 2
				return
			}
		case 1:
			if !is_flag_set(c, FlagBit.Zero) {
				c.pc += 2
				return
			}
		case 2:
			if is_flag_set(c, FlagBit.Carry) {
				c.pc += 2
				return
			}
		case 3:
			if !is_flag_set(c, FlagBit.Carry) {
				c.pc += 2
				return
			}
		}

		c.pending = .JP_COND
		c.decoding_imm16_reg = y
		return
	}

	mmu := get_mmu(c.container)
	if !c.imm16_b1_loaded {
		c.imm16_bytes[0] = read_mmu(mmu, c.pc)
		c.pc += 1
		c.imm16_b1_loaded = true
	} else if !c.imm16_b2_loaded {
		c.imm16_bytes[1] = read_mmu(mmu, c.pc)
		c.pc += 1
		c.imm16_b2_loaded = true
	} else {
		addr := (u16(c.imm16_bytes[1]) << 8) | u16(c.imm16_bytes[0])
		c.pc = addr

		unset_decoding16_state(c)
	}
}

LD_C_A :: proc(c: ^Cpu, y: u8) {
	reg_c := get_register8(c.r, Register8.c)
	addr := u16(0xFF_00) + u16(reg_c)
	a := get_register8(c.r, Register8.a)
	mmu := get_mmu(c.container)
	write_mmu(mmu, addr, a)
}

LD_IMM16_A :: proc(c: ^Cpu, y: u8) {
	mmu := get_mmu(c.container)
	if c.pending != .LD_IMM16_A {
		c.pending = .LD_IMM16_A
		c.imm16_bytes[0] = read_mmu(mmu, c.pc)
		c.imm16_b1_loaded = true
		c.pc += 1
	} else if !c.imm16_b2_loaded {
		c.imm16_b2_loaded = true
		c.imm16_bytes[1] = read_mmu(mmu, c.pc)
		c.pc += 1
	} else {
		addr := (u16(c.imm16_bytes[1]) << 8) | u16(c.imm16_bytes[0])
		a := get_register8(c.r, Register8.a)
		write_mmu(mmu, addr, a)

		unset_decoding16_state(c)
	}
}

LD_A_C :: proc(c: ^Cpu, y: u8) {
	reg_c := get_register8(c.r, Register8.c)
	addr := u16(0xFF_00) + u16(reg_c)
	mmu := get_mmu(c.container)
	new_a := read_mmu(mmu, addr)
	set_register8(c.r, Register8.a, new_a)
}

LD_A_IMM16 :: proc(c: ^Cpu, y: u8) {
	mmu := get_mmu(c.container)
	if c.pending != .LD_A_IMM16 {
		c.pending = .LD_A_IMM16
		c.imm16_bytes[0] = read_mmu(mmu, c.pc)
		c.imm16_b1_loaded = true
		c.pc += 1
	} else if !c.imm16_b2_loaded {
		c.imm16_b2_loaded = true
		c.imm16_bytes[1] = read_mmu(mmu, c.pc)
		c.pc += 1
	} else {
		addr := (u16(c.imm16_bytes[1]) << 8) | u16(c.imm16_bytes[0])
		new_a := read_mmu(mmu, addr)
		set_register8(c.r, Register8.a, new_a)

		unset_decoding16_state(c)
	}
}

DI :: proc(c: ^Cpu) {
	c.ime = false
	c.pending_ime = false // cancel any pending EI (EI; DI must not enable interrupts)
}

EI :: proc(c: ^Cpu) {
	c.pending_ime = true
}

RST :: proc(c: ^Cpu, y: u8) {
	mmu := get_mmu(c.container)
	sp := get_register16(c.r, c.r16, Register16.sp)
	if c.pending != .RST {
		c.pending = .RST
		c.decoding_imm16_reg = y

	} else if !c.imm16_b1_loaded {
		c.imm16_b1_loaded = true
		set_register16(c.r, c.r16, Register16.sp, sp - 1)
		sp = get_register16(c.r, c.r16, Register16.sp)
		write_mmu(mmu, sp, u8(c.pc >> 8))

	} else if !c.imm16_b2_loaded {
		c.imm16_b2_loaded = true
		set_register16(c.r, c.r16, Register16.sp, sp - 1)
		sp = get_register16(c.r, c.r16, Register16.sp)
		write_mmu(mmu, sp, u8(c.pc & 0x00_FF))

	} else {
		c.pc = u16(y) * 8

		unset_decoding16_state(c)
	}
}
