package components_test

import Comp "../../components"
import Sys "../../system"
import "core:fmt"
import "core:log"
import T "core:testing"

// helpers
get_bool_str :: proc(cond: bool) -> string {
	return "true" if cond else "false"
}

check_flags :: proc(t: ^T.T, f: ^Comp.Flags, e_z: bool, e_n: bool, e_h: bool, e_c: bool) {
	T.expect(t, f.zero == e_z, fmt.tprintf("expected Z flag to be %s", get_bool_str(e_z)))
	T.expect(t, f.subtraction == e_n, fmt.tprintf("expected N flag to be %s", get_bool_str(e_n)))
	T.expect(t, f.half_carry == e_h, fmt.tprintf("expected H flag to be %s", get_bool_str(e_h)))
	T.expect(t, f.carry == e_c, fmt.tprintf("expected C flag to be %s", get_bool_str(e_c)))
}

reset_reg8_flags :: proc(c: ^Comp.Cpu, reg: Comp.Register8) {
	reset := u8(0x00)
	Comp.set_register8(c.r, Comp.Register8.a, reset)
	Comp.set_register8(c.r, reg, reset)
	Comp.update_flags(c, false, false, false, false)
}

@(test)
test_blk2_add :: proc(t: ^T.T) {
	log.info("testing block 2 ADD instructions")

	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	T.expect(t, c.r.f == 0, "expected flag to be 0 after init")

	flags: Comp.Flags


	// simple case
	Comp.set_register8(c.r, Comp.Register8.a, 0x12)
	Comp.set_register8(c.r, Comp.Register8.b, 0x20)
	Comp.ADD(c, Comp.Register8.b)
	Comp.get_flags(c, &flags)

	check_flags(t, &flags, false, false, false, false)

	reset_reg8_flags(c, Comp.Register8.b)

	// boundary (zero result)
	Comp.set_register8(c.r, Comp.Register8.a, 0x00)
	Comp.set_register8(c.r, Comp.Register8.b, 0x00)
	Comp.ADD(c, Comp.Register8.b)
	Comp.get_flags(c, &flags)

	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == 0, "expected register a to be 0")
	check_flags(t, &flags, true, false, false, false)

	reset_reg8_flags(c, Comp.Register8.b)

	// half-carry
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x0F))
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x01))
	Comp.ADD(c, Comp.Register8.b)
	Comp.get_flags(c, &flags)

	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x10), "expected a to be 0x10")
	check_flags(t, &flags, false, false, true, false)

	reset_reg8_flags(c, Comp.Register8.b)

	// overflow/full-carry
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xF0))
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x10))
	Comp.ADD(c, Comp.Register8.b)
	Comp.get_flags(c, &flags)

	T.expect(
		t,
		Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00),
		"expected a to be 0 after overflow",
	)
	check_flags(t, &flags, true, false, false, true)

	reset_reg8_flags(c, Comp.Register8.b)

	// edge case (both H and C set)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x01))
	Comp.ADD(c, Comp.Register8.b)
	Comp.get_flags(c, &flags)

	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, false, true, true)

	reset_reg8_flags(c, Comp.Register8.b)
}

