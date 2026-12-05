package components_test

import Comp "../../components"
import Sys "../../system"
import "core:fmt"
import "core:log"
import T "core:testing"

// Sets up CPU + MMU + ROM for block0 tests that need memory access.
// WRAM range (0xC000–0xDFFF) is safe without SignalBus/Joypad.
setup_blk0_test :: proc(
	t: ^T.T,
) -> (
	^Sys.Container,
	^Comp.Cpu,
	^Comp.Mmu,
	^Comp.Rom,
) {
	cont, cont_err := new(Sys.Container)
	if cont_err != nil {
		T.fail_now(t, "container init failed")
	}
	mmu := Comp.init_mmu(cont)
	rom := Comp.init_rom(cont)
	cpu := Comp.init_cpu(cont)
	return cont, cpu, mmu, rom
}

teardown_blk0_test :: proc(
	cont: ^Sys.Container,
	cpu: ^Comp.Cpu,
	mmu: ^Comp.Mmu,
	rom: ^Comp.Rom,
) {
	Comp.deinit_cpu(cpu)
	Comp.deinit_mmu(mmu)
	Comp.deinit_rom(rom)
	free(cont)
}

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

	// simple case 1: NOP is a no-op; step_cpu's fetch advances PC, not NOP itself
	T.expect(t, Comp.get_pc(c) == 0, "expected pc to 0 after init")
	Comp.NOP(c)
	T.expect(t, Comp.get_pc(c) == 0, "expected pc unchanged by NOP")

	// simple case 2: registers and flags preserved
	Comp.set_pc(c, u16(0x0100))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x12))
	Comp.set_register16(c.r, c.r16, Comp.Register16.bc, u16(0x3456))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xFFFE))
	Comp.update_flags(c, true, false, true, false)
	Comp.NOP(c)

	Comp.get_flags(c, &flags)
	T.expect(t, c.pc == u16(0x0100), "expected pc unchanged by NOP")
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
	T.expect(t, Comp.get_pc(c) == u16(0x8000), "expected pc unchanged by NOP")
	check_flags(t, &flags, true, false, true, false)

	reset_reg8_flags(c, Comp.Register8.a)

	// flags preserved at any PC
	Comp.set_pc(c, u16(0xFFFF))
	Comp.update_flags(c, false, false, false, false)
	Comp.NOP(c)

	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_pc(c) == u16(0xFFFF), "expected pc unchanged by NOP")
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

// --- STOP ---

@(test)
test_blk0_stop :: proc(t: ^T.T) {
	log.info("testing block 0 STOP instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	T.expect(t, c.stop_read_next == false, "expected stop_read_next false at init")
	T.expect(t, c.stopped == false, "expected stopped false at init")

	// first call sets stop_read_next
	Comp.STOP(c)
	T.expect(t, c.stop_read_next == true, "expected stop_read_next true after STOP")
	T.expect(t, c.stopped == false, "expected stopped still false after first STOP")

	// second call when stop_read_next=true is a no-op (guard)
	Comp.STOP(c)
	T.expect(t, c.stop_read_next == true, "expected stop_read_next unchanged on second STOP")

	// if stopped is already set, guard prevents re-entry
	c.stopped = true
	c.stop_read_next = false
	Comp.STOP(c)
	T.expect(t, c.stop_read_next == false, "expected no change when already stopped")
}

// --- JR_UNCOND ---

@(test)
test_blk0_jr_uncond :: proc(t: ^T.T) {
	log.info("testing block 0 JR (unconditional relative jump)")
	cont, c, mmu, rom := setup_blk0_test(t)
	defer teardown_blk0_test(cont, c, mmu, rom)

	flags: Comp.Flags

	// positive offset: PC=0xC000, offset=0x05 → PC=0xC001+0x05=0xC006
	Comp.write_mmu(mmu, u16(0xC000), u8(0x05))
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, true, false, true, false)
	Comp.JR_UNCOND(c)
	T.expect(t, Comp.get_pc(c) == u16(0xC006), "expected PC=0xC006 after +5 jump")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, true, false) // flags unaffected

	// zero offset: PC=0xC010, offset=0x00 → PC=0xC011
	Comp.write_mmu(mmu, u16(0xC010), u8(0x00))
	Comp.set_pc(c, u16(0xC010))
	Comp.JR_UNCOND(c)
	T.expect(t, Comp.get_pc(c) == u16(0xC011), "expected PC=0xC011 after +0 jump")

	// negative offset: PC=0xC020, offset=0xFE (-2) → PC=0xC021+(-2)=0xC01F
	Comp.write_mmu(mmu, u16(0xC020), u8(0xFE))
	Comp.set_pc(c, u16(0xC020))
	Comp.JR_UNCOND(c)
	T.expect(t, Comp.get_pc(c) == u16(0xC01F), "expected PC=0xC01F after -2 jump")

	// maximum positive offset: 0x7F (+127)
	Comp.write_mmu(mmu, u16(0xC000), u8(0x7F))
	Comp.set_pc(c, u16(0xC000))
	Comp.JR_UNCOND(c)
	T.expect(t, Comp.get_pc(c) == u16(0xC080), "expected PC=0xC080 after +127 jump")

	// maximum negative offset: 0x80 (-128)
	Comp.write_mmu(mmu, u16(0xC080), u8(0x80))
	Comp.set_pc(c, u16(0xC080))
	Comp.JR_UNCOND(c)
	T.expect(t, Comp.get_pc(c) == u16(0xC001), "expected PC=0xC001 after -128 jump")
}

