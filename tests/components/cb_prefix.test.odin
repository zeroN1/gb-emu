package components_test

import Comp "../../components"
import Sys "../../system"
import "core:log"
import T "core:testing"

// Sets up CPU + MMU + ROM for CB prefix tests.
// HL indirect ops write to WRAM (0xC000–0xDFFF); no SignalBus/Joypad needed.
setup_cb_test :: proc(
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

teardown_cb_test :: proc(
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

// --- CB_RLC ---

@(test)
test_cb_rlc :: proc(t: ^T.T) {
	log.info("testing CB RLC (rotate left circular)")
	cont, c, mmu, rom := setup_cb_test(t)
	defer teardown_cb_test(cont, c, mmu, rom)
	_ = rom

	flags: Comp.Flags
	a := u8(Comp.Register8.a)
	b := u8(Comp.Register8.b)

	// simple: 0x85 (10000101) → bit7=1 wraps to bit0; result=0x0B (00001011), C=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x85))
	Comp.CB_RLC(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x0B), "expected A=0x0B")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// no carry: 0x01 → 0x02, C=0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x01))
	Comp.update_flags(c, true, true, true, true)
	Comp.CB_RLC(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x02), "expected A=0x02")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// boundary: 0x80 → 0x01, C=1 (single bit wrap)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x80))
	Comp.CB_RLC(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x01), "expected A=0x01")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// boundary: 0xFF → 0xFF, C=1 (all bits set; shift is idempotent)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.CB_RLC(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xFF), "expected A=0xFF")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// zero result: 0x00 → 0x00, Z=1, C=0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.CB_RLC(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, false)

	// non-A register (B): 0xC0 → 0x81, C=1
	Comp.set_register8(c.r, Comp.Register8.b, u8(0xC0))
	Comp.CB_RLC(c, b)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.b) == u8(0x81), "expected B=0x81")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// HL indirect: write 0x85 to WRAM, run via z=6, verify mem updated
	hl_addr := u16(0xC000)
	Comp.write_mmu(mmu, hl_addr, u8(0x85))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, hl_addr)
	Comp.CB_RLC(c, u8(6))
	T.expect(t, Comp.read_mmu(mmu, hl_addr) == u8(0x0B), "expected (HL)=0x0B")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)
}

// --- CB_RRC ---

@(test)
test_cb_rrc :: proc(t: ^T.T) {
	log.info("testing CB RRC (rotate right circular)")
	cont, c, mmu, rom := setup_cb_test(t)
	defer teardown_cb_test(cont, c, mmu, rom)
	_ = rom

	flags: Comp.Flags
	a := u8(Comp.Register8.a)

	// 0x01 → bit0=1 wraps to bit7; result=0x80, C=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x01))
	Comp.CB_RRC(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x80), "expected A=0x80")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// 0x80 → bit0=0, bit7=1 shifts right; result=0x40, C=0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x80))
	Comp.CB_RRC(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x40), "expected A=0x40")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// boundary: 0xFF → 0xFF, C=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.CB_RRC(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xFF), "expected A=0xFF")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// zero: 0x00 → 0x00, Z=1, C=0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.CB_RRC(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, false)

	// alternating: 0xAA (10101010) → 0x55 (01010101), C=0 (bit0=0)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xAA))
	Comp.CB_RRC(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x55), "expected A=0x55")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// HL indirect: 0x81 → 0xC0, C=1
	hl_addr := u16(0xC000)
	Comp.write_mmu(mmu, hl_addr, u8(0x81))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, hl_addr)
	Comp.CB_RRC(c, u8(6))
	T.expect(t, Comp.read_mmu(mmu, hl_addr) == u8(0xC0), "expected (HL)=0xC0")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)
}

// --- CB_RL ---

