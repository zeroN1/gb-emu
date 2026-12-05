package components_test

import Comp "../../components"
import Sys "../../system"
import "core:log"
import T "core:testing"

// Sets up all components needed for step_cpu to run without panicking.
// step_cpu calls sync_comp_cycles for Timer, Ppu, Apu, SerialTransfer.
setup_interrupt_test :: proc(
	t: ^T.T,
) -> (
	^Sys.Container,
	^Comp.Cpu,
	^Comp.Mmu,
	^Comp.Rom,
	^Comp.SignalBus,
	^Comp.Joypad,
	^Comp.Ticker,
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
	ticker := Comp.init_ticker(cont)
	_ = Comp.init_timer(cont)
	_ = Comp.init_ppu(cont)
	_ = Comp.init_apu(cont)
	_ = Comp.init_serialtransfer(cont)
	return cont, cpu, mmu, rom, signal, jpad, ticker
}

teardown_interrupt_test :: proc(
	cont: ^Sys.Container,
	cpu: ^Comp.Cpu,
	mmu: ^Comp.Mmu,
	rom: ^Comp.Rom,
	signal: ^Comp.SignalBus,
	jpad: ^Comp.Joypad,
	ticker: ^Comp.Ticker,
) {
	Comp.deinit_cpu(cpu)
	Comp.deinit_mmu(mmu)
	Comp.deinit_rom(rom)
	Comp.deinit_signalbus(signal)
	Comp.deinit_joypad(jpad)
	Comp.deinit_ticker(ticker)
	Comp.deinit_timer(cast(^Comp.Timer)cont.timer)
	Comp.deinit_ppu(cast(^Comp.Ppu)cont.ppu)
	Comp.deinit_apu(cast(^Comp.Apu)cont.apu)
	Comp.deinit_serialtransfer(cast(^Comp.SerialTransfer)cont.st)
	free(cont)
}

// --- VBlank interrupt dispatch ---

@(test)
test_interrupt_vblank_dispatch :: proc(t: ^T.T) {
	log.info("testing VBlank interrupt dispatch via step_cpu")
	cont, cpu, mmu, rom, signal, jpad, ticker := setup_interrupt_test(t)
	defer teardown_interrupt_test(cont, cpu, mmu, rom, signal, jpad, ticker)
	_ = rom

	// NOP at 0xC000; not reached since interrupt fires first
	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.set_pc(cpu, u16(0xC000))
	Comp.set_register16(cpu.r, cpu.r16, Comp.Register16.sp, u16(0xC200))
	cpu.ime = true

	// enable VBlank in both IF and IE
	signal.flag = 0x01 // VBlank bit 0
	signal.ie = 0x01

	Comp.step_cpu(cpu)

	T.expect(t, Comp.get_pc(cpu) == u16(0x00_40), "expected PC=0x0040 (VBlank vector)")
	T.expect(
		t,
		Comp.get_register16(cpu.r, cpu.r16, Comp.Register16.sp) == u16(0xC1FE),
		"expected SP decremented by 2",
	)
	// return address (0xC000) pushed hi-first
	hi := Comp.read_mmu(mmu, u16(0xC1FF))
	lo := Comp.read_mmu(mmu, u16(0xC1FE))
	T.expect(t, hi == u8(0xC0), "expected hi byte of return address 0xC000 on stack")
	T.expect(t, lo == u8(0x00), "expected lo byte of return address 0xC000 on stack")
	T.expect(t, cpu.ime == false, "expected IME cleared after interrupt dispatch")
	// IF flag must be cleared
	T.expect(t, (signal.flag & 0x01) == 0, "expected VBlank IF flag cleared after dispatch")
}

// --- Timer interrupt dispatch ---

@(test)
test_interrupt_timer_dispatch :: proc(t: ^T.T) {
	log.info("testing Timer interrupt dispatch via step_cpu")
	cont, cpu, mmu, rom, signal, jpad, ticker := setup_interrupt_test(t)
	defer teardown_interrupt_test(cont, cpu, mmu, rom, signal, jpad, ticker)
	_ = rom

	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.set_pc(cpu, u16(0xC000))
	Comp.set_register16(cpu.r, cpu.r16, Comp.Register16.sp, u16(0xC200))
	cpu.ime = true

	signal.flag = 0x04 // Timer bit 2
	signal.ie = 0x04

	Comp.step_cpu(cpu)

	T.expect(t, Comp.get_pc(cpu) == u16(0x00_50), "expected PC=0x0050 (Timer vector)")
	T.expect(t, cpu.ime == false, "expected IME cleared")
	T.expect(t, (signal.flag & 0x04) == 0, "expected Timer IF flag cleared")
}

