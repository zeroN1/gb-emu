package components_test

import Comp "../../components"
import Sys "../../system"
import "core:log"
import T "core:testing"

// Sets up CPU + MMU + ROM + SignalBus + Joypad for block3 tests that need memory access.
// SignalBus and Joypad are required so that MMU I/O routing (0xFF00+) does not segfault.
setup_blk3_test :: proc(
	t: ^T.T,
) -> (
	^Sys.Container,
	^Comp.Cpu,
	^Comp.Mmu,
	^Comp.Rom,
	^Comp.SignalBus,
	^Comp.Joypad,
) {
	cont, cont_err := new(Sys.Container)
	if cont_err != nil {
		T.fail_now(t, "container init failed")
	}
	mmu := Comp.init_mmu(cont)
	rom := Comp.init_rom(cont)
	cpu := Comp.init_cpu(cont)
	signal := Comp.init_signalbus(cont)
	jpad := Comp.init_joypad(cont)
	return cont, cpu, mmu, rom, signal, jpad
}

teardown_blk3_test :: proc(
	cont: ^Sys.Container,
	cpu: ^Comp.Cpu,
	mmu: ^Comp.Mmu,
	rom: ^Comp.Rom,
	signal: ^Comp.SignalBus,
	jpad: ^Comp.Joypad,
) {
	Comp.deinit_cpu(cpu)
	Comp.deinit_mmu(mmu)
	Comp.deinit_rom(rom)
	Comp.deinit_signalbus(signal)
	Comp.deinit_joypad(jpad)
	free(cont)
}

// --- DI / EI ---

@(test)
test_blk3_di :: proc(t: ^T.T) {
	log.info("testing block3 DI instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	// DI clears IME regardless of prior state
	c.ime = true
	Comp.DI(c)
	T.expect(t, c.ime == false, "expected IME to be false after DI")

	// DI is idempotent when already false
	c.ime = false
	Comp.DI(c)
	T.expect(t, c.ime == false, "expected IME to remain false after second DI")
}

@(test)
test_blk3_ei :: proc(t: ^T.T) {
	log.info("testing block3 EI instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	// EI sets pending_ime, not ime directly
	c.ime = false
	Comp.EI(c)
	T.expect(t, c.pending_ime == true, "expected pending_ime to be true after EI")
	T.expect(t, c.ime == false, "expected IME to still be false before next instruction")

	// pending_ime is idempotent
	Comp.EI(c)
	T.expect(t, c.pending_ime == true, "expected pending_ime to remain true")

	// simulate step_cpu applying pending_ime at end of next instruction
	c.pending_ime = false
	c.ime = true
	T.expect(t, c.ime == true, "expected IME true after pending applied")
}

@(test)
test_blk3_di_ei_sequence :: proc(t: ^T.T) {
	log.info("testing block3 DI then EI sequence")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	c.ime = true
	Comp.DI(c)
	T.expect(t, c.ime == false, "expected IME false after DI")
	Comp.EI(c)
	T.expect(t, c.pending_ime == true, "expected pending_ime after EI")
	T.expect(t, c.ime == false, "expected IME still false before pending resolves")
}

// --- HALT ---

@(test)
test_blk3_halt :: proc(t: ^T.T) {
	log.info("testing block3 HALT instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	T.expect(t, c.halted == false, "expected halted to be false at init")
	Comp.HALT(c)
	T.expect(t, c.halted == true, "expected halted to be true after HALT")

	// flags and registers unaffected
	flags: Comp.Flags
	Comp.update_flags(c, true, false, true, false)
	Comp.HALT(c)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, true, false)
}

// --- JP HL ---

@(test)
test_blk3_jp_hl :: proc(t: ^T.T) {
	log.info("testing block3 JP HL instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	flags: Comp.Flags

	// simple jump
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0x1234))
	Comp.update_flags(c, true, false, true, false)
	Comp.JP_HL(c)
	T.expect(t, Comp.get_pc(c) == u16(0x1234), "expected PC to be 0x1234")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, true, false) // flags unaffected

	// boundary: HL = 0x0000
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0x0000))
	Comp.JP_HL(c)
	T.expect(t, Comp.get_pc(c) == u16(0x0000), "expected PC to be 0x0000")

	// boundary: HL = 0xFFFF
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0xFFFF))
	Comp.JP_HL(c)
	T.expect(t, Comp.get_pc(c) == u16(0xFFFF), "expected PC to be 0xFFFF")

	// SP and other registers unaffected
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0x8000))
	Comp.JP_HL(c)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP unaffected",
	)
	T.expect(t, Comp.get_pc(c) == u16(0x8000), "expected PC to be 0x8000")
}

// --- LD SP, HL ---

