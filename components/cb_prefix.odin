package components

get_register8_or_hl :: proc(c: ^Cpu, mmu: ^Mmu, reg: Register8) -> u8 {
	if reg == Register8.hl {
		return read_mmu(mmu, get_register16(c.r, c.r16, Register16.hl))
	} else {
		return get_register8(c.r, reg)
	}
}

set_register8_or_hl :: proc(c: ^Cpu, mmu: ^Mmu, reg: Register8, v: u8) {
	if reg == Register8.hl {
		addr := get_register16(c.r, c.r16, .hl)
		write_mmu(mmu, addr, v)
	} else {
		set_register8(c.r, reg, v)
	}
}

CB_RLC :: proc(c: ^Cpu, z: u8) {
	mmu := get_mmu(c.container)
	reg := Register8(z)
	v := get_register8_or_hl(c, mmu, reg)
	b7 := v & 0x80

	v = (v << 1) | (b7 >> 7)
	set_register8_or_hl(c, mmu, reg, v)
	update_flags(c, v == 0, false, false, b7 != 0)
}

CB_RRC :: proc(c: ^Cpu, z: u8) {
	mmu := get_mmu(c.container)
	reg := Register8(z)
	v := get_register8_or_hl(c, mmu, reg)
	b0 := v & 0x01

	v = (v >> 1) | (b0 << 7)
	set_register8_or_hl(c, mmu, reg, v)
	update_flags(c, v == 0, false, false, b0 != 0)
}

CB_RL :: proc(c: ^Cpu, z: u8) {
	mmu := get_mmu(c.container)
	reg := Register8(z)
	v := get_register8_or_hl(c, mmu, reg)
	b7 := v & 0x80
	old_carry := u8(1) if is_flag_set(c, FlagBit.Carry) else 0

	v = (v << 1) | old_carry
	set_register8_or_hl(c, mmu, reg, v)
	update_flags(c, v == 0, false, false, b7 != 0)
}

CB_RR :: proc(c: ^Cpu, z: u8) {
	mmu := get_mmu(c.container)
	reg := Register8(z)
	v := get_register8_or_hl(c, mmu, reg)
	b0 := v & 0x01
	old_carry := u8(1) if is_flag_set(c, FlagBit.Carry) else 0

	v = (v >> 1) | (old_carry << 7)
	set_register8_or_hl(c, mmu, reg, v)
	update_flags(c, v == 0, false, false, b0 != 0)
}

CB_SLA :: proc(c: ^Cpu, z: u8) {
	mmu := get_mmu(c.container)
	reg := Register8(z)
	v := get_register8_or_hl(c, mmu, reg)
	b7 := v & 0x80

	v = v << 1
	set_register8_or_hl(c, mmu, reg, v)
	update_flags(c, v == 0, false, false, b7 != 0)
}

CB_SRA :: proc(c: ^Cpu, z: u8) {
	mmu := get_mmu(c.container)
	reg := Register8(z)
	v := get_register8_or_hl(c, mmu, reg)
	b0 := v & 0x01
	b7 := v & 0x80

	v = (v >> 1) | b7
	set_register8_or_hl(c, mmu, reg, v)
	update_flags(c, v == 0, false, false, b0 != 0)
}

CB_SWAP :: proc(c: ^Cpu, z: u8) {
	mmu := get_mmu(c.container)
	reg := Register8(z)
	v := get_register8_or_hl(c, mmu, reg)
	lo := v & 0x0F
	hi := (v >> 4) & 0x0F

	v = (lo << 4) | hi
	set_register8_or_hl(c, mmu, reg, v)
	update_flags(c, v == 0, false, false, false)
}

CB_SRL :: proc(c: ^Cpu, z: u8) {
	mmu := get_mmu(c.container)
	reg := Register8(z)
	v := get_register8_or_hl(c, mmu, reg)
	b0 := v & 0x01

	v = v >> 1
	set_register8_or_hl(c, mmu, reg, v)
	update_flags(c, v == 0, false, false, b0 != 0)
}

CB_BIT :: proc(c: ^Cpu, y: u8, z: u8) {
	mmu := get_mmu(c.container)
	reg := Register8(z)
	v := get_register8_or_hl(c, mmu, reg)
	by := (v >> y) & 1
	carry := true if is_flag_set(c, FlagBit.Carry) else false

	update_flags(c, by == 0, false, true, carry)
}

CB_RES :: proc(c: ^Cpu, y: u8, z: u8) {
	mmu := get_mmu(c.container)
	reg := Register8(z)
	v := get_register8_or_hl(c, mmu, reg)
	v = v & ~(u8(1) << y)
	set_register8_or_hl(c, mmu, reg, v)
}

CB_SET :: proc(c: ^Cpu, y: u8, z: u8) {
	mmu := get_mmu(c.container)
	reg := Register8(z)
	v := get_register8_or_hl(c, mmu, reg)
	v = v | (u8(1) << y)
	set_register8_or_hl(c, mmu, reg, v)
}
