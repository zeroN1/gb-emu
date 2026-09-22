package components_test

import Comp "../../components"
import Sys "../../system"
import "core:fmt"
import "core:log"
import T "core:testing"

@(test)
test_blk0_nop :: proc(t: ^T.T) {
	log.info("testing block 0 NOP instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	flags: Comp.Flags

	// simple case 1
	T.expect(t, Comp.get_pc(c) == 0, "expected pc to 0 after init")
	Comp.NOP(c)
	T.expect(t, Comp.get_pc(c) == 1, "expected pc to be 1")
	Comp.set_pc(c, u16(0x0000))

	// simple case 2
	Comp.set_pc(c, u16(0x0100))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x12))
	Comp.set_register16(c.r, c.r16, Comp.Register16.bc, u16(0x3456))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xFFFE))
	Comp.update_flags(c, true, false, true, false)
	Comp.NOP(c)

	Comp.get_flags(c, &flags)
	T.expect(t, c.pc == u16(0x0101), "expected pc to be 0x101")
	T.expect(
		t,
		Comp.get_register8(c.r, Comp.Register8.a) == u8(0x12),
		"expected a to be unchanged",
	)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.bc) == u16(0x3456),
		"expected bc to be unchanged",
	)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xFFFE),
		"expected sp to be unchanged",
	)
	check_flags(t, &flags, true, false, true, false)

	reset_reg8_flags(c, Comp.Register8.a)
	Comp.set_register16(c.r, c.r16, Comp.Register16.bc, u16(0x00))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0x00))


	// flags are preserved
	Comp.set_pc(c, u16(0x8000))
	Comp.update_flags(c, true, false, true, false)
	Comp.NOP(c)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_pc(c) == u16(0x8001), "expected pc to be 0x8001")
	check_flags(t, &flags, true, false, true, false)

	reset_reg8_flags(c, Comp.Register8.a)
	Comp.set_pc(c, u16(0x0000))

	// overflow/wrap-around
	Comp.set_pc(c, u16(0xFFFF))
	Comp.update_flags(c, false, false, false, false)
	Comp.NOP(c)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_pc(c) == u16(0x0000), "expected pc to be 0x0000 after wrap around")
	check_flags(t, &flags, false, false, false, false)

	reset_reg8_flags(c, Comp.Register8.a)
	Comp.set_pc(c, u16(0x0000))
}

@(test)
test_blk0_incr :: proc(t: ^T.T) {
	log.info("testing block 0 INC r instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	flags: Comp.Flags

	// simple increment
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x12))
	Comp.update_flags(c, true, true, true, true)
	// Note: PC incremented by CPU after instruction is executed
	Comp.INCR(c, Comp.Register8.b)

	Comp.get_flags(c, &flags)
	T.expect(
		t,
		Comp.get_register8(c.r, Comp.Register8.b) == u8(0x13),
		"expected b to increment to 0x13",
	)
	check_flags(t, &flags, false, false, false, true)

	reset_reg8_flags(c, Comp.Register8.b)

	tgt := Comp.Register8.a

	// half-carry triggered
	Comp.set_register8(c.r, tgt, u8(0x0F))
	Comp.update_flags(c, false, false, false, false)
	Comp.INCR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, tgt) == u8(0x10), "expected a to be 0x10")
	check_flags(t, &flags, false, false, true, false)

	reset_reg8_flags(c, tgt)

	// overflow and Z flag triggered
	Comp.set_register8(c.r, tgt, u8(0xFF))
	Comp.update_flags(c, false, false, false, true)
	Comp.INCR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, tgt) == u8(0x00), "expected a to be 0x00 after overflow")
	check_flags(t, &flags, true, false, true, true) // Z and H set; C unchanged

	reset_reg8_flags(c, tgt)

	// boundary before half-carry (no H)
	Comp.set_register8(c.r, tgt, u8(0x0E))
	Comp.update_flags(c, false, false, false, true)
	Comp.INCR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, tgt) == u8(0x0F), "expected a to be 0x0F after increment")
	check_flags(t, &flags, false, false, false, true)

	reset_reg8_flags(c, tgt)
}

@(test)
test_blk0_decr :: proc(t: ^T.T) {
	log.info("testing block 0 DEC r instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	a := Comp.Register8.a
	flags: Comp.Flags

	// simple decrement
	Comp.set_register8(c.r, a, u8(0x12))
	Comp.update_flags(c, true, false, true, true)
	Comp.DECR(c, a)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x11), "expected a to be 0x11 after decrement")
	check_flags(t, &flags, false, true, false, true)

	reset_reg8_flags(c, a)

	// exact zero
	Comp.set_register8(c.r, a, u8(0x01))
	Comp.update_flags(c, false, false, false, false)
	Comp.DECR(c, a)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x00), "expected a to be 0x00 after decrement")
	check_flags(t, &flags, true, true, false, false)

	reset_reg8_flags(c, a)

	// half-borrow and underflow triggered
	Comp.set_register8(c.r, a, u8(0x00))
	Comp.update_flags(c, false, false, false, true)
	Comp.DECR(c, a)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0xFF), "expected a to be 0xFF after underflow")
	check_flags(t, &flags, false, true, true, true)

	reset_reg8_flags(c, a)

	// boundary before half-borrow
	Comp.set_register8(c.r, a, u8(0x10))
	Comp.update_flags(c, false, false, false, false)
	Comp.DECR(c, a)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x0F), "expected a to be 0x0F")
	check_flags(t, &flags, false, true, true, false)

	reset_reg8_flags(c, a)

	// non-zero nibble decrement (no H)
	Comp.set_register8(c.r, a, u8(0x0F))
	Comp.update_flags(c, false, false, false, false)
	Comp.DECR(c, a)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, a) == u8(0x0E), "expected a to be 0x0E")
	check_flags(t, &flags, false, true, false, false)

	reset_reg8_flags(c, a)
}