@(test)
test_blk3_ld_sp_hl :: proc(t: ^T.T) {
	log.info("testing block3 LD SP, HL instruction")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	flags: Comp.Flags

	// simple copy
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0xC200))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0x0000))
	Comp.update_flags(c, true, true, true, true)
	Comp.LD_SP_HL(c, 0)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP to be 0xC200",
	)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, true, true, true) // flags unaffected

	// boundary: HL = 0x0000
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0x0000))
	Comp.LD_SP_HL(c, 0)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0x0000),
		"expected SP to be 0x0000",
	)

	// boundary: HL = 0xFFFF
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0xFFFF))
	Comp.LD_SP_HL(c, 0)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xFFFF),
		"expected SP to be 0xFFFF",
	)

	// HL unchanged after copy
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0xFFFF),
		"expected HL unchanged",
	)
}

// --- PUSH / POP ---

@(test)
test_blk3_push_pop_bc :: proc(t: ^T.T) {
	log.info("testing block3 PUSH/POP BC roundtrip")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = mmu
	_ = rom

	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
	Comp.set_register16(c.r, c.r16, Comp.Register16.bc, u16(0xABCD))

	// PUSH BC: z=5, q=0, p=0 → y=0
	Comp.PUSH(c, u8(0)) // cycle 1: writes hi(0xAB)
	Comp.PUSH(c, u8(0)) // cycle 2: writes lo(0xCD), clears

	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC1FE),
		"expected SP=0xC1FE after PUSH BC",
	)

	// POP into DE to verify roundtrip; POP DE: z=1, q=0, p=1 → y=2
	Comp.set_register16(c.r, c.r16, Comp.Register16.de, u16(0x0000))
	Comp.POP(c, u8(2)) // cycle 1: reads lo
	Comp.POP(c, u8(2)) // cycle 2: reads hi
	Comp.POP(c, u8(2)) // cycle 3: assembles, writes DE

	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.de) == u16(0xABCD),
		"expected DE=0xABCD after POP",
	)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP restored to 0xC200",
	)
}

@(test)
test_blk3_push_pop_af :: proc(t: ^T.T) {
	log.info("testing block3 PUSH/POP AF with low nibble masking")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = mmu
	_ = rom

	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x12))
	Comp.update_flags(c, true, true, true, true) // F = 0xF0

	// PUSH AF: z=5, q=0, p=3 → y=6
	Comp.PUSH(c, u8(6))
	Comp.PUSH(c, u8(6))

	// clear AF before POP
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.update_flags(c, false, false, false, false)

	// POP AF: z=1, q=0, p=3 → y=6
	Comp.POP(c, u8(6))
	Comp.POP(c, u8(6))
	Comp.POP(c, u8(6))

	T.expect(
		t,
		Comp.get_register8(c.r, Comp.Register8.a) == u8(0x12),
		"expected A=0x12 after POP AF",
	)
	flags: Comp.Flags
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, true, true, true)
	// lower nibble of F must always be 0
	T.expect(t, (c.r.f & 0x0F) == 0, "expected lower nibble of F to be 0 after POP AF")
}

@(test)
test_blk3_push_pop_hl :: proc(t: ^T.T) {
	log.info("testing block3 PUSH/POP HL roundtrip")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = mmu
	_ = rom

	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))

	// push 0x1234 then 0x0000; pop both back
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0x1234))
	Comp.PUSH(c, u8(4)) // HL: z=5, q=0, p=2 → y=4
	Comp.PUSH(c, u8(4))

	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, u16(0x0000))
	Comp.PUSH(c, u8(4))
	Comp.PUSH(c, u8(4))

	// pop 0x0000 first (LIFO)
	Comp.POP(c, u8(4))
	Comp.POP(c, u8(4))
	Comp.POP(c, u8(4))
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0x0000),
		"expected HL=0x0000",
	)

	// pop 0x1234
	Comp.POP(c, u8(4))
	Comp.POP(c, u8(4))
	Comp.POP(c, u8(4))
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0x1234),
		"expected HL=0x1234",
	)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP restored",
	)
}

// --- CALL_UNCOND / RET ---

@(test)
test_blk3_call_ret :: proc(t: ^T.T) {
	log.info("testing block3 CALL_UNCOND and RET roundtrip")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	// operand bytes at 0xC000: lo=0x50, hi=0x81 → target 0x8150
	Comp.write_mmu(mmu, u16(0xC000), u8(0x50))
	Comp.write_mmu(mmu, u16(0xC001), u8(0x81))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))

	Comp.CALL_UNCOND(c, u8(0)) // cycle 1: reads lo, PC→0xC001
	T.expect(t, Comp.get_pc(c) == u16(0xC001), "expected PC=0xC001 after cycle 1")

	Comp.CALL_UNCOND(c, u8(0)) // cycle 2: reads hi, PC→0xC002
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC=0xC002 after cycle 2")

	Comp.CALL_UNCOND(c, u8(0)) // cycle 3: pushes return addr, sets PC
	T.expect(t, Comp.get_pc(c) == u16(0x8150), "expected PC=0x8150 after CALL")
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC1FE),
		"expected SP decremented by 2",
	)

	// RET: 2 cycles
	Comp.RET(c) // cycle 1: reads lo
	Comp.RET(c) // cycle 2: reads hi, sets PC
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC=0xC002 after RET")
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP restored to 0xC200",
	)
}