@(test)
test_blk2_adc :: proc(t: ^T.T) {
	log.info("testing block 2 ADC instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	flags: Comp.Flags
	Comp.get_flags(c, &flags)

	// simple case (carry = 0)
	check_flags(t, &flags, false, false, false, false)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x20))
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x15))
	Comp.ADC(c, Comp.Register8.b)
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x35), "expected a to be 0x35")
	check_flags(t, &flags, false, false, false, false)

	reset_reg8_flags(c, Comp.Register8.b)

	// simple case (carry = 1)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x20))
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x15))
	Comp.set_flag_bit(c, Comp.FlagBit.Carry)
	Comp.ADC(c, Comp.Register8.b)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x36), "expected a to be 0x36")
	check_flags(t, &flags, false, false, false, false)

	reset_reg8_flags(c, Comp.Register8.b)

	// boundary case (exact 0 result with carry = 0)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x00))
	Comp.ADC(c, Comp.Register8.b)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, false, false, false)

	reset_reg8_flags(c, Comp.Register8.b)

	// overflow (carry = 1)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x00))
	Comp.set_flag_bit(c, Comp.FlagBit.Carry)
	Comp.ADC(c, Comp.Register8.b)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, false, true, true)

	reset_reg8_flags(c, Comp.Register8.b)

	// half-carry (carry = 0)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x0F))
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x01))
	Comp.ADC(c, Comp.Register8.b)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x10), "expected a to be 0x10")
	check_flags(t, &flags, false, false, true, false)

	reset_reg8_flags(c, Comp.Register8.b)

	// half-carry (carry = 1)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x0F))
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x00))
	Comp.set_flag_bit(c, Comp.FlagBit.Carry)
	Comp.ADC(c, Comp.Register8.b)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x10), "expected a to be 0x10")
	check_flags(t, &flags, false, false, true, false)

	reset_reg8_flags(c, Comp.Register8.b)

	// boundary before half-carry (nibble sum = 15)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x0E))
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x01))
	Comp.ADC(c, Comp.Register8.b)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x0F))
	check_flags(t, &flags, false, false, false, false)

	reset_reg8_flags(c, Comp.Register8.b)

	// full carry (carry = 0)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x80))
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x80))
	Comp.ADC(c, Comp.Register8.b)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00))
	check_flags(t, &flags, true, false, false, true)

	reset_reg8_flags(c, Comp.Register8.b)

	// fully carry (carry = 1)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFE))
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x01))
	Comp.set_flag_bit(c, Comp.FlagBit.Carry)
	Comp.ADC(c, Comp.Register8.b)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, false, true, true)

	reset_reg8_flags(c, Comp.Register8.b)

	// double overflow (both H and C set)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x8F))
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x70))
	Comp.set_flag_bit(c, Comp.FlagBit.Carry)
	Comp.ADC(c, Comp.Register8.b)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, false, true, true)

	reset_reg8_flags(c, Comp.Register8.b)
}

@(test)
test_blk2_sub :: proc(t: ^T.T) {
	log.info("testing block 2 SUB instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	a := Comp.Register8.a
	tgt := Comp.Register8.e
	flags: Comp.Flags

	// simple case
	Comp.set_register8(c.r, a, u8(0x30))
	Comp.set_register8(c.r, tgt, u8(0x10))
	Comp.SUB(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x20), "expected a to be 0x20")
	check_flags(t, &flags, false, true, false, false)

	reset_reg8_flags(c, tgt)

	// non-zero subtraction
	Comp.set_register8(c.r, a, u8(0x55))
	Comp.set_register8(c.r, tgt, u8(0x23))
	Comp.SUB(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x32), "expected a to be 0x32")
	check_flags(t, &flags, false, true, false, false)

	reset_reg8_flags(c, tgt)

	// exact zero result
	Comp.set_register8(c.r, a, u8(0x42))
	Comp.set_register8(c.r, tgt, u8(0x42))
	Comp.SUB(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, true, false, false)

	reset_reg8_flags(c, tgt)

	// subtracting zero
	Comp.set_register8(c.r, a, u8(0x7F))
	Comp.set_register8(c.r, tgt, u8(0x00))
	Comp.SUB(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x7F), "expected a to be 0x7F")
	check_flags(t, &flags, false, true, false, false)

	reset_reg8_flags(c, tgt)

	// halfy borrow triggered
	Comp.set_register8(c.r, a, u8(0x10))
	Comp.set_register8(c.r, tgt, u8(0x01))
	Comp.SUB(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x0F), "expected a to 0x0F")
	check_flags(t, &flags, false, true, true, false)

	reset_reg8_flags(c, tgt)

	// half borrow boundary (no borrow needed)
	Comp.set_register8(c.r, a, u8(0x1F))
	Comp.set_register8(c.r, tgt, u8(0x0F))
	Comp.SUB(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x10), "expected a to 0x10")
	check_flags(t, &flags, false, true, false, false)

	reset_reg8_flags(c, tgt)

	// underflow below zero
	Comp.set_register8(c.r, a, u8(0x00))
	Comp.set_register8(c.r, tgt, u8(0x01))
	Comp.SUB(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0xFF), "expected a to be 0xFF")
	check_flags(t, &flags, false, true, true, true)

	reset_reg8_flags(c, tgt)

	// full borrow without half borrow
	Comp.set_register8(c.r, a, u8(0x20))
	Comp.set_register8(c.r, tgt, u8(0x30))
	Comp.SUB(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0xF0))
	check_flags(t, &flags, false, true, false, true)

	reset_reg8_flags(c, tgt)

	// double borrow (both H and C set)
	Comp.set_register8(c.r, a, u8(0x05))
	Comp.set_register8(c.r, tgt, u8(0x0A))
	Comp.SUB(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0xFB), "expected a to be 0xFB")
	check_flags(t, &flags, false, true, true, true)

	reset_reg8_flags(c, tgt)
}

