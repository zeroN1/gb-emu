package components

import "core:math/bits"

ADD :: proc(c: ^Cpu, src: Register8) {
	low_mask := u8(0xF)
	value := get_register8(c.r, src)
	a_val := get_register8(c.r, Register8.a)

	// Extract nibbles and check if lower addition overflows 4 bits
	half_carry := ((a_val & 0x0F) + (value & 0x0F)) > 0x0F

	sum, overflowed := bits.overflowing_add(a_val, value)
	set_register8(c.r, Register8.a, sum)
	update_flags(c, sum == 0, false, half_carry, overflowed)
}

ADC :: proc(c: ^Cpu, src: Register8) {
	low_mask := u8(0xF)
	a := get_register8(c.r, Register8.a)
	value := get_register8(c.r, src)

	carry := u8(1) if is_flag_set(c, FlagBit.Carry) else u8(0)
	h := ((a & low_mask) + (value & low_mask) + carry) > low_mask

	full_sum := u16(a) + u16(value) + u16(carry)
	sum := u8(full_sum)

	set_register8(c.r, Register8.a, sum)
	update_flags(c, sum == 0, false, h, full_sum > 0xFF)
}

SUB :: proc(c: ^Cpu, src: Register8) {
	value := get_register8(c.r, src)
	h := (get_register8(c.r, Register8.a) & 0xF) < (value & 0xF)


	diff, overflowed := bits.overflowing_sub(get_register8(c.r, Register8.a), value)
	set_register8(c.r, Register8.a, diff)
	update_flags(c, diff == 0, true, h, overflowed)
}

SBC :: proc(c: ^Cpu, src: Register8) {
	value := get_register8(c.r, src)
	cy := u8(1) if is_flag_set(c, FlagBit.Carry) else u8(0)
	a := get_register8(c.r, Register8.a)

	h := (a & 0x0F) < ((value & 0x0F) + cy)
	// Promoting to u16 prevents any 8-bit wrap-around issues before the comparison
	carry := u16(a) < (u16(value) + u16(cy))

	full_diff := u16(a) - u16(value) - u16(cy)
	diff := u8(full_diff)

	set_register8(c.r, Register8.a, diff)
	update_flags(c, diff == 0, true, h, carry)
}

AND :: proc(c: ^Cpu, tgt: Register8) {
	v := get_register8(c.r, Register8.a) & get_register8(c.r, tgt)
	set_register8(c.r, Register8.a, v)

	update_flags(c, v == 0, false, true, false)
}

XOR :: proc(c: ^Cpu, tgt: Register8) {
	v := get_register8(c.r, Register8.a) ~ get_register8(c.r, tgt)
	set_register8(c.r, Register8.a, v)

	update_flags(c, v == 0, false, false, false)
}

OR :: proc(c: ^Cpu, tgt: Register8) {
	v := get_register8(c.r, Register8.a) | get_register8(c.r, tgt)
	set_register8(c.r, Register8.a, v)

	update_flags(c, v == 0, false, false, false)
}

CP :: proc(c: ^Cpu, tgt: Register8) {
	val := get_register8(c.r, tgt)
	cp_val(c, val)
}