// --- JR_COND ---

@(test)
test_blk0_jr_cond :: proc(t: ^T.T) {
	log.info("testing block 0 JR cc (conditional relative jump)")
	cont, c, mmu, rom := setup_blk0_test(t)
	defer teardown_blk0_test(cont, c, mmu, rom)

	// offset byte at 0xC000 = 0x0A (+10)
	Comp.write_mmu(mmu, u16(0xC000), u8(0x0A))

	// JR NZ (y=4): Z=false → taken; PC=0xC000 → 0xC001+10=0xC00B
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, false, false, false, false)
	Comp.JR_COND(c, u8(4))
	T.expect(t, Comp.get_pc(c) == u16(0xC00B), "expected PC=0xC00B for taken JR NZ")

	// JR NZ (y=4): Z=true → not taken; PC advances only past operand
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, true, false, false, false)
	Comp.JR_COND(c, u8(4))
	T.expect(t, Comp.get_pc(c) == u16(0xC001), "expected PC=0xC001 for not-taken JR NZ")

	// JR Z (y=5): Z=true → taken
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, true, false, false, false)
	Comp.JR_COND(c, u8(5))
	T.expect(t, Comp.get_pc(c) == u16(0xC00B), "expected PC=0xC00B for taken JR Z")

	// JR Z (y=5): Z=false → not taken
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, false, false, false, false)
	Comp.JR_COND(c, u8(5))
	T.expect(t, Comp.get_pc(c) == u16(0xC001), "expected PC=0xC001 for not-taken JR Z")

	// JR NC (y=6): C=false → taken
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, false, false, false, false)
	Comp.JR_COND(c, u8(6))
	T.expect(t, Comp.get_pc(c) == u16(0xC00B), "expected PC=0xC00B for taken JR NC")

	// JR NC (y=6): C=true → not taken
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, false, false, false, true)
	Comp.JR_COND(c, u8(6))
	T.expect(t, Comp.get_pc(c) == u16(0xC001), "expected PC=0xC001 for not-taken JR NC")

	// JR C (y=7): C=true → taken
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, false, false, false, true)
	Comp.JR_COND(c, u8(7))
	T.expect(t, Comp.get_pc(c) == u16(0xC00B), "expected PC=0xC00B for taken JR C")

	// JR C (y=7): C=false → not taken
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, false, false, false, false)
	Comp.JR_COND(c, u8(7))
	T.expect(t, Comp.get_pc(c) == u16(0xC001), "expected PC=0xC001 for not-taken JR C")

	// negative offset on taken branch: offset=0xFB (-5), PC=0xC010 → 0xC011-5=0xC00C
	Comp.write_mmu(mmu, u16(0xC010), u8(0xFB))
	Comp.set_pc(c, u16(0xC010))
	Comp.update_flags(c, false, false, false, false)
	Comp.JR_COND(c, u8(4)) // NZ, Z=false → taken
	T.expect(t, Comp.get_pc(c) == u16(0xC00C), "expected PC=0xC00C after negative taken JR")

	// flags unaffected by either outcome
	flags: Comp.Flags
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)
}