@(test)
test_cb_rl :: proc(t: ^T.T) {
	log.info("testing CB RL (rotate left through carry)")
	cont, c, mmu, rom := setup_cb_test(t)
	defer teardown_cb_test(cont, c, mmu, rom)
	_ = rom

	flags: Comp.Flags
	a := u8(Comp.Register8.a)

	// carry=0, 0x85 (10000101) → shift left, bit0 gets old carry (0); result=0x0A, C=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x85))
	Comp.update_flags(c, false, false, false, false)
	Comp.CB_RL(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x0A), "expected A=0x0A")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// carry=1, 0x85 → result=0x0B, C=1 (old carry shifts in as bit0)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x85))
	Comp.update_flags(c, false, false, false, true)
	Comp.CB_RL(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x0B), "expected A=0x0B")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// carry=0, 0x80 → result=0x00, Z=1, C=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x80))
	Comp.update_flags(c, false, false, false, false)
	Comp.CB_RL(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, true)

	// carry=1, 0x00 → result=0x01, Z=0, C=0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.update_flags(c, false, false, false, true)
	Comp.CB_RL(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x01), "expected A=0x01")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// carry=0, 0x00 → 0x00, Z=1, C=0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.update_flags(c, false, false, false, false)
	Comp.CB_RL(c, a)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, false)

	// HL indirect: 0x85, carry=0 → (HL)=0x0A
	hl_addr := u16(0xC000)
	Comp.write_mmu(mmu, hl_addr, u8(0x85))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, hl_addr)
	Comp.update_flags(c, false, false, false, false)
	Comp.CB_RL(c, u8(6))
	T.expect(t, Comp.read_mmu(mmu, hl_addr) == u8(0x0A), "expected (HL)=0x0A")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)
}

// --- CB_RR ---

@(test)
test_cb_rr :: proc(t: ^T.T) {
	log.info("testing CB RR (rotate right through carry)")
	cont, c, mmu, rom := setup_cb_test(t)
	defer teardown_cb_test(cont, c, mmu, rom)
	_ = rom

	flags: Comp.Flags
	a := u8(Comp.Register8.a)

	// carry=0, 0x01 → shift right, bit7 gets old carry (0); result=0x00, Z=1, C=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x01))
	Comp.update_flags(c, false, false, false, false)
	Comp.CB_RR(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, true)

	// carry=1, 0x01 → bit7 gets 1; result=0x80, C=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x01))
	Comp.update_flags(c, false, false, false, true)
	Comp.CB_RR(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x80), "expected A=0x80")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// carry=0, 0x80 → result=0x40, C=0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x80))
	Comp.update_flags(c, false, false, false, false)
	Comp.CB_RR(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x40), "expected A=0x40")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// carry=1, 0x00 → result=0x80, Z=0, C=0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.update_flags(c, false, false, false, true)
	Comp.CB_RR(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x80), "expected A=0x80")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// boundary: 0xFF, carry=1 → result=0xFF, C=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.update_flags(c, false, false, false, true)
	Comp.CB_RR(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xFF), "expected A=0xFF")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// HL indirect: 0x01, carry=0 → (HL)=0x00, Z=1, C=1
	hl_addr := u16(0xC000)
	Comp.write_mmu(mmu, hl_addr, u8(0x01))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, hl_addr)
	Comp.update_flags(c, false, false, false, false)
	Comp.CB_RR(c, u8(6))
	T.expect(t, Comp.read_mmu(mmu, hl_addr) == u8(0x00), "expected (HL)=0x00")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, true)
}

// --- CB_SLA ---

@(test)
test_cb_sla :: proc(t: ^T.T) {
	log.info("testing CB SLA (shift left arithmetic)")
	cont, c, mmu, rom := setup_cb_test(t)
	defer teardown_cb_test(cont, c, mmu, rom)
	_ = rom

	flags: Comp.Flags
	a := u8(Comp.Register8.a)

	// 0x85 (10000101) → shift left, bit0=0 always; result=0x0A, C=1 (bit7 was 1)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x85))
	Comp.CB_SLA(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x0A), "expected A=0x0A")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// 0x01 → 0x02, C=0 (bit7 was 0)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x01))
	Comp.CB_SLA(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x02), "expected A=0x02")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// boundary: 0x80 → 0x00, Z=1, C=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x80))
	Comp.CB_SLA(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, true)

	// 0x40 → 0x80, C=0 (bit7 was 0; bit6 shifts to bit7)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x40))
	Comp.CB_SLA(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x80), "expected A=0x80")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// zero: 0x00 → 0x00, Z=1, C=0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.CB_SLA(c, a)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, false)

	// HL indirect: 0x85 → (HL)=0x0A
	hl_addr := u16(0xC000)
	Comp.write_mmu(mmu, hl_addr, u8(0x85))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, hl_addr)
	Comp.CB_SLA(c, u8(6))
	T.expect(t, Comp.read_mmu(mmu, hl_addr) == u8(0x0A), "expected (HL)=0x0A")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)
}

// --- CB_SRA ---

