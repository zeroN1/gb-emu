package components

JP_UNCOND_CB :: proc(c: ^Cpu) {
	mmu := get_mmu(c.container)
	if c.pending != .JP {
		c.pending = .JP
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