@(test)
test_blk0_inc_rr :: proc(t: ^T.T) {
	log.info("testing block 0 INC rr instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	tgt := Comp.Register16.bc
	reset := u16(0x00)
	flags: Comp.Flags

	// simple increment
	Comp.set_register16(c.r, c.r16, tgt, u16(0x1234))
	Comp.update_flags(c, true, true, true, true)
	Comp.INC_RR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, tgt) == u16(0x1235),
		"expected bc to be 0x1235 after increment",
	)
	check_flags(t, &flags, true, true, true, true)

	Comp.set_register16(c.r, c.r16, tgt, reset)
	reset_reg8_flags(c, Comp.Register8.b)
	reset_reg8_flags(c, Comp.Register8.c)

	// high-byte incr/low byte overflow
	Comp.set_register16(c.r, c.r16, tgt, u16(0x00FF))
	Comp.update_flags(c, false, false, false, false)
	Comp.INC_RR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, tgt) == u16(0x0100),
		"expected bc to be 0x0100 after increment",
	)
	check_flags(t, &flags, false, false, false, false)

	Comp.set_register16(c.r, c.r16, tgt, reset)
	reset_reg8_flags(c, Comp.Register8.b)
	reset_reg8_flags(c, Comp.Register8.c)

	// 16-bit overflow/wrap-around
	Comp.set_register16(c.r, c.r16, tgt, u16(0xFFFF))
	Comp.update_flags(c, true, false, true, false)
	Comp.INC_RR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, tgt) == u16(0x0000),
		"expected bc to be 0x0000 after overflow",
	)
	check_flags(t, &flags, true, false, true, false)

	Comp.set_register16(c.r, c.r16, tgt, reset)
	reset_reg8_flags(c, Comp.Register8.b)
	reset_reg8_flags(c, Comp.Register8.c)

	// sp increment
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xFFFE))
	Comp.update_flags(c, true, false, true, false)
	Comp.INC_RR(c, Comp.Register16.sp)

	Comp.get_flags(c, &flags)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xFFFF),
		"expected sp to be 0xFFFF after increment",
	)
	check_flags(t, &flags, true, false, true, false)

	Comp.set_register16(c.r, c.r16, tgt, reset)
	reset_reg8_flags(c, Comp.Register8.b)
	reset_reg8_flags(c, Comp.Register8.c)
}

@(test)
test_blk0_dec_rr :: proc(t: ^T.T) {
	log.info("testing block 0 DEC rr instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	reset := u16(0x0000)
	tgt := Comp.Register16.hl
	flags: Comp.Flags

	// simple 16-bit decrement
	Comp.set_register16(c.r, c.r16, tgt, u16(0x1234))
	Comp.update_flags(c, true, false, true, false)
	Comp.DEC_RR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, tgt) == u16(0x1233),
		"expected hl to 0x1233 after decrement",
	)
	check_flags(t, &flags, true, false, true, false)

	Comp.set_register16(c.r, c.r16, tgt, reset)
	Comp.update_flags(c, false, false, false, false)

	// high byte decrement/ low byte underflow
	Comp.set_register16(c.r, c.r16, tgt, u16(0x0100))
	Comp.update_flags(c, false, true, false, true)
	Comp.DEC_RR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, tgt) == u16(0x00FF),
		"expected hl to the 0x00FF after decrement",
	)
	check_flags(t, &flags, false, true, false, true)

	Comp.set_register16(c.r, c.r16, tgt, reset)
	Comp.update_flags(c, false, false, false, false)

	// 16-bit underflow/wrap-around
	Comp.set_register16(c.r, c.r16, tgt, u16(0x0000))
	Comp.update_flags(c, true, true, true, true)
	Comp.DEC_RR(c, tgt)

	Comp.get_flags(c, &flags)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, tgt) == u16(0xFFFF),
		"expected hl to be 0xFFFF after underflow",
	)
	check_flags(t, &flags, true, true, true, true)

	Comp.set_register16(c.r, c.r16, tgt, reset)
	Comp.update_flags(c, false, false, false, false)

	// sp decrement
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0x0001))
	Comp.update_flags(c, false, false, false, false)
	Comp.DEC_RR(c, Comp.Register16.sp)

	Comp.get_flags(c, &flags)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0x0000),
		"expected sp to 0x0000 after decrement",
	)
	check_flags(t, &flags, false, false, false, false)

	Comp.set_register16(c.r, c.r16, tgt, reset)
	Comp.update_flags(c, false, false, false, false)
}