@(test)
test_cb_sra :: proc(t: ^T.T) {
	log.info("testing CB SRA (shift right arithmetic, bit7 sign-extended)")
	cont, c, mmu, rom := setup_cb_test(t)
	defer teardown_cb_test(cont, c, mmu, rom)
	_ = rom

	flags: Comp.Flags
	a := u8(Comp.Register8.a)

	// 0x85 (10000101): bit7=1 preserved, bit0=1 → C=1; result=0xC2 (11000010)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x85))
	Comp.CB_SRA(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xC2), "expected A=0xC2")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// 0x01: bit7=0, bit0=1 → result=0x00, Z=1, C=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x01))
	Comp.CB_SRA(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, true)

	// 0x80 (10000000): bit7=1 preserved, bit0=0 → result=0xC0, C=0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x80))
	Comp.CB_SRA(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xC0), "expected A=0xC0")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// 0x02: bit7=0 preserved as 0, bit0=0; result=0x01, C=0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x02))
	Comp.CB_SRA(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x01), "expected A=0x01")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// boundary: 0xFF → 0xFF (bit7=1 preserved, bit0=1 → C=1)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.CB_SRA(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xFF), "expected A=0xFF")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// HL indirect: 0x85 → (HL)=0xC2
	hl_addr := u16(0xC000)
	Comp.write_mmu(mmu, hl_addr, u8(0x85))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, hl_addr)
	Comp.CB_SRA(c, u8(6))
	T.expect(t, Comp.read_mmu(mmu, hl_addr) == u8(0xC2), "expected (HL)=0xC2")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)
}

// --- CB_SWAP ---

@(test)
test_cb_swap :: proc(t: ^T.T) {
	log.info("testing CB SWAP (swap high and low nibbles)")
	cont, c, mmu, rom := setup_cb_test(t)
	defer teardown_cb_test(cont, c, mmu, rom)
	_ = rom

	flags: Comp.Flags
	a := u8(Comp.Register8.a)
	b := u8(Comp.Register8.b)

	// simple: 0x12 → 0x21
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x12))
	Comp.CB_SWAP(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x21), "expected A=0x21")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// 0xAB → 0xBA
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xAB))
	Comp.CB_SWAP(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xBA), "expected A=0xBA")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// boundary: 0x00 → 0x00, Z=1; prior flags cleared
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.update_flags(c, false, true, true, true)
	Comp.CB_SWAP(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, false)

	// boundary: 0xF0 → 0x0F
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xF0))
	Comp.CB_SWAP(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x0F), "expected A=0x0F")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// boundary: 0x0F → 0xF0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x0F))
	Comp.CB_SWAP(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xF0), "expected A=0xF0")

	// double swap restores original
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x3C))
	Comp.CB_SWAP(c, a)
	Comp.CB_SWAP(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x3C), "expected A restored to 0x3C")

	// non-A register
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x57))
	Comp.CB_SWAP(c, b)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.b) == u8(0x75), "expected B=0x75")

	// HL indirect: 0x12 → (HL)=0x21
	hl_addr := u16(0xC000)
	Comp.write_mmu(mmu, hl_addr, u8(0x12))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, hl_addr)
	Comp.CB_SWAP(c, u8(6))
	T.expect(t, Comp.read_mmu(mmu, hl_addr) == u8(0x21), "expected (HL)=0x21")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)
}

// --- CB_SRL ---

@(test)
test_cb_srl :: proc(t: ^T.T) {
	log.info("testing CB SRL (shift right logical, bit7 always 0)")
	cont, c, mmu, rom := setup_cb_test(t)
	defer teardown_cb_test(cont, c, mmu, rom)
	_ = rom

	flags: Comp.Flags
	a := u8(Comp.Register8.a)

	// 0x85 (10000101) → 0x42 (01000010), C=1 (bit0 was 1); bit7 always 0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x85))
	Comp.CB_SRL(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x42), "expected A=0x42")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// 0x01 → 0x00, Z=1, C=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x01))
	Comp.CB_SRL(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, true)

	// 0x80 → 0x40, C=0 (bit7 → 0, not sign-extended unlike SRA)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x80))
	Comp.CB_SRL(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x40), "expected A=0x40")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, false)

	// zero: 0x00 → 0x00, Z=1, C=0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.CB_SRL(c, a)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, false, false)

	// boundary: 0xFF → 0x7F, C=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.CB_SRL(c, a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x7F), "expected A=0x7F")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)

	// HL indirect: 0x85 → (HL)=0x42
	hl_addr := u16(0xC000)
	Comp.write_mmu(mmu, hl_addr, u8(0x85))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, hl_addr)
	Comp.CB_SRL(c, u8(6))
	T.expect(t, Comp.read_mmu(mmu, hl_addr) == u8(0x42), "expected (HL)=0x42")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, false, true)
}

