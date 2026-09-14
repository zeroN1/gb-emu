package memory_tests

import mem "../../memory"
import "core:log"
import T "core:testing"

@(test)
init_registers :: proc(t: ^T.T) {
	log.info("Initialiazing a register")
	r := mem.init_registers()
	defer free(r)

	T.expect_value(t, r.a, 0)
	T.expect_value(t, r.b, 0)
	T.expect_value(t, r.c, 0)
	T.expect_value(t, r.d, 0)
	T.expect_value(t, r.e, 0)
	T.expect_value(t, r.f, 0)
	T.expect_value(t, r.h, 0)
	T.expect_value(t, r.l, 0)
	T.expect_value(t, r.sp, 0)
	T.expect_value(t, r.pc, 0)
}

@(test)
get_set_registers :: proc(t: ^T.T) {
	log.info("Testing register getters and setters")
	r := mem.init_registers()
	defer free(r)

	val_a := mem.get_register8(r, mem.Register8.a)
	T.expect_value(t, val_a, 0)

	mem.set_register8(r, mem.Register8.a, 128)
	T.expect_value(t, r.a, 128)
}

@(test)
get_set_registers_a_l :: proc(t: ^T.T) {
	log.info("Testing all 8 bit registers A through L individually for read and write")
	r := mem.init_registers()
	defer free(r)

	v := u8(0xFF)
	mem.set_register8(r, mem.Register8.a, v)
	T.expect_value(t, r.a, v)

	mem.set_register8(r, mem.Register8.b, v)
	T.expect_value(t, r.b, v)

	mem.set_register8(r, mem.Register8.c, v)
	T.expect_value(t, r.c, v)

	mem.set_register8(r, mem.Register8.d, v)
	T.expect_value(t, r.d, v)

	mem.set_register8(r, mem.Register8.e, v)
	T.expect_value(t, r.e, v)

	mem.set_register8(r, mem.Register8.f, v)
	T.expect_value(t, r.f, 0xF0)

	mem.set_register8(r, mem.Register8.h, v)
	T.expect_value(t, r.h, v)

	mem.set_register8(r, mem.Register8.l, v)
	T.expect_value(t, r.l, v)
}

@(test)
get_set_registers16_basic :: proc(t: ^T.T) {
	log.info("Testing setting and getting 16 bit registers basic")
	r := mem.init_registers()
	defer free(r)

	bcv := u16(0x1234)
	dev := u16(0x5678)
	hlv := u16(0x9ABC)

	mem.set_register16(r, mem.Register16.bc, bcv)
	mem.set_register16(r, mem.Register16.de, dev)
	mem.set_register16(r, mem.Register16.hl, hlv)

	_bcv := mem.get_register16(r, mem.Register16.bc)
	_dev := mem.get_register16(r, mem.Register16.de)
	_hlv := mem.get_register16(r, mem.Register16.hl)

	T.expect_value(t, _bcv, bcv)
	T.expect_value(t, _dev, dev)
	T.expect_value(t, _hlv, hlv)

	T.expect_value(t, r.b, 0x12)
	T.expect_value(t, r.c, 0x34)
	T.expect_value(t, r.d, 0x56)
	T.expect_value(t, r.e, 0x78)
	T.expect_value(t, r.h, 0x9A)
	T.expect_value(t, r.l, 0xBC)
}

@(test)
get_set_registers16_boundary :: proc(t: ^T.T) {
	log.info("Testing setting and getting 16 bit registers boundary values")
	r := mem.init_registers()
	defer free(r)

	hi := u16(0xFFFF)
	lo := u16(0x0000)

	mem.set_register16(r, mem.Register16.bc, hi)
	mem.set_register16(r, mem.Register16.de, hi)
	mem.set_register16(r, mem.Register16.hl, hi)

	T.expect_value(t, mem.get_register16(r, mem.Register16.bc), hi)
	T.expect_value(t, r.b, 0xFF)
	T.expect_value(t, r.c, 0xFF)

	T.expect_value(t, mem.get_register16(r, mem.Register16.de), hi)
	T.expect_value(t, r.d, 0xFF)
	T.expect_value(t, r.e, 0xFF)

	T.expect_value(t, mem.get_register16(r, mem.Register16.hl), hi)
	T.expect_value(t, r.h, 0xFF)
	T.expect_value(t, r.l, 0xFF)

	mem.set_register16(r, mem.Register16.bc, lo)
	mem.set_register16(r, mem.Register16.de, lo)
	mem.set_register16(r, mem.Register16.hl, lo)

	T.expect_value(t, mem.get_register16(r, mem.Register16.bc), lo)
	T.expect_value(t, r.b, 0x00)
	T.expect_value(t, r.c, 0x00)

	T.expect_value(t, mem.get_register16(r, mem.Register16.de), lo)
	T.expect_value(t, r.d, 0x00)
	T.expect_value(t, r.e, 0x00)

	T.expect_value(t, mem.get_register16(r, mem.Register16.hl), lo)
	T.expect_value(t, r.h, 0x00)
	T.expect_value(t, r.l, 0x00)
}