@(test)
test_blk2_sbc :: proc(t: ^T.T) {
	log.info("testing block 2 SBC instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	a := Comp.Register8.a
	tgt := Comp.Register8.c
	flags: Comp.Flags

	// simple case (carry = 0)
	Comp.set_register8(c.r, a, u8(0x30))
	Comp.set_register8(c.r, tgt, u8(0x10))
	Comp.SBC(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x20), "expected a to be 0x20")
	check_flags(t, &flags, false, true, false, false)

	reset_reg8_flags(c, tgt)

	// simple case (carry = 1)
	Comp.set_register8(c.r, a, u8(0x30))
	Comp.set_register8(c.r, tgt, u8(0x10))
	Comp.set_flag_bit(c, Comp.FlagBit.Carry)
	Comp.SBC(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x1F), "expected a to be 0x1F")
	check_flags(t, &flags, false, true, true, false)

	reset_reg8_flags(c, tgt)

	// exact zero (carry = 0)
	Comp.set_register8(c.r, a, u8(0x05))
	Comp.set_register8(c.r, tgt, u8(0x05))
	Comp.SBC(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, true, false, false)

	reset_reg8_flags(c, tgt)

	// exact zero (carry = 1)
	Comp.set_register8(c.r, a, u8(0x05))
	Comp.set_register8(c.r, tgt, u8(0x04))
	Comp.set_flag_bit(c, Comp.FlagBit.Carry)
	Comp.SBC(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, true, false, false)

	reset_reg8_flags(c, tgt)

	// half-borrow (carry = 1)
	Comp.set_register8(c.r, a, u8(0x10))
	Comp.set_register8(c.r, tgt, u8(0x00))
	Comp.set_flag_bit(c, Comp.FlagBit.Carry)
	Comp.SBC(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x0F), "expected a to be 0x0F")
	check_flags(t, &flags, false, true, true, false)

	reset_reg8_flags(c, tgt)

	// boundary before half-borrow (nibble diff = 0)
	Comp.set_register8(c.r, a, u8(0x1F))
	Comp.set_register8(c.r, tgt, u8(0x0E))
	Comp.set_flag_bit(c, Comp.FlagBit.Carry)
	Comp.SBC(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x10))
	check_flags(t, &flags, false, true, false, false)

	reset_reg8_flags(c, tgt)

	// full-borrow (carry = 1)
	Comp.set_register8(c.r, a, u8(0x00))
	Comp.set_register8(c.r, tgt, u8(0x00))
	Comp.set_flag_bit(c, Comp.FlagBit.Carry)
	Comp.SBC(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0xFF), "expected a to be 0xFF")
	check_flags(t, &flags, false, true, true, true)

	reset_reg8_flags(c, tgt)

	// dobule borrow edge case (both H and C set)
	Comp.set_register8(c.r, a, u8(0x80))
	Comp.set_register8(c.r, tgt, u8(0x80))
	Comp.set_flag_bit(c, Comp.FlagBit.Carry)
	Comp.SBC(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0xFF), "expected a to be 0xFF")
	check_flags(t, &flags, false, true, true, true)

	reset_reg8_flags(c, tgt)

	// full-borrow (carry = 0)
	Comp.set_register8(c.r, a, u8(0x20))
	Comp.set_register8(c.r, tgt, u8(0x30))
	Comp.SBC(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0xF0), "expected a to be 0xF0")
	check_flags(t, &flags, false, true, false, true)

	reset_reg8_flags(c, tgt)

}