// --- CB_BIT ---

@(test)
test_cb_bit :: proc(t: ^T.T) {
	log.info("testing CB BIT (test bit y of register z)")
	cont, c, mmu, rom := setup_cb_test(t)
	defer teardown_cb_test(cont, c, mmu, rom)
	_ = rom

	flags: Comp.Flags
	a := u8(Comp.Register8.a)
	b := u8(Comp.Register8.b)

	// bit 0 clear: A=0xFE (11111110) → Z=1, N=0, H=1, C preserved
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFE))
	Comp.update_flags(c, false, false, false, true)
	Comp.CB_BIT(c, u8(0), a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xFE), "expected A unchanged")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, true, true)

	// bit 0 set: A=0x01 → Z=0, H=1, C preserved
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x01))
	Comp.update_flags(c, false, false, false, true)
	Comp.CB_BIT(c, u8(0), a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x01), "expected A unchanged")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, true, true)

	// bit 7 set: A=0x80 → Z=0
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x80))
	Comp.update_flags(c, false, false, false, false)
	Comp.CB_BIT(c, u8(7), a)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, true, false)

	// bit 7 clear: A=0x7F → Z=1
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x7F))
	Comp.CB_BIT(c, u8(7), a)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, false, true, false)

	// each bit position on 0xFF: all set → Z=0, H=1, N=0 always
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	for bit in u8(0) ..= u8(7) {
		Comp.CB_BIT(c, bit, a)
		Comp.get_flags(c, &flags)
		T.expect(t, flags.zero == false, "expected Z=0 for all bits of 0xFF")
		T.expect(t, flags.half_carry == true, "expected H=1 always for BIT")
		T.expect(t, flags.subtraction == false, "expected N=0 always for BIT")
	}

	// each bit position on 0x00: all clear → Z=1 always
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	for bit in u8(0) ..= u8(7) {
		Comp.CB_BIT(c, bit, a)
		Comp.get_flags(c, &flags)
		T.expect(t, flags.zero == true, "expected Z=1 for all bits of 0x00")
	}

	// non-A register: B=0x08, bit 3 set → Z=0
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x08))
	Comp.update_flags(c, false, false, false, false)
	Comp.CB_BIT(c, u8(3), b)
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, false, false, true, false)

	// HL indirect: (HL)=0x20; bit 5 set → Z=0; bit 4 clear → Z=1; value unchanged
	hl_addr := u16(0xC000)
	Comp.write_mmu(mmu, hl_addr, u8(0x20))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, hl_addr)
	Comp.CB_BIT(c, u8(5), u8(6))
	Comp.get_flags(c, &flags)
	T.expect(t, flags.zero == false, "expected Z=0 for bit 5 of 0x20")
	Comp.CB_BIT(c, u8(4), u8(6))
	Comp.get_flags(c, &flags)
	T.expect(t, flags.zero == true, "expected Z=1 for bit 4 of 0x20")
	T.expect(t, Comp.read_mmu(mmu, hl_addr) == u8(0x20), "expected (HL) unchanged after BIT")
}

// --- CB_RES ---

@(test)
test_cb_res :: proc(t: ^T.T) {
	log.info("testing CB RES (reset bit y of register z)")
	cont, c, mmu, rom := setup_cb_test(t)
	defer teardown_cb_test(cont, c, mmu, rom)
	_ = rom

	flags: Comp.Flags
	a := u8(Comp.Register8.a)
	b := u8(Comp.Register8.b)

	// RES bit 0: A=0xFF → 0xFE; flags unaffected
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.update_flags(c, true, true, true, true)
	Comp.CB_RES(c, u8(0), a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xFE), "expected A=0xFE")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, true, true, true)

	// RES bit 7: A=0xFF → 0x7F
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.CB_RES(c, u8(7), a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x7F), "expected A=0x7F")

	// RES bit 3: B=0xFF → 0xF7
	Comp.set_register8(c.r, Comp.Register8.b, u8(0xFF))
	Comp.CB_RES(c, u8(3), b)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.b) == u8(0xF7), "expected B=0xF7")

	// idempotent: clearing already-clear bit is a no-op
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.CB_RES(c, u8(0), a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00 (no-op)")

	// other bits unaffected: RES bit 4 of 0x55 (01010101) → 0x45 (01000101)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x55))
	Comp.CB_RES(c, u8(4), a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x45), "expected A=0x45")

	// all bit positions on 0xFF: each clears exactly one bit
	for bit in u8(0) ..= u8(7) {
		Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
		Comp.CB_RES(c, bit, a)
		expected := u8(0xFF) & ~(u8(1) << bit)
		T.expect(
			t,
			Comp.get_register8(c.r, Comp.Register8.a) == expected,
			"expected RES to clear exactly one bit",
		)
	}

	// HL indirect: (HL)=0xFF, RES bit 3 → (HL)=0xF7
	hl_addr := u16(0xC000)
	Comp.write_mmu(mmu, hl_addr, u8(0xFF))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, hl_addr)
	Comp.CB_RES(c, u8(3), u8(6))
	T.expect(t, Comp.read_mmu(mmu, hl_addr) == u8(0xF7), "expected (HL)=0xF7")
}