// --- LD_RR ---

@(test)
test_blk0_ld_rr :: proc(t: ^T.T) {
	log.info("testing block 0 LD rr, u16 (16-bit immediate load)")
	cont, c, mmu, rom := setup_blk0_test(t)
	defer teardown_blk0_test(cont, c, mmu, rom)
	signal := Comp.init_signalbus(cont)
	ticker := Comp.init_ticker(cont)
	timer := Comp.init_timer(cont)
	ppu := Comp.init_ppu(cont)
	apu := Comp.init_apu(cont)
	st := Comp.init_serialtransfer(cont)
	defer {
		Comp.deinit_signalbus(signal)
		Comp.deinit_ticker(ticker)
		Comp.deinit_timer(timer)
		Comp.deinit_ppu(ppu)
		Comp.deinit_apu(apu)
		Comp.deinit_serialtransfer(st)
	}

	flags: Comp.Flags

	// LD BC, 0x1234; y=0 → decoding_imm16_reg = 0>>1 = 0 = BC
	Comp.write_mmu(mmu, u16(0xC000), u8(0x34)) // lo
	Comp.write_mmu(mmu, u16(0xC001), u8(0x12)) // hi
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, true, true, true, true)

	Comp.LD_RR(c, u8(0)) // cycle 1: sets pending
	Comp.LD_RR(c, u8(0)) // cycle 2: reads lo
	T.expect(t, Comp.get_pc(c) == u16(0xC001), "expected PC=0xC001 after lo read")
	Comp.LD_RR(c, u8(0)) // cycle 3: reads hi
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC=0xC002 after hi read")
	Comp.step_cpu(c) // cycle 4: assembles BC = 0x1234
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.bc) == u16(0x1234),
		"expected BC=0x1234",
	)
	T.expect(t, c.pending == Comp.PendingOp.None, "expected pending cleared")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, true, true, true) // flags unaffected

	// LD DE, 0xABCD; y=2 → decoding_imm16_reg = 2>>1 = 1 = DE
	Comp.write_mmu(mmu, u16(0xC000), u8(0xCD))
	Comp.write_mmu(mmu, u16(0xC001), u8(0xAB))
	Comp.set_pc(c, u16(0xC000))
	Comp.LD_RR(c, u8(2))
	Comp.LD_RR(c, u8(2))
	Comp.LD_RR(c, u8(2))
	Comp.step_cpu(c)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.de) == u16(0xABCD),
		"expected DE=0xABCD",
	)

	// LD SP, 0xC200; y=6 → decoding_imm16_reg = 6>>1 = 3 = SP
	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.write_mmu(mmu, u16(0xC001), u8(0xC2))
	Comp.set_pc(c, u16(0xC000))
	Comp.LD_RR(c, u8(6))
	Comp.LD_RR(c, u8(6))
	Comp.LD_RR(c, u8(6))
	Comp.step_cpu(c)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP=0xC200",
	)

	// boundary: 0x0000
	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.write_mmu(mmu, u16(0xC001), u8(0x00))
	Comp.set_pc(c, u16(0xC000))
	Comp.LD_RR(c, u8(0))
	Comp.LD_RR(c, u8(0))
	Comp.LD_RR(c, u8(0))
	Comp.step_cpu(c)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.bc) == u16(0x0000),
		"expected BC=0x0000",
	)

	// boundary: 0xFFFF
	Comp.write_mmu(mmu, u16(0xC000), u8(0xFF))
	Comp.write_mmu(mmu, u16(0xC001), u8(0xFF))
	Comp.set_pc(c, u16(0xC000))
	Comp.LD_RR(c, u8(0))
	Comp.LD_RR(c, u8(0))
	Comp.LD_RR(c, u8(0))
	Comp.step_cpu(c)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.bc) == u16(0xFFFF),
		"expected BC=0xFFFF",
	)
}

// --- ADD_HL ---