@(test)
test_blk3_call_ret_boundary :: proc(t: ^T.T) {
	log.info("testing block3 CALL/RET with boundary target addresses")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	// target = 0x0000
	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.write_mmu(mmu, u16(0xC001), u8(0x00))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))

	Comp.CALL_UNCOND(c, u8(0))
	Comp.CALL_UNCOND(c, u8(0))
	Comp.CALL_UNCOND(c, u8(0))
	T.expect(t, Comp.get_pc(c) == u16(0x0000), "expected PC=0x0000")

	Comp.RET(c)
	Comp.RET(c)
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC restored to 0xC002")
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP restored",
	)
}

// --- RETI ---

@(test)
test_blk3_reti :: proc(t: ^T.T) {
	log.info("testing block3 RETI instruction")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	Comp.write_mmu(mmu, u16(0xC000), u8(0x50))
	Comp.write_mmu(mmu, u16(0xC001), u8(0x81))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))

	// push a return address via CALL
	Comp.CALL_UNCOND(c, u8(0))
	Comp.CALL_UNCOND(c, u8(0))
	Comp.CALL_UNCOND(c, u8(0))

	c.ime = false

	// RETI: 2 cycles, then IME=true
	Comp.RETI(c) // cycle 1
	Comp.RETI(c) // cycle 2: sets PC, enables IME

	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC restored after RETI")
	T.expect(t, c.ime == true, "expected IME=true after RETI")
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP restored after RETI",
	)
}

// --- RET_COND ---

@(test)
test_blk3_ret_cond :: proc(t: ^T.T) {
	log.info("testing block3 RET_COND taken and not-taken")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	Comp.write_mmu(mmu, u16(0xC000), u8(0x34))
	Comp.write_mmu(mmu, u16(0xC001), u8(0x12))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))

	// helper: push return addr
	push_return_addr :: proc(c: ^Comp.Cpu, mmu: ^Comp.Mmu) {
		Comp.write_mmu(mmu, u16(0xC000), u8(0x34))
		Comp.write_mmu(mmu, u16(0xC001), u8(0x12))
		Comp.set_pc(c, u16(0xC000))
		Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
		Comp.CALL_UNCOND(c, u8(0))
		Comp.CALL_UNCOND(c, u8(0))
		Comp.CALL_UNCOND(c, u8(0))
	}

	push_return_addr(c, mmu)
	sp_after_call := Comp.get_register16(c.r, c.r16, Comp.Register16.sp)

	// RET NZ (y=0): Z=false → taken
	Comp.update_flags(c, false, false, false, false)
	Comp.RET_COND(c, u8(0)) // cycle 1: sets pending
	Comp.RET_COND(c, u8(0)) // cycle 2: reads lo
	Comp.RET_COND(c, u8(0)) // cycle 3: reads hi
	Comp.RET_COND(c, u8(0)) // cycle 4: sets PC, SP+=2
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC restored via RET NZ")
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP restored after taken RET NZ",
	)

	// RET Z (y=1): Z=false → not taken
	push_return_addr(c, mmu)
	pc_in_handler := Comp.get_pc(c)
	Comp.update_flags(c, false, false, false, false)
	Comp.RET_COND(c, u8(1)) // single cycle: not taken
	T.expect(t, Comp.get_pc(c) == pc_in_handler, "expected PC unchanged for not-taken RET Z")
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == sp_after_call,
		"expected SP unchanged for not-taken RET Z",
	)

	// RET C (y=3): C=true → taken
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, sp_after_call)
	Comp.update_flags(c, false, false, false, true)
	Comp.RET_COND(c, u8(3))
	Comp.RET_COND(c, u8(3))
	Comp.RET_COND(c, u8(3))
	Comp.RET_COND(c, u8(3))
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC restored via RET C")

	// RET NC (y=2): C=true → not taken
	push_return_addr(c, mmu)
	pc_in_handler = Comp.get_pc(c)
	Comp.update_flags(c, false, false, false, true)
	Comp.RET_COND(c, u8(2))
	T.expect(t, Comp.get_pc(c) == pc_in_handler, "expected PC unchanged for not-taken RET NC")
}

// --- CALL_COND ---