// --- CB_SET ---

@(test)
test_cb_set :: proc(t: ^T.T) {
	log.info("testing CB SET (set bit y of register z)")
	cont, c, mmu, rom := setup_cb_test(t)
	defer teardown_cb_test(cont, c, mmu, rom)
	_ = rom

	flags: Comp.Flags
	a := u8(Comp.Register8.a)
	b := u8(Comp.Register8.b)

	// SET bit 0: A=0x00 → 0x01; flags unaffected
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.update_flags(c, true, true, true, true)
	Comp.CB_SET(c, u8(0), a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x01), "expected A=0x01")
	Comp.get_flags(c, &flags)
	check_flags(t, &flags, true, true, true, true)

	// SET bit 7: A=0x00 → 0x80
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	Comp.CB_SET(c, u8(7), a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x80), "expected A=0x80")

	// SET bit 3: B=0x00 → 0x08
	Comp.set_register8(c.r, Comp.Register8.b, u8(0x00))
	Comp.CB_SET(c, u8(3), b)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.b) == u8(0x08), "expected B=0x08")

	// idempotent: setting already-set bit is a no-op
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	Comp.CB_SET(c, u8(0), a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xFF), "expected A=0xFF (no-op)")

	// other bits unaffected: SET bit 4 of 0xAA (10101010) → 0xBA (10111010)
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xAA))
	Comp.CB_SET(c, u8(4), a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xBA), "expected A=0xBA")

	// all bit positions on 0x00: each sets exactly one bit
	for bit in u8(0) ..= u8(7) {
		Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
		Comp.CB_SET(c, bit, a)
		expected := u8(1) << bit
		T.expect(
			t,
			Comp.get_register8(c.r, Comp.Register8.a) == expected,
			"expected SET to set exactly one bit",
		)
	}

	// HL indirect: (HL)=0x00, SET bit 5 → (HL)=0x20
	hl_addr := u16(0xC000)
	Comp.write_mmu(mmu, hl_addr, u8(0x00))
	Comp.set_register16(c.r, c.r16, Comp.Register16.hl, hl_addr)
	Comp.CB_SET(c, u8(5), u8(6))
	T.expect(t, Comp.read_mmu(mmu, hl_addr) == u8(0x20), "expected (HL)=0x20")
}

// --- RES / SET roundtrip ---

@(test)
test_cb_res_set_roundtrip :: proc(t: ^T.T) {
	log.info("testing CB RES/SET roundtrip")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	a := u8(Comp.Register8.a)

	// SET bit 3 then RES bit 3: restored to original
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x55))
	Comp.CB_SET(c, u8(3), a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x5D), "expected A=0x5D after SET")
	Comp.CB_RES(c, u8(3), a)
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x55), "expected A restored to 0x55")

	// clearing all 8 bits from 0xFF leaves A=0x00
	Comp.set_register8(c.r, Comp.Register8.a, u8(0xFF))
	for bit in u8(0) ..= u8(7) {
		Comp.CB_RES(c, bit, a)
	}
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0x00), "expected A=0x00 after clearing all bits")

	// setting all 8 bits from 0x00 leaves A=0xFF
	Comp.set_register8(c.r, Comp.Register8.a, u8(0x00))
	for bit in u8(0) ..= u8(7) {
		Comp.CB_SET(c, bit, a)
	}
	T.expect(t, Comp.get_register8(c.r, Comp.Register8.a) == u8(0xFF), "expected A=0xFF after setting all bits")
}