@(test)
test_blk0_add_hl :: proc(t: ^T.T) {
	log.info("testing block 0 ADD HL, rr")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	flags: Comp.Flags

	// ADD HL, BC (y=1 → reg=0=BC); simple case
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0x1000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.bc, u16(0x0234))
	Comp.update_flags(c, true, true, false, false) // Z preserved; N cleared
	Comp.ADD_HL(c, u8(1))
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0x1234),
		"expected HL=0x1234",
	)
	Comp.get_flags(c, &flags)
	T.expect(t, flags.zero == true, "expected Z preserved")
	T.expect(t, flags.subtraction == false, "expected N=0 always")
	check_flags(t, &flags, true, false, false, false)

	// half-carry: low 12 bits overflow (bit 11 carry)
	// HL=0x0FFF, BC=0x0001 → sum=0x1000, H=1
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0x0FFF))
	Comp.set_register16(c.r, c.r16, Comp.Register16.bc, u16(0x0001))
	Comp.update_flags(c, false, false, false, false)
	Comp.ADD_HL(c, u8(1))
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0x1000),
		"expected HL=0x1000",
	)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, true, false)

	// carry (16-bit overflow): HL=0x8000, DE=0x8000 → 0x0000, C=1
	// y=3 → reg=1=DE
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0x8000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.de, u16(0x8000))
	Comp.update_flags(c, false, false, false, false)
	Comp.ADD_HL(c, u8(3))
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0x0000),
		"expected HL=0x0000 after overflow",
	)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// ADD HL, SP (y=7 → reg=3=SP)
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0x0010))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0x0020))
	Comp.update_flags(c, true, false, false, false)
	Comp.ADD_HL(c, u8(7))
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0x0030),
		"expected HL=0x0030",
	)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, false)

	// ADD HL, HL (y=5 → reg=2=HL): doubles HL
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0x0100))
	Comp.update_flags(c, false, false, false, false)
	Comp.ADD_HL(c, u8(5))
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0x0200),
		"expected HL=0x0200 after HL+HL",
	)

	// Z flag is preserved (ADD HL never sets/clears Z)
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0x0000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.bc, u16(0x0000))
	Comp.update_flags(c, true, false, false, false)
	Comp.ADD_HL(c, u8(1))
	Comp.get_flags(c, &flags)
	T.expect(t, flags.zero == true, "expected Z preserved even when result is 0")
}

// --- RLCA ---

@(test)
test_blk0_rlca :: proc(t: ^T.T) {
	log.info("testing block 0 RLCA")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	flags: Comp.Flags

	// A=0x85 (10000101): bit7=1 → carry; rotated = 0x0B (00001011)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x85))
	Comp.update_flags(c, true, true, true, false)
	Comp.RLCA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x0B), "expected A=0x0B")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// A=0x01 (00000001): bit7=0 → no carry; rotated = 0x02
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x01))
	Comp.update_flags(c, true, true, true, true)
	Comp.RLCA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x02), "expected A=0x02")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// A=0x80 (10000000): bit7=1 → carry; rotated = 0x01 (wraps)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x80))
	Comp.RLCA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x01), "expected A=0x01")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// A=0xFF: bit7=1 → carry; rotated = 0xFF (all bits set)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.RLCA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xFF), "expected A=0xFF")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// Z is always 0 (even when A=0x00)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.RLCA(c)
	Comp.get_flags(c, &flags)
	T.expect(t, flags.zero == false, "expected Z=0 always for RLCA")
}

// --- RLA ---

@(test)
test_blk0_rla :: proc(t: ^T.T) {
	log.info("testing block 0 RLA (rotate A left through carry)")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	flags: Comp.Flags

	// A=0x85, carry=0: bit7=1 → new carry; shifted in 0; result=0x0A
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x85))
	Comp.update_flags(c, true, true, true, false)
	Comp.RLA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x0A), "expected A=0x0A")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// A=0x01, carry=1: bit7=0 → no carry; shifted in 1; result=0x03
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x01))
	Comp.update_flags(c, false, false, false, true)
	Comp.RLA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x03), "expected A=0x03")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// A=0x80, carry=0: bit7=1 → new carry; result=0x00
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x80))
	Comp.update_flags(c, false, false, false, false)
	Comp.RLA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// Z is always 0
	T.expect(t, flags.zero == false, "expected Z=0 always for RLA")
}

// --- RRA ---