@(test)
get_set_registers16_hi_lo_alt :: proc(t: ^T.T) {
	log.info(
		"Testing setting and getting 16 bit registers with hi and lo bits at alternate values",
	)
	r := mem.init_registers()
	defer free(r)

	mem.set_register16(r, mem.Register16.bc, 0xFF00)
	mem.set_register16(r, mem.Register16.de, 0x00FF)

	bcv := mem.get_register16(r, mem.Register16.bc)
	dev := mem.get_register16(r, mem.Register16.de)

	T.expect_value(t, bcv, 0xFF00)
	T.expect_value(t, r.b, 0xFF)
	T.expect_value(t, r.c, 0x00)

	T.expect_value(t, dev, 0x00FF)
	T.expect_value(t, r.d, 0x00)
	T.expect_value(t, r.e, 0xFF)
}

@(test)
get_set_registers16_dedi :: proc(t: ^T.T) {
	log.info("Testing setting and getting 16 bit dedicated registers sp and pc")
	r := mem.init_registers()
	defer free(r)

	mem.set_register16(r, mem.Register16.pc, 0x1234)
	mem.set_register16(r, mem.Register16.sp, 0xFFEE)

	pcv := mem.get_register16(r, mem.Register16.pc)
	spv := mem.get_register16(r, mem.Register16.sp)

	T.expect_value(t, pcv, 0x1234)
	T.expect_value(t, spv, 0xFFEE)
}

@(test)
get_set_registers16_af :: proc(t: ^T.T) {
	log.info("Testing setting and getting 16 bit AF registers")
	r := mem.init_registers()
	defer free(r)

	mem.set_register16(r, mem.Register16.af, 0xFFFF)
	afv := mem.get_register16(r, mem.Register16.af)

	T.expect_value(t, afv, 0xFFF0)
	T.expect_value(t, r.a, 0xFF)
	T.expect_value(t, r.f, 0xF0)

	mem.set_register8(r, mem.Register8.a, 0xAB)
	mem.set_register8(r, mem.Register8.f, 0xCF)

	T.expect_value(t, mem.get_register8(r, mem.Register8.a), 0xAB)
	T.expect_value(t, mem.get_register8(r, mem.Register8.f), 0xC0)
	T.expect_value(t, mem.get_register16(r, mem.Register16.af), 0xABC0)
}

@(test)
get_set_flags :: proc(t: ^T.T) {
	log.info("Testing setting and getting flags and all helpers")
	r := mem.init_registers()
	f: ^mem.Flags = new(mem.Flags)
	defer free(r)
	defer free(f)

	mem.get_flags(r, f)
	T.expect_value(t, f.zero, false)
	T.expect_value(t, f.carry, false)
	T.expect_value(t, f.half_carry, false)
	T.expect_value(t, f.subtraction, false)

	mem.set_flag(r, mem.FlagBit.Zero)
	T.expect_value(t, mem.is_flag_set(r, mem.FlagBit.Zero), true)
	mem.unset_flag(r, mem.FlagBit.Zero)
	T.expect_value(t, mem.is_flag_set(r, mem.FlagBit.Zero), false)

	mem.set_flag(r, mem.FlagBit.HalfCarry)
	T.expect_value(t, mem.is_flag_set(r, mem.FlagBit.HalfCarry), true)
	mem.unset_flag(r, mem.FlagBit.HalfCarry)
	T.expect_value(t, mem.is_flag_set(r, mem.FlagBit.HalfCarry), false)

	mem.set_flag(r, mem.FlagBit.Subtraction)
	T.expect_value(t, mem.is_flag_set(r, mem.FlagBit.Subtraction), true)
	mem.unset_flag(r, mem.FlagBit.Subtraction)
	T.expect_value(t, mem.is_flag_set(r, mem.FlagBit.Subtraction), false)

	mem.set_flag(r, mem.FlagBit.Carry)
	T.expect_value(t, mem.is_flag_set(r, mem.FlagBit.Carry), true)
	mem.unset_flag(r, mem.FlagBit.Carry)
	T.expect_value(t, mem.is_flag_set(r, mem.FlagBit.Carry), false)
}