@(test)
test_blk3_call_cond :: proc(t: ^T.T) {
	log.info("testing block3 CALL_COND taken and not-taken")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	Comp.write_mmu(mmu, u16(0xC000), u8(0x50))
	Comp.write_mmu(mmu, u16(0xC001), u8(0x81))

	// CALL NZ (y=0): Z=false → taken → target 0x8150
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
	Comp.update_flags(c, false, false, false, false)
	Comp.CALL_COND(c, u8(0))  // cycle 1: sets pending=.CALL_COND
	Comp.CALL_COND(c, u8(0))  // cycle 2: delegates, CALL_UNCOND reads lo
	Comp.CALL_UNCOND(c, u8(0)) // cycle 3: reads hi
	Comp.CALL_UNCOND(c, u8(0)) // cycle 4: pushes, sets PC
	T.expect(t, Comp.get_pc(c) == u16(0x8150), "expected PC=0x8150 for taken CALL NZ")
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC1FE),
		"expected SP decremented for taken CALL NZ",
	)

	// CALL Z (y=1): Z=false → not taken; PC advances past 2 operand bytes
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
	Comp.update_flags(c, false, false, false, false)
	Comp.CALL_COND(c, u8(1))
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC advanced by 2 for not-taken CALL Z")
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP unchanged for not-taken CALL Z",
	)

	// CALL C (y=3): C=true → taken
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
	Comp.update_flags(c, false, false, false, true)
	Comp.CALL_COND(c, u8(3))
	Comp.CALL_COND(c, u8(3))
	Comp.CALL_UNCOND(c, u8(3))
	Comp.CALL_UNCOND(c, u8(3))
	T.expect(t, Comp.get_pc(c) == u16(0x8150), "expected PC=0x8150 for taken CALL C")

	// CALL NC (y=2): C=true → not taken
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
	Comp.update_flags(c, false, false, false, true)
	Comp.CALL_COND(c, u8(2))
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC advanced by 2 for not-taken CALL NC")
}

// --- JP_UNCOND_CB ---

@(test)
test_blk3_jp_uncond :: proc(t: ^T.T) {
	log.info("testing block3 JP u16 unconditional")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	// target = 0x8150
	Comp.write_mmu(mmu, u16(0xC000), u8(0x50))
	Comp.write_mmu(mmu, u16(0xC001), u8(0x81))
	Comp.set_pc(c, u16(0xC000))
	Comp.JP_UNCOND_CB(c) // cycle 1: sets pending
	Comp.JP_UNCOND_CB(c) // cycle 2: reads lo
	Comp.JP_UNCOND_CB(c) // cycle 3: reads hi
	Comp.JP_UNCOND_CB(c) // cycle 4: sets PC
	T.expect(t, Comp.get_pc(c) == u16(0x8150), "expected PC=0x8150")

	// boundary: target = 0x0000
	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.write_mmu(mmu, u16(0xC001), u8(0x00))
	Comp.set_pc(c, u16(0xC000))
	Comp.JP_UNCOND_CB(c)
	Comp.JP_UNCOND_CB(c)
	Comp.JP_UNCOND_CB(c)
	Comp.JP_UNCOND_CB(c)
	T.expect(t, Comp.get_pc(c) == u16(0x0000), "expected PC=0x0000")

	// boundary: target = 0xFFFF
	Comp.write_mmu(mmu, u16(0xC000), u8(0xFF))
	Comp.write_mmu(mmu, u16(0xC001), u8(0xFF))
	Comp.set_pc(c, u16(0xC000))
	Comp.JP_UNCOND_CB(c)
	Comp.JP_UNCOND_CB(c)
	Comp.JP_UNCOND_CB(c)
	Comp.JP_UNCOND_CB(c)
	T.expect(t, Comp.get_pc(c) == u16(0xFFFF), "expected PC=0xFFFF")
}

// --- JP_COND ---

@(test)
test_blk3_jp_cond :: proc(t: ^T.T) {
	log.info("testing block3 JP cc, u16")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	Comp.write_mmu(mmu, u16(0xC000), u8(0x50))
	Comp.write_mmu(mmu, u16(0xC001), u8(0x81))

	// JP NZ (y=0): Z=false → taken
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, false, false, false, false)
	Comp.JP_COND(c, u8(0))
	Comp.JP_COND(c, u8(0))
	Comp.JP_COND(c, u8(0))
	Comp.JP_COND(c, u8(0))
	T.expect(t, Comp.get_pc(c) == u16(0x8150), "expected PC=0x8150 for taken JP NZ")

	// JP NZ (y=0): Z=true → not taken; PC advances past 2 operand bytes
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, true, false, false, false)
	Comp.JP_COND(c, u8(0))
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC advanced for not-taken JP NZ")

	// JP Z (y=1): Z=true → taken
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, true, false, false, false)
	Comp.JP_COND(c, u8(1))
	Comp.JP_COND(c, u8(1))
	Comp.JP_COND(c, u8(1))
	Comp.JP_COND(c, u8(1))
	T.expect(t, Comp.get_pc(c) == u16(0x8150), "expected PC=0x8150 for taken JP Z")

	// JP Z (y=1): Z=false → not taken
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, false, false, false, false)
	Comp.JP_COND(c, u8(1))
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC advanced for not-taken JP Z")

	// JP NC (y=2): C=false → taken
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, false, false, false, false)
	Comp.JP_COND(c, u8(2))
	Comp.JP_COND(c, u8(2))
	Comp.JP_COND(c, u8(2))
	Comp.JP_COND(c, u8(2))
	T.expect(t, Comp.get_pc(c) == u16(0x8150), "expected PC=0x8150 for taken JP NC")

	// JP C (y=3): C=false → not taken
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, false, false, false, false)
	Comp.JP_COND(c, u8(3))
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC advanced for not-taken JP C")

	// JP C (y=3): C=true → taken
	Comp.set_pc(c, u16(0xC000))
	Comp.update_flags(c, false, false, false, true)
	Comp.JP_COND(c, u8(3))
	Comp.JP_COND(c, u8(3))
	Comp.JP_COND(c, u8(3))
	Comp.JP_COND(c, u8(3))
	T.expect(t, Comp.get_pc(c) == u16(0x8150), "expected PC=0x8150 for taken JP C")
}