@(test)
test_blk0_rra :: proc(t: ^T.T) {
	log.info("testing block 0 RRA (rotate A right through carry)")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	flags: Comp.Flags

	// A=0x01, carry=0: bit0=1 → new carry; shifted in 0; result=0x00
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x01))
	Comp.update_flags(c, true, true, true, false)
	Comp.RRA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// A=0x01, carry=1: bit0=1 → new carry; shifted in 1; result=0x80
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x01))
	Comp.update_flags(c, false, false, false, true)
	Comp.RRA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x80), "expected A=0x80")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// A=0x80, carry=0: bit0=0 → no carry; shifted in 0; result=0x40
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x80))
	Comp.update_flags(c, false, false, false, false)
	Comp.RRA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x40), "expected A=0x40")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// A=0xAA (10101010), carry=1: bit0=0 → no carry; shifted in 1; result=0xD5 (11010101)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xAA))
	Comp.update_flags(c, false, false, false, true)
	Comp.RRA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xD5), "expected A=0xD5")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// Z is always 0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.update_flags(c, false, false, false, false)
	Comp.RRA(c)
	Comp.get_flags(c, &flags)
	T.expect(t, flags.zero == false, "expected Z=0 always for RRA")
}

// --- DAA ---

@(test)
test_blk0_daa :: proc(t: ^T.T) {
	log.info("testing block 0 DAA (decimal adjust accumulator)")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	flags: Comp.Flags

	// after ADD: A=0x0A (not valid BCD), N=0, H=0, C=0 → lower nibble > 9, add 0x06 → 0x10
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x0A))
	Comp.update_flags(c, false, false, false, false)
	Comp.DAA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x10), "expected A=0x10")
	Comp.get_flags(c, &flags)
	T.expect(t, flags.subtraction == false, "expected N preserved")

	// after ADD: A=0x9A, N=0, H=0, C=0 → lower nibble > 9: +0x06=0xA0, A>0x99: +0x60=0x00, C=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x9A))
	Comp.update_flags(c, false, false, false, false)
	Comp.DAA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	Comp.get_flags(c, &flags)
	T.expect(t, flags.zero == true, "expected Z=1 when result is 0")
	T.expect(t, flags.carry == true, "expected C=1 for upper digit overflow")

	// after ADD with H flag: A=0x00, N=0, H=1 → add 0x06 → 0x06
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.update_flags(c, false, false, true, false)
	Comp.DAA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x06), "expected A=0x06")

	// after ADD with C flag: A=0x00, N=0, H=0, C=1 → add 0x60 → 0x60, C stays 1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.update_flags(c, false, false, false, true)
	Comp.DAA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x60), "expected A=0x60")
	Comp.get_flags(c, &flags)
	T.expect(t, flags.carry == true, "expected C=1 preserved after C-flagged DAA")

	// after SUB: A=0xFA, N=1, H=0, C=0 → subtraction, H=0, C=0: no adjust → A stays 0xFA
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFA))
	Comp.update_flags(c, false, true, false, false)
	Comp.DAA(c)
	T.expect(
		t,
		Comp.get_register8(c.r, Comp.Register8.a) == u8(0xFA),
		"expected A=0xFA (no adjust)",
	)
	Comp.get_flags(c, &flags)
	T.expect(t, flags.subtraction == true, "expected N preserved after sub DAA")
	T.expect(t, flags.half_carry == false, "expected H=0 always after DAA")

	// after SUB with H: A=0x99, N=1, H=1 → sub 0x06 → 0x93
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x99))
	Comp.update_flags(c, false, true, true, false)
	Comp.DAA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x93), "expected A=0x93")

	// after SUB with C: A=0x99, N=1, H=0, C=1 → sub 0x60 → 0x39, C stays 1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x99))
	Comp.update_flags(c, false, true, false, true)
	Comp.DAA(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x39), "expected A=0x39")
	Comp.get_flags(c, &flags)
	T.expect(t, flags.carry == true, "expected C=1 after sub DAA with C")
}

// --- CPL ---

@(test)
test_blk0_cpl :: proc(t: ^T.T) {
	log.info("testing block 0 CPL (complement A)")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	flags: Comp.Flags

	// A=0x55 (01010101) → 0xAA (10101010)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x55))
	Comp.update_flags(c, true, false, false, true) // Z=1, C=1 (preserved)
	Comp.CPL(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xAA), "expected A=0xAA")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, true, true, true) // Z preserved, N=1, H=1, C preserved

	// A=0x00 → 0xFF
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.update_flags(c, false, false, false, false)
	Comp.CPL(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xFF), "expected A=0xFF")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, true, true, false) // N=1 H=1 always

	// A=0xFF → 0x00
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.update_flags(c, true, false, false, true)
	Comp.CPL(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, true, true, true) // Z preserved (still 1), N=1, H=1

	// double complement restores original value
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x3C))
	Comp.CPL(c)
	Comp.CPL(c)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x3C), "expected A restored")
}