@(test)
test_blk2_and :: proc(t: ^T.T) {
	log.info("testing block 2 AND instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	a := Comp.Register8.a
	tgt := Comp.Register8.h
	flags: Comp.Flags

	// simple case
	Comp.set_register8(c.r, a, u8(0xFF))
	Comp.set_register8(c.r, tgt, u8(0x0F))
	Comp.AND(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x0F), "expected a to be 0x0F")
	check_flags(t, &flags, false, false, true, false)

	reset_reg8_flags(c, tgt)

	// intersecting bits
	Comp.set_register8(c.r, a, u8(0xCA))
	Comp.set_register8(c.r, tgt, u8(0xAC))
	Comp.AND(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x88), "expected a to be 0x88")
	check_flags(t, &flags, false, false, true, false)

	reset_reg8_flags(c, tgt)

	// no matching bits (0x00)
	Comp.set_register8(c.r, a, u8(0xAA))
	Comp.set_register8(c.r, tgt, u8(0x55))
	Comp.AND(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, false, true, false)

	reset_reg8_flags(c, tgt)

	// and with 0
	Comp.set_register8(c.r, a, u8(0xFF))
	Comp.set_register8(c.r, tgt, u8(0x00))
	Comp.AND(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, false, true, false)

	reset_reg8_flags(c, tgt)

	// and with self (AND A)
	Comp.set_register8(c.r, a, u8(0x5A))
	Comp.AND(c, a)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x5A), "expected a to be 0x5A")
	check_flags(t, &flags, false, false, true, false)

	reset_reg8_flags(c, a)

}

@(test)
test_blk2_xor :: proc(t: ^T.T) {
	log.info("testing block 2 XOR instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	a := Comp.Register8.a
	tgt := Comp.Register8.d
	flags: Comp.Flags

	// simple case: non-zero xor
	Comp.set_register8(c.r, a, u8(0xFF))
	Comp.set_register8(c.r, tgt, u8(0x0F))
	Comp.XOR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0xF0), "expected a to be 0xF0")
	check_flags(t, &flags, false, false, false, false)

	reset_reg8_flags(c, tgt)

	// simple case: alternating bits
	Comp.set_register8(c.r, a, u8(0xCA))
	Comp.set_register8(c.r, tgt, u8(0xAC))
	Comp.XOR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x66), "expected a to be 0x66")
	check_flags(t, &flags, false, false, false, false)

	reset_reg8_flags(c, tgt)

	// self xor
	Comp.set_register8(c.r, a, 0x5A)
	Comp.XOR(c, a)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, false, false, false)

	reset_reg8_flags(c, a)

	// xor with 0
	Comp.set_register8(c.r, a, u8(0x7F))
	Comp.set_register8(c.r, tgt, u8(0x00))
	Comp.XOR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x7F), "expected a to be 0x7F")
	check_flags(t, &flags, false, false, false, false)

	reset_reg8_flags(c, tgt)

	// identical operands clearing to zero
	Comp.set_register8(c.r, a, u8(0xA5))
	Comp.set_register8(c.r, tgt, u8(0xA5))
	Comp.XOR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, false, false, false)

	reset_reg8_flags(c, tgt)
}