// --- LDH ---

@(test)
test_blk3_ldh :: proc(t: ^T.T) {
	log.info("testing block3 LDH (u8), A")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	// simple: n=0x80 → write A to 0xFF80 (HRAM)
	Comp.write_mmu(mmu, u16(0xC000), u8(0x80))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x42))
	Comp.LDH(c, u8(0))
	T.expect(t, Comp.get_pc(c) == u16(0xC001), "expected PC advanced after LDH")
	T.expect(t, Comp.read_mmu(mmu, u16(0xFF80)) == u8(0x42), "expected 0x42 at 0xFF80")

	// n=0x90 → 0xFF90 (HRAM)
	Comp.write_mmu(mmu, u16(0xC001), u8(0x90))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x55))
	Comp.LDH(c, u8(0))
	T.expect(t, Comp.read_mmu(mmu, u16(0xFF90)) == u8(0x55), "expected 0x55 at 0xFF90")

	// boundary: n=0xFE → 0xFFFE (last HRAM byte)
	Comp.write_mmu(mmu, u16(0xC002), u8(0xFE))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x1F))
	Comp.LDH(c, u8(0))
	T.expect(t, Comp.read_mmu(mmu, u16(0xFFFE)) == u8(0x1F), "expected 0x1F at 0xFFFE")

	// A unchanged after LDH
	T.expect(
		t,
		Comp.get_register8(c.r, Comp.Register8.a) == u8(0x1F),
		"expected A unchanged after LDH",
	)
}

// --- LDH_A ---

@(test)
test_blk3_ldh_a :: proc(t: ^T.T) {
	log.info("testing block3 LDH A, (u8)")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	// n=0x80 → read from 0xFF80 (HRAM)
	Comp.write_mmu(mmu, u16(0xFF80), u8(0xAB))
	Comp.write_mmu(mmu, u16(0xC000), u8(0x80))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.LDH_A(c, u8(0))
	T.expect(t, Comp.get_pc(c) == u16(0xC001), "expected PC advanced after LDH_A")
	T.expect(
		t,
		Comp.get_register8(c.r, Comp.Register8.a) == u8(0xAB),
		"expected A=0xAB after LDH_A",
	)

	// n=0x90 → 0xFF90 (HRAM)
	Comp.write_mmu(mmu, u16(0xFF90), u8(0x77))
	Comp.write_mmu(mmu, u16(0xC001), u8(0x90))
	Comp.LDH_A(c, u8(0))
	T.expect(
		t,
		Comp.get_register8(c.r, Comp.Register8.a) == u8(0x77),
		"expected A=0x77 from 0xFF90",
	)

	// verify no side effects on other registers
	T.expect(
		t,
		Comp.get_register8(c.r, Comp.Register8.b) == u8(0x00),
		"expected B unchanged",
	)
}

// --- LD (C), A / LD A, (C) ---

@(test)
test_blk3_ld_c_a :: proc(t: ^T.T) {
	log.info("testing block3 LD (C), A")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	// C=0x80, A=0x42 → write 0x42 to 0xFF80
	Comp.set_register8(c.r, Comp.Register8.c, u8(0x80))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x42))
	Comp.LD_C_A(c, u8(0))
	T.expect(t, Comp.read_mmu(mmu, u16(0xFF80)) == u8(0x42), "expected 0x42 at 0xFF80")

	// boundary: C=0x82 → 0xFF82 (HRAM)
	Comp.set_register8(c.r, Comp.Register8.c, u8(0x82))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x11))
	Comp.LD_C_A(c, u8(0))
	T.expect(t, Comp.read_mmu(mmu, u16(0xFF82)) == u8(0x11), "expected 0x11 at 0xFF82")

	// registers unchanged after write
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x11), "expected A unchanged")
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.c) == u8(0x82), "expected C unchanged")
}

@(test)
test_blk3_ld_a_c :: proc(t: ^T.T) {
	log.info("testing block3 LD A, (C)")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	// write to 0xFF82 (HRAM), read via C=0x82
	Comp.write_mmu(mmu, u16(0xFF82), u8(0xBB))
	Comp.set_register8(c.r, Comp.Register8.c, u8(0x82))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.LD_A_C(c, u8(0))
	T.expect(
		t,
		Comp.get_register8(c.r, Comp.Register8.a) == u8(0xBB),
		"expected A=0xBB from 0xFF82",
	)

	// C=0x85 → 0xFF85 (HRAM)
	Comp.write_mmu(mmu, u16(0xFF85), u8(0x33))
	Comp.set_register8(c.r, Comp.Register8.c, u8(0x85))
	Comp.LD_A_C(c, u8(0))
	T.expect(
		t,
		Comp.get_register8(c.r, Comp.Register8.a) == u8(0x33),
		"expected A=0x33 from 0xFF85",
	)

	// C unchanged after read
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.c) == u8(0x85), "expected C unchanged")
}