// --- SCF ---

@(test)
test_blk0_scf :: proc(t: ^T.T) {
	log.info("testing block 0 SCF (set carry flag)")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	flags: Comp.Flags

	// carry was false → set to true; Z preserved; N=0, H=0
	Comp.update_flags(c, true, true, true, false)
	Comp.SCF(c)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, true)

	// carry was already true → still true; idempotent
	Comp.update_flags(c, false, true, true, true)
	Comp.SCF(c)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// Z=0 preserved
	Comp.update_flags(c, false, false, false, false)
	Comp.SCF(c)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)
}

// --- CCF ---

@(test)
test_blk0_ccf :: proc(t: ^T.T) {
	log.info("testing block 0 CCF (complement carry flag)")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	flags: Comp.Flags

	// carry=false → flipped to true; Z preserved; N=0, H=0
	Comp.update_flags(c, true, true, true, false)
	Comp.CCF(c)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, true)

	// carry=true → flipped to false
	Comp.update_flags(c, false, true, true, true)
	Comp.CCF(c)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// double CCF restores original carry
	Comp.update_flags(c, true, false, false, true)
	Comp.CCF(c)
	Comp.CCF(c)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, true)
}

// --- LD_SP (LD (u16), SP) ---

@(test)
test_blk0_ld_sp :: proc(t: ^T.T) {
	log.info("testing block 0 LD (u16), SP")
	cont, c, mmu, rom := setup_blk0_test(t)
	defer teardown_blk0_test(cont, c, mmu, rom)
	signal := Comp.init_signalbus(cont)
	ticker := Comp.init_ticker(cont)
	timer := Comp.init_timer(cont)
	ppu := Comp.init_ppu(cont)
	apu := Comp.init_apu(cont)
	st := Comp.init_serialtransfer(cont)
	defer {
		Comp.deinit_signalbus(signal)
		Comp.deinit_ticker(ticker)
		Comp.deinit_timer(timer)
		Comp.deinit_ppu(ppu)
		Comp.deinit_apu(apu)
		Comp.deinit_serialtransfer(st)
	}

	flags: Comp.Flags

	// store SP=0xABCD to address 0xC100; operand at 0xC000: lo=0x00, hi=0xC1
	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.write_mmu(mmu, u16(0xC001), u8(0xC1))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xABCD))
	Comp.update_flags(c, true, false, true, false)

	Comp.LD_SP(c) // cycle 1: sets pending
	Comp.LD_SP(c) // cycle 2: reads lo=0x00
	T.expect(t, Comp.get_pc(c) == u16(0xC001), "expected PC=0xC001 after lo read")
	Comp.LD_SP(c) // cycle 3: reads hi=0xC1
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC=0xC002 after hi read")
	Comp.step_cpu(c) // cycle 4: writes SP lo/hi to 0xC100/0xC101
	T.expect(t, Comp.read_mmu(mmu, u16(0xC100)) == u8(0xCD), "expected lo(SP)=0xCD at 0xC100")
	T.expect(t, Comp.read_mmu(mmu, u16(0xC101)) == u8(0xAB), "expected hi(SP)=0xAB at 0xC101")
	T.expect(t, c.pending == Comp.PendingOp.None, "expected pending cleared")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, true, false) // flags unaffected

	// boundary: SP=0x0000
	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.write_mmu(mmu, u16(0xC001), u8(0xC1))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0x0000))
	Comp.LD_SP(c)
	Comp.LD_SP(c)
	Comp.LD_SP(c)
	Comp.step_cpu(c)
	T.expect(t, Comp.read_mmu(mmu, u16(0xC100)) == u8(0x00), "expected 0x00 for SP=0")
	T.expect(t, Comp.read_mmu(mmu, u16(0xC101)) == u8(0x00), "expected 0x00 for SP=0")

	// boundary: SP=0xFFFF
	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.write_mmu(mmu, u16(0xC001), u8(0xC1))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xFFFF))
	Comp.LD_SP(c)
	Comp.LD_SP(c)
	Comp.LD_SP(c)
	Comp.step_cpu(c)
	T.expect(t, Comp.read_mmu(mmu, u16(0xC100)) == u8(0xFF), "expected lo=0xFF for SP=0xFFFF")
	T.expect(t, Comp.read_mmu(mmu, u16(0xC101)) == u8(0xFF), "expected hi=0xFF for SP=0xFFFF")
}