// --- LcdStat interrupt dispatch ---

@(test)
test_interrupt_lcdstat_dispatch :: proc(t: ^T.T) {
	log.info("testing LcdStat interrupt dispatch via step_cpu")
	cont, cpu, mmu, rom, signal, jpad, ticker := setup_interrupt_test(t)
	defer teardown_interrupt_test(cont, cpu, mmu, rom, signal, jpad, ticker)
	_ = rom

	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.set_pc(cpu, u16(0xC000))
	Comp.set_register16(cpu.r, cpu.r16, Comp.Register16.sp, u16(0xC200))
	cpu.ime = true

	signal.flag = 0x02 // LcdStat bit 1
	signal.ie = 0x02

	Comp.step_cpu(cpu)

	T.expect(t, Comp.get_pc(cpu) == u16(0x00_48), "expected PC=0x0048 (LcdStat vector)")
	T.expect(t, (signal.flag & 0x02) == 0, "expected LcdStat IF flag cleared")
}

// --- IME=false prevents dispatch ---

@(test)
test_interrupt_ime_false_no_dispatch :: proc(t: ^T.T) {
	log.info("testing that IME=false prevents interrupt dispatch")
	cont, cpu, mmu, rom, signal, jpad, ticker := setup_interrupt_test(t)
	defer teardown_interrupt_test(cont, cpu, mmu, rom, signal, jpad, ticker)
	_ = rom

	// NOP at 0xC000
	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.set_pc(cpu, u16(0xC000))
	Comp.set_register16(cpu.r, cpu.r16, Comp.Register16.sp, u16(0xC200))
	cpu.ime = false

	// VBlank pending but IME is off
	signal.flag = 0x01
	signal.ie = 0x01

	Comp.step_cpu(cpu)

	// NOP executed; step_cpu fetch advances PC by 1 (NOP itself is a no-op)
	T.expect(t, Comp.get_pc(cpu) == u16(0xC001), "expected NOP executed, PC=0xC001")
	T.expect(t, (signal.flag & 0x01) != 0, "expected VBlank IF flag still set (not serviced)")
	// SP unchanged
	T.expect(
		t,
		Comp.get_register16(cpu.r, cpu.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP unchanged",
	)
}

// --- EI one-step delay ---

@(test)
test_interrupt_ei_enables_next_step :: proc(t: ^T.T) {
	log.info("testing EI enables IME after one step, then interrupt fires on next step")
	cont, cpu, mmu, rom, signal, jpad, ticker := setup_interrupt_test(t)
	defer teardown_interrupt_test(cont, cpu, mmu, rom, signal, jpad, ticker)
	_ = rom

	// EI opcode (0xFB) at 0xC000; NOP at 0xC001; NOP at 0xC002
	Comp.write_mmu(mmu, u16(0xC000), u8(0xFB))
	Comp.write_mmu(mmu, u16(0xC001), u8(0x00))
	Comp.write_mmu(mmu, u16(0xC002), u8(0x00))
	Comp.set_pc(cpu, u16(0xC000))
	Comp.set_register16(cpu.r, cpu.r16, Comp.Register16.sp, u16(0xC200))
	cpu.ime = false

	signal.flag = 0x01 // VBlank pending
	signal.ie = 0x01

	// step 1: EI sets pending_ime; IME stays false (delayed by one instruction)
	Comp.step_cpu(cpu)
	T.expect(t, cpu.ime == false, "expected IME still false after EI (delayed enable)")
	T.expect(t, Comp.get_pc(cpu) == u16(0xC001), "expected PC=0xC001 after EI")
	T.expect(t, (signal.flag & 0x01) != 0, "expected VBlank flag still set after EI step")

	// step 2: NOP at 0xC001 executes; at end of step, pending_ime applied → IME=true
	Comp.step_cpu(cpu)
	T.expect(t, cpu.ime == true, "expected IME=true after instruction following EI")
	T.expect(t, Comp.get_pc(cpu) == u16(0xC002), "expected PC=0xC002 after NOP")

	// step 3: IME=true + VBlank pending → interrupt dispatched before executing 0xC002
	Comp.step_cpu(cpu)
	T.expect(t, Comp.get_pc(cpu) == u16(0x00_40), "expected PC=0x0040 after interrupt dispatch")
	T.expect(t, cpu.ime == false, "expected IME cleared after dispatch")
	hi := Comp.read_mmu(mmu, u16(0xC1FF))
	lo := Comp.read_mmu(mmu, u16(0xC1FE))
	T.expect(t, hi == u8(0xC0), "expected hi byte of return address 0xC002")
	T.expect(t, lo == u8(0x02), "expected lo byte of return address 0xC002")
}

// --- HALT + interrupt wakeup ---

@(test)
test_interrupt_halt_wakeup :: proc(t: ^T.T) {
	log.info("testing halted CPU wakes up and services interrupt")
	cont, cpu, mmu, rom, signal, jpad, ticker := setup_interrupt_test(t)
	defer teardown_interrupt_test(cont, cpu, mmu, rom, signal, jpad, ticker)
	_ = rom

	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.set_pc(cpu, u16(0xC000))
	Comp.set_register16(cpu.r, cpu.r16, Comp.Register16.sp, u16(0xC200))
	cpu.ime = true
	cpu.halted = true

	signal.flag = 0x01
	signal.ie = 0x01

	// single step_cpu: halt check sees IF & IE != 0 → unhalts → interrupt dispatch
	Comp.step_cpu(cpu)

	T.expect(t, cpu.halted == false, "expected CPU unhalted")
	T.expect(t, Comp.get_pc(cpu) == u16(0x00_40), "expected PC=0x0040 after wakeup and dispatch")
	T.expect(t, cpu.ime == false, "expected IME cleared after dispatch")
}

// --- Interrupt priority: VBlank before Timer ---

@(test)
test_interrupt_priority_vblank_over_timer :: proc(t: ^T.T) {
	log.info("testing interrupt priority: VBlank dispatched before Timer when both pending")
	cont, cpu, mmu, rom, signal, jpad, ticker := setup_interrupt_test(t)
	defer teardown_interrupt_test(cont, cpu, mmu, rom, signal, jpad, ticker)
	_ = rom

	Comp.write_mmu(mmu, u16(0xC000), u8(0x00))
	Comp.set_pc(cpu, u16(0xC000))
	Comp.set_register16(cpu.r, cpu.r16, Comp.Register16.sp, u16(0xC200))
	cpu.ime = true

	// both VBlank (bit 0) and Timer (bit 2) pending
	signal.flag = 0x05
	signal.ie = 0x05

	Comp.step_cpu(cpu)

	// VBlank (lower index) has higher priority
	T.expect(t, Comp.get_pc(cpu) == u16(0x00_40), "expected VBlank dispatched first (PC=0x0040)")
	T.expect(t, (signal.flag & 0x01) == 0, "expected VBlank IF cleared")
	T.expect(t, (signal.flag & 0x04) != 0, "expected Timer IF still set")
}

// --- RETI re-enables IME via step_cpu ---

@(test)
test_interrupt_reti_reenables_ime :: proc(t: ^T.T) {
	log.info("testing RETI re-enables IME via step_cpu")
	cont, cpu, mmu, rom, signal, jpad, ticker := setup_interrupt_test(t)
	defer teardown_interrupt_test(cont, cpu, mmu, rom, signal, jpad, ticker)
	_ = rom

	// put RETI opcode (0xD9) at 0xC000
	Comp.write_mmu(mmu, u16(0xC000), u8(0xD9))

	// manually push return address 0xC042 onto the stack
	Comp.write_mmu(mmu, u16(0xC1FF), u8(0xC0)) // hi
	Comp.write_mmu(mmu, u16(0xC1FE), u8(0x42)) // lo
	Comp.set_register16(cpu.r, cpu.r16, Comp.Register16.sp, u16(0xC1FE))
	Comp.set_pc(cpu, u16(0xC000))
	cpu.ime = false

	// step 1: fetch 0xD9 → RETI cycle 1, pending=.RETI set
	Comp.step_cpu(cpu)
	T.expect(t, cpu.ime == false, "expected IME still false after RETI cycle 1")

	// step 2: process pending .RETI → RETI cycle 2: PC=0xC042, IME=true
	Comp.step_cpu(cpu)
	T.expect(t, cpu.ime == true, "expected IME=true after RETI completes")
	T.expect(t, Comp.get_pc(cpu) == u16(0xC042), "expected PC=0xC042 after RETI")
	T.expect(
		t,
		Comp.get_register16(cpu.r, cpu.r16, Comp.Register16.sp) == u16(0xC200),
		"expected SP restored to 0xC200 after RETI",
	)
}