// --- LD (u16), A / LD A, (u16) ---

@(test)
test_blk3_ld_imm16_a :: proc(t: ^T.T) {
	log.info("testing block3 LD (u16), A")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	// operand at 0xC000: lo=0x00, hi=0xC1 → address 0xC100
	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.write_mmu(mmu, u16(0xC001), u8(0xC1))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x77))

	Comp.LD_IMM16_A(c, u8(0)) // cycle 1: reads lo
	T.expect(t, Comp.get_pc(c) == u16(0xC001), "expected PC=0xC001 after cycle 1")

	Comp.LD_IMM16_A(c, u8(0)) // cycle 2: reads hi
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC=0xC002 after cycle 2")

	Comp.LD_IMM16_A(c, u8(0)) // cycle 3: writes A to 0xC100
	T.expect(t, Comp.read_mmu(mmu, u16(0xC100)) == u8(0x77), "expected 0x77 at 0xC100")
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x77), "expected A unchanged")
}

@(test)
test_blk3_ld_a_imm16 :: proc(t: ^T.T) {
	log.info("testing block3 LD A, (u16)")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	// source 0xC100 = 0xAB; operand at 0xC000
	Comp.write_mmu(mmu, u16(0xC100), u8(0xAB))
	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.write_mmu(mmu, u16(0xC001), u8(0xC1))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))

	Comp.LD_A_IMM16(c, u8(0))
	Comp.LD_A_IMM16(c, u8(0))
	Comp.LD_A_IMM16(c, u8(0))
	T.expect(
		t,
		Comp.get_register8(c.r, Comp.Register8.a) == u8(0xAB),
		"expected A=0xAB after LD A,(u16)",
	)
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC=0xC002")

	// boundary: source address 0x0000
	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.write_mmu(mmu, u16(0xC001), u8(0x00))
	Comp.set_pc(c, u16(0xC000))
	Comp.LD_A_IMM16(c, u8(0))
	Comp.LD_A_IMM16(c, u8(0))
	Comp.LD_A_IMM16(c, u8(0))
	// just verify it completes without panic; value from 0x0000 is boot ROM
	T.expect(t, Comp.get_pc(c) == u16(0xC002), "expected PC=0xC002 for 0x0000 source")
}

// --- RST ---

@(test)
test_blk3_rst :: proc(t: ^T.T) {
	log.info("testing block3 RST instruction")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	// RST y=1 → vector 0x0008; return addr = 0xC042
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
	Comp.set_pc(c, u16(0xC042))
	Comp.RST(c, u8(1))
	Comp.RST(c, c.decoding_imm16_reg)
	Comp.RST(c, c.decoding_imm16_reg)
	Comp.RST(c, c.decoding_imm16_reg)

	T.expect(t, Comp.get_pc(c) == u16(0x0008), "expected PC=0x0008 after RST 1")
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC1FE),
		"expected SP decremented by 2",
	)
	hi := Comp.read_mmu(mmu, u16(0xC1FF))
	lo := Comp.read_mmu(mmu, u16(0xC1FE))
	T.expect(t, hi == u8(0xC0), "expected hi byte of return addr 0xC042 on stack")
	T.expect(t, lo == u8(0x42), "expected lo byte of return addr 0xC042 on stack")

	// RST y=0 → vector 0x0000
	Comp.set_pc(c, u16(0xC010))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
	Comp.RST(c, u8(0))
	Comp.RST(c, c.decoding_imm16_reg)
	Comp.RST(c, c.decoding_imm16_reg)
	Comp.RST(c, c.decoding_imm16_reg)
	T.expect(t, Comp.get_pc(c) == u16(0x0000), "expected PC=0x0000 after RST 0")

	// RST y=7 → vector 0x0038
	Comp.set_pc(c, u16(0xC010))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
	Comp.RST(c, u8(7))
	Comp.RST(c, c.decoding_imm16_reg)
	Comp.RST(c, c.decoding_imm16_reg)
	Comp.RST(c, c.decoding_imm16_reg)
	T.expect(t, Comp.get_pc(c) == u16(0x0038), "expected PC=0x0038 after RST 7")

	// RST y=4 → vector 0x0020
	Comp.set_pc(c, u16(0xC010))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
	Comp.RST(c, u8(4))
	Comp.RST(c, c.decoding_imm16_reg)
	Comp.RST(c, c.decoding_imm16_reg)
	Comp.RST(c, c.decoding_imm16_reg)
	T.expect(t, Comp.get_pc(c) == u16(0x0020), "expected PC=0x0020 after RST 4")
}

// --- ADD SP, e8 ---