// --- Indirect 8-bit loads (z=2 in block 0) ---

@(test)
test_blk0_ld_indirect_store :: proc(t: ^T.T) {
	log.info("testing block 0 indirect stores: LD (BC/DE/HL+/HL-), A")
	cont, c, mmu, rom := setup_blk0_test(t)
	defer teardown_blk0_test(cont, c, mmu, rom)

	// LD (BC), A — opcode 0x02: x=0, y=0, z=2
	Comp.set_register16(c.r, c.r16, Comp.Register16.bc, u16(0xC000))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x42))
	Comp.execute(c, u8(0x02))
	T.expect(t, Comp.read_mmu(mmu, u16(0xC000)) == u8(0x42), "expected 0x42 at (BC)")
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x42), "expected A unchanged")

	// LD (DE), A — opcode 0x12: x=0, y=2, z=2
	Comp.set_register16(c.r, c.r16, Comp.Register16.de, u16(0xC010))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x77))
	Comp.execute(c, u8(0x12))
	T.expect(t, Comp.read_mmu(mmu, u16(0xC010)) == u8(0x77), "expected 0x77 at (DE)")

	// LD (HL+), A — opcode 0x22: stores A to (HL), then HL++
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0xC020))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xAB))
	Comp.execute(c, u8(0x22))
	T.expect(t, Comp.read_mmu(mmu, u16(0xC020)) == u8(0xAB), "expected 0xAB at (HL) before inc")
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0xC021),
		"expected HL incremented",
	)

	// LD (HL-), A — opcode 0x32: stores A to (HL), then HL--
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0xC030))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x55))
	Comp.execute(c, u8(0x32))
	T.expect(t, Comp.read_mmu(mmu, u16(0xC030)) == u8(0x55), "expected 0x55 at (HL) before dec")
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0xC02F),
		"expected HL decremented",
	)
}

@(test)
test_blk0_ld_indirect_load :: proc(t: ^T.T) {
	log.info("testing block 0 indirect loads: LD A, (BC/DE/HL+/HL-)")
	cont, c, mmu, rom := setup_blk0_test(t)
	defer teardown_blk0_test(cont, c, mmu, rom)

	// LD A, (BC) — opcode 0x0A: x=0, y=1, z=2
	Comp.write_mmu(mmu, u16(0xC000), u8(0x11))
	Comp.set_register16(c.r, c.r16, Comp.Register16.bc, u16(0xC000))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.execute(c, u8(0x0A))
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x11), "expected A=0x11 from (BC)")

	// LD A, (DE) — opcode 0x1A: x=0, y=3, z=2
	Comp.write_mmu(mmu, u16(0xC010), u8(0x22))
	Comp.set_register16(c.r, c.r16, Comp.Register16.de, u16(0xC010))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.execute(c, u8(0x1A))
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x22), "expected A=0x22 from (DE)")

	// LD A, (HL+) — opcode 0x2A: loads A from (HL), then HL++
	Comp.write_mmu(mmu, u16(0xC020), u8(0x33))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0xC020))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.execute(c, u8(0x2A))
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x33), "expected A=0x33 from (HL+)")
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0xC021),
		"expected HL incremented after LD A,(HL+)",
	)

	// LD A, (HL-) — opcode 0x3A: loads A from (HL), then HL--
	Comp.write_mmu(mmu, u16(0xC030), u8(0x44))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0xC030))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.execute(c, u8(0x3A))
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x44), "expected A=0x44 from (HL-)")
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0xC02F),
		"expected HL decremented after LD A,(HL-)",
	)

	// flags unaffected by all indirect loads
	flags: Comp.Flags
	Comp.update_flags(c, true, true, true, true)
	Comp.execute(c, u8(0x0A))
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, true, true, true)
}
