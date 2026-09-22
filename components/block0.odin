package components

/*
	Does not perform any op or flag update
	Just increments pc. PC overflow and wrap around
	is okay.
	TODO: 
		- Note: takes 4 T-Cycles (1 M-cycle); consider later to timing delays
*/
NOP :: proc(c: ^Cpu) {
	inc_pc(c)
}

/*
	Increments an 8-bit register and update flags
*/
INCR :: proc(c: ^Cpu, reg: Register8) {
	old := get_register8(c.r, reg)
	old_c := true if is_flag_set(c, FlagBit.Carry) else false
	half_carry := (old & 0x0F) == 0x0F

	set_register8(c.r, reg, old + 1)
	new_v := get_register8(c.r, reg)

	update_flags(c, new_v == 0, false, half_carry, old_c)
}

/*
	Decrements an 8-bit register and update flags
*/
DECR :: proc(c: ^Cpu, reg: Register8) {
	old := get_register8(c.r, reg)
	new_v := old - 1
	old_c := true if is_flag_set(c, FlagBit.Carry) else false
	half_borrow := ((old & 0x0F) == 0x00)

	set_register8(c.r, reg, new_v)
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