@(test)
test_blk3_add_sp :: proc(t: ^T.T) {
	log.info("testing block3 ADD SP, e8")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	flags: Comp.Flags

	// positive offset: SP=0xC200, e8=0x10 → SP=0xC210; no flags
	Comp.write_mmu(mmu, u16(0xC000), u8(0x10))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
	Comp.ADD_SP(c, u8(0))
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC210),
		"expected SP=0xC210",
	)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// negative offset: SP=0xC210, e8=0xF0 (signed -16) → SP=0xC200
	Comp.write_mmu(mmu, u16(0xC001), u8(0xF0))
	Comp.ADD_SP(c, u8(0))
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP=0xC200 after negative offset",
	)
	Comp.get_flags(c, &flags)
	// Z is always 0 for ADD SP
	T.expect(t, flags.zero == false, "expected Z=0 always for ADD SP")
	T.expect(t, flags.subtraction == false, "expected N=0 always for ADD SP")

	// half-carry: SP low byte nibble sum overflows 0x0F
	// SP=0xC008, e8=0x0A: nibble (0x8+0xA)=0x12 > 0x0F → H=1
	Comp.write_mmu(mmu, u16(0xC002), u8(0x0A))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC008))
	Comp.ADD_SP(c, u8(0))
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC012),
		"expected SP=0xC012",
	)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, true, false)

	// carry: SP low byte + e8 overflows 0xFF
	// SP=0xC0F0, e8=0x20: 0xF0+0x20=0x110 → C=1
	Comp.write_mmu(mmu, u16(0xC003), u8(0x20))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC0F0))
	Comp.ADD_SP(c, u8(0))
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// both H and C: SP low byte=0xFF, e8=0x01
	Comp.write_mmu(mmu, u16(0xC004), u8(0x01))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC0FF))
	Comp.ADD_SP(c, u8(0))
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, true, true)

	// Z is always 0 even when SP result would be 0
	Comp.write_mmu(mmu, u16(0xC005), u8(0x00))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0x0000))
	Comp.ADD_SP(c, u8(0))
	Comp.get_flags(c, &flags)
	T.expect(t, flags.zero == false, "expected Z=0 even when SP=0x0000")
}

// --- LD HL, SP+e8 ---

@(test)
test_blk3_ld_hl_spe8 :: proc(t: ^T.T) {
	log.info("testing block3 LD HL, SP+e8")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	flags: Comp.Flags

	// positive: SP=0xC200, e8=0x10 → HL=0xC210, SP unchanged
	Comp.write_mmu(mmu, u16(0xC000), u8(0x10))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC200))
	Comp.LD_HL(c, u8(0))
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0xC210),
		"expected HL=0xC210",
	)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP unchanged",
	)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// negative: SP=0xC210, e8=0xF0 (-16) → HL=0xC200
	Comp.write_mmu(mmu, u16(0xC001), u8(0xF0))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC210))
	Comp.LD_HL(c, u8(0))
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0xC200),
		"expected HL=0xC200",
	)
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.sp) == u16(0xC210),
		"expected SP still 0xC210",
	)

	// half-carry: SP=0xC008, e8=0x0A → H=1
	Comp.write_mmu(mmu, u16(0xC002), u8(0x0A))
	Comp.set_register16(c.r, c.r16, Comp.Register16.sp, u16(0xC008))
	Comp.LD_HL(c, u8(0))
	T.expect(
		t,
		Comp.get_register16(c.r, c.r16, Comp.Register16.hl) == u16(0xC012),
		"expected HL=0xC012",
	)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, true, false)

	// Z and N always 0
	T.expect(t, flags.zero == false, "expected Z=0 always")
	T.expect(t, flags.subtraction == false, "expected N=0 always")
}

// --- IMM_ALU ---

@(test)
test_blk3_imm_add :: proc(t: ^T.T) {
	log.info("testing block3 IMM ADD (y=0)")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	flags: Comp.Flags

	// simple: A=0x10 + imm=0x05 → A=0x15
	Comp.write_mmu(mmu, u16(0xC000), u8(0x05))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x10))
	Comp.IMM_ALU(c, u8(0)) // cycle 1: reads imm from PC
	Comp.IMM_ALU(c, u8(0)) // cycle 2: executes
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x15), "expected A=0x15")
	check_flags(t, &flags, false, false, false, false)

	// half-carry: A=0x0F + imm=0x01
	Comp.write_mmu(mmu, u16(0xC001), u8(0x01))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x0F))
	Comp.IMM_ALU(c, u8(0))
	Comp.IMM_ALU(c, u8(0))
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x10), "expected A=0x10")
	check_flags(t, &flags, false, false, true, false)

	// overflow: A=0xFF + imm=0x01 → A=0x00, Z=1, H=1, C=1
	Comp.write_mmu(mmu, u16(0xC002), u8(0x01))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.IMM_ALU(c, u8(0))
	Comp.IMM_ALU(c, u8(0))
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	check_flags(t, &flags, true, false, true, true)

	// add zero: A unchanged
	Comp.write_mmu(mmu, u16(0xC003), u8(0x00))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x42))
	Comp.IMM_ALU(c, u8(0))
	Comp.IMM_ALU(c, u8(0))
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x42), "expected A=0x42")
}