@(test)
test_blk2_or :: proc(t: ^T.T) {
	log.info("testing block 2 OR instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	a := Comp.Register8.a
	tgt := Comp.Register8.b
	flags: Comp.Flags

	// simple case: non-zero or
	Comp.set_register8(c.r, a, u8(0xF0))
	Comp.set_register8(c.r, tgt, u8(0x0F))
	Comp.OR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0xFF), "expected a to be 0xFF")
	check_flags(t, &flags, false, false, false, false)

	reset_reg8_flags(c, tgt)

	// simple case: combining bit patterns
	Comp.set_register8(c.r, a, u8(0xC0))
	Comp.set_register8(c.r, tgt, u8(0x0A))
	Comp.OR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0xCA), "expected a to be 0xCA")
	check_flags(t, &flags, false, false, false, false)

	reset_reg8_flags(c, tgt)

	// both operands 0
	Comp.set_register8(c.r, a, u8(0x00))
	Comp.set_register8(c.r, tgt, u8(0x00))
	Comp.OR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, false, false, false)

	reset_reg8_flags(c, tgt)

	// or with 0
	Comp.set_register8(c.r, a, u8(0x5A))
	Comp.set_register8(c.r, tgt, u8(0x00))
	Comp.OR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x5A), "expected a to be 0x5A")
	check_flags(t, &flags, false, false, false, false)

	reset_reg8_flags(c, tgt)

	// or with self
	Comp.set_register8(c.r, a, u8(0x00))
	Comp.OR(c, a)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, true, false, false, false)

	reset_reg8_flags(c, a)
}

@(test)
test_blk2_cp :: proc(t: ^T.T) {
	log.info("testing block 2 CP (compare) instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	a := Comp.Register8.a
	tgt := Comp.Register8.b
	flags: Comp.Flags

	// equal case (A == r)
	Comp.set_register8(c.r, a, u8(0x42))
	Comp.set_register8(c.r, tgt, u8(0x42))
	Comp.CP(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x42), "expected a to be preserved with 0x42")
	check_flags(t, &flags, true, true, false, false)

	reset_reg8_flags(c, tgt)

	// simple greater than (no borrow)
	Comp.set_register8(c.r, a, u8(0x50))
	Comp.set_register8(c.r, tgt, u8(0x20))
	Comp.CP(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x50), "expected a to be 0x50")
	check_flags(t, &flags, false, true, false, false)

	reset_reg8_flags(c, tgt)

	// greater than with half-borrow
	Comp.set_register8(c.r, a, u8(0x30))
	Comp.set_register8(c.r, tgt, u8(0x01))
	Comp.CP(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x30), "expected a to be 0x30")
	check_flags(t, &flags, false, true, true, false)

	reset_reg8_flags(c, tgt)

	// underflow past zero (A < r)
	Comp.set_register8(c.r, a, u8(0x10))
	Comp.set_register8(c.r, tgt, u8(0x20))
	Comp.CP(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x10), "expected a to be 0x10")
	check_flags(t, &flags, false, true, false, true)

	reset_reg8_flags(c, tgt)

	// underflow with both half and full borrows
	Comp.set_register8(c.r, a, u8(0x05))
	Comp.set_register8(c.r, tgt, u8(0x0A))
	Comp.CP(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x05), "expected a to be 0x05")
	check_flags(t, &flags, false, true, true, true)

	reset_reg8_flags(c, tgt)

	// compare with zero
	Comp.set_register8(c.r, a, u8(0x7F))
	Comp.set_register8(c.r, tgt, u8(0x00))
	Comp.CP(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x7F), "expected a to be 0x7F")
	check_flags(t, &flags, false, true, false, false)

	reset_reg8_flags(c, tgt)

	// compare zero with non-zero
	Comp.set_register8(c.r, a, u8(0x00))
	Comp.set_register8(c.r, tgt, u8(0x01))
	Comp.CP(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x00), "expected a to be 0x00")
	check_flags(t, &flags, false, true, true, true)

	reset_reg8_flags(c, tgt)
}