@(test)
test_blk3_imm_sub :: proc(t: ^T.T) {
	log.info("testing block3 IMM SUB (y=2)")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	flags: Comp.Flags

	// simple: A=0x20 - imm=0x10 → A=0x10
	Comp.write_mmu(mmu, u16(0xC000), u8(0x10))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x20))
	Comp.IMM_ALU(c, u8(2))
	Comp.IMM_ALU(c, u8(2))
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x10), "expected A=0x10")
	check_flags(t, &flags, false, true, false, false)

	// exact zero: A=N flag set
	Comp.write_mmu(mmu, u16(0xC001), u8(0x10))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x10))
	Comp.IMM_ALU(c, u8(2))
	Comp.IMM_ALU(c, u8(2))
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	check_flags(t, &flags, true, true, false, false)

	// underflow: A=0x00 - imm=0x01 → A=0xFF, C=1, H=1
	Comp.write_mmu(mmu, u16(0xC002), u8(0x01))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.IMM_ALU(c, u8(2))
	Comp.IMM_ALU(c, u8(2))
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xFF), "expected A=0xFF")
	check_flags(t, &flags, false, true, true, true)
}

@(test)
test_blk3_imm_and :: proc(t: ^T.T) {
	log.info("testing block3 IMM AND (y=4)")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	flags: Comp.Flags

	// 0xFF & 0x0F = 0x0F; H always set
	Comp.write_mmu(mmu, u16(0xC000), u8(0x0F))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.IMM_ALU(c, u8(4))
	Comp.IMM_ALU(c, u8(4))
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x0F), "expected A=0x0F")
	check_flags(t, &flags, false, false, true, false)

	// no matching bits → Z=1
	Comp.write_mmu(mmu, u16(0xC001), u8(0x00))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.IMM_ALU(c, u8(4))
	Comp.IMM_ALU(c, u8(4))
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	check_flags(t, &flags, true, false, true, false)
}

@(test)
test_blk3_imm_xor :: proc(t: ^T.T) {
	log.info("testing block3 IMM XOR (y=5)")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	flags: Comp.Flags

	// XOR with same value → 0x00, Z=1
	Comp.write_mmu(mmu, u16(0xC000), u8(0xA5))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xA5))
	Comp.IMM_ALU(c, u8(5))
	Comp.IMM_ALU(c, u8(5))
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	check_flags(t, &flags, true, false, false, false)

	// simple XOR
	Comp.write_mmu(mmu, u16(0xC001), u8(0x0F))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.IMM_ALU(c, u8(5))
	Comp.IMM_ALU(c, u8(5))
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xF0), "expected A=0xF0")
	check_flags(t, &flags, false, false, false, false)
}

@(test)
test_blk3_imm_or :: proc(t: ^T.T) {
	log.info("testing block3 IMM OR (y=6)")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	flags: Comp.Flags

	// 0x00 | 0x00 = 0x00, Z=1
	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.IMM_ALU(c, u8(6))
	Comp.IMM_ALU(c, u8(6))
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	check_flags(t, &flags, true, false, false, false)

	// 0xF0 | 0x0F = 0xFF
	Comp.write_mmu(mmu, u16(0xC001), u8(0x0F))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xF0))
	Comp.IMM_ALU(c, u8(6))
	Comp.IMM_ALU(c, u8(6))
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xFF), "expected A=0xFF")
	check_flags(t, &flags, false, false, false, false)
}

@(test)
test_blk3_imm_cp :: proc(t: ^T.T) {
	log.info("testing block3 IMM CP (y=7)")
	cont, c, mmu, rom, signal, jpad := setup_blk3_test(t)
	defer teardown_blk3_test(cont, c, mmu, rom, signal, jpad)
	_ = rom

	flags: Comp.Flags

	// equal: A=0x42, imm=0x42 → Z=1, A unchanged
	Comp.write_mmu(mmu, u16(0xC000), u8(0x42))
	Comp.set_pc(c, u16(0xC000))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x42))
	Comp.IMM_ALU(c, u8(7))
	Comp.IMM_ALU(c, u8(7))
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x42), "expected A preserved")
	check_flags(t, &flags, true, true, false, false)

	// A < imm: C=1
	Comp.write_mmu(mmu, u16(0xC001), u8(0x50))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x10))
	Comp.IMM_ALU(c, u8(7))
	Comp.IMM_ALU(c, u8(7))
	Comp.get_flags(c, &flags)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x10), "expected A preserved")
	check_flags(t, &flags, false, true, false, true)

	// half-borrow: H=1
	Comp.write_mmu(mmu, u16(0xC002), u8(0x01))
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x10))
	Comp.IMM_ALU(c, u8(7))
	Comp.IMM_ALU(c, u8(7))
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, true, true, false)
}
