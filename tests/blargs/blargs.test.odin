package blargs_test

/*
	Blargg Integration Test Harness
	---------------------------------
	Runs Blargg's Game Boy test ROMs through the emulator headlessly.
	Results are captured via serial port interception (SC=0x81 shortcut):
	instead of waiting 512 T-cycles for a byte to shift out, we grab SB
	immediately when SerialWrite cflag fires. This matches the standard
	Blargg-compatible emulator shortcut documented in serial.odin.

	Pass/fail is determined by the serial output containing "Passed" or
	"Failed". Tests time out after MAX_CYCLES T-cycles if neither appears.

	ROMs live under tests/blargs/roms/ and are run relative to the project
	root (where `odin test tests/ -all-packages` is invoked).
*/

import Comp "../../components"
import Sys "../../system"
import "core:fmt"
import "core:os"
import "core:strings"
import T "core:testing"

ROM_DIR :: "tests/blargs/roms"

// 50M T-cycles ≈ ~12 seconds of simulated DMG time (more than enough for all Blargg ROMs)
MAX_CYCLES :: u64(150_000_000)

BlargSetup :: struct {
	cont:   ^Sys.Container,
	cpu:    ^Comp.Cpu,
	mmu:    ^Comp.Mmu,
	ticker: ^Comp.Ticker,
	signal: ^Comp.SignalBus,
	st:     ^Comp.SerialTransfer,
}

setup_blarg :: proc(t: ^T.T, rom_path: string) -> (s: BlargSetup, ok: bool) {
	cont, cont_err := new(Sys.Container)
	if cont_err != nil {
		T.fail_now(t, "container init failed") // diverging — does not return
	}

	mmu    := Comp.init_mmu(cont)
	rom    := Comp.init_rom(cont)
	cpu    := Comp.init_cpu(cont)
	signal := Comp.init_signalbus(cont)
	_       = Comp.init_joypad(cont)
	ticker := Comp.init_ticker(cont)
	_       = Comp.init_timer(cont)
	_       = Comp.init_ppu(cont)
	_       = Comp.init_apu(cont)
	st     := Comp.init_serialtransfer(cont)
	mbc    := Comp.init_mbc(cont)

	buff, read_err := os.read_entire_file_from_path(rom_path, context.allocator)
	if read_err != nil {
		T.expect(t, false, fmt.tprintf("failed to read ROM: %s", rom_path))
		teardown_blarg(BlargSetup{cont, cpu, mmu, ticker, signal, st})
		return s, false
	}
	defer delete(buff)

	Comp.setup_mbc_from_cart_header(mbc, buff[:])
	Comp.load_game_rom_to_memory(rom, buff[:], len(buff))

	// Set post-boot DMG register state so we can skip the boot ROM
	Comp.set_pc(cpu, u16(0x0100))
	Comp.set_register16(cpu.r, cpu.r16, Comp.Register16.sp, u16(0xFFFE))
	Comp.set_register8(cpu.r, Comp.Register8.a, u8(0x01))
	Comp.update_flags(cpu, true, false, true, true) // F=0xB0: Z=1 N=0 H=1 C=1
	Comp.set_register16(cpu.r, cpu.r16, Comp.Register16.bc, u16(0x0013))
	Comp.set_register16(cpu.r, cpu.r16, Comp.Register16.de, u16(0x00D8))
	Comp.set_register16(cpu.r, cpu.r16, Comp.Register16.hl, u16(0x014D))

	// Post-boot I/O registers
	Comp.write_mmu(mmu, 0xFF40, 0x91) // LCDC: LCD on, BG tile data at 0x8000, BG on
	Comp.write_mmu(mmu, 0xFF47, 0xFC) // BGP: standard DMG palette
	Comp.write_mmu(mmu, 0xFF50, 0x01) // Disable boot ROM overlay so game ROM vectors are visible

	return BlargSetup{cont, cpu, mmu, ticker, signal, st}, true
}

teardown_blarg :: proc(s: BlargSetup) {
	cont := s.cont
	Comp.deinit_cpu(s.cpu)
	Comp.deinit_mmu(s.mmu)
	Comp.deinit_rom(cast(^Comp.Rom)cont.rom)
	Comp.deinit_signalbus(s.signal)
	Comp.deinit_joypad(cast(^Comp.Joypad)cont.jpad)
	Comp.deinit_ticker(s.ticker)
	Comp.deinit_timer(cast(^Comp.Timer)cont.timer)
	Comp.deinit_ppu(cast(^Comp.Ppu)cont.ppu)
	Comp.deinit_apu(cast(^Comp.Apu)cont.apu)
	Comp.deinit_serialtransfer(s.st)
	Comp.deinit_mbc(cast(^Comp.Mbc)cont.mbc)
	free(cont)
}

// run_blarg drives the emulator loop for one ROM, captures serial output,
// and fails the test if "Passed" does not appear within MAX_CYCLES.
run_blarg :: proc(t: ^T.T, rom_path: string) {
	s, ok := setup_blarg(t, rom_path)
	if !ok {
		return
	}
	defer teardown_blarg(s)

	output: strings.Builder
	strings.builder_init(&output)
	defer strings.builder_destroy(&output)

	total_cycles := u64(0)
	for total_cycles < MAX_CYCLES {
		steps := Comp.step_cpu(s.cpu)

		// Blargg serial shortcut: intercept the byte immediately when SC=0x81
		// is written, rather than waiting 512 T-cycles for the shift to finish.
		if .SerialWrite in s.signal.cflags {
			strings.write_byte(&output, s.st.sb)
			// Mark transfer complete so step_serialtransfer won't clobber SB
			s.st.rem_cycle = 0
			s.st.sc &~= u8(0x80)
			s.signal.cflags -= {.SerialWrite}
			Comp.set_flag_signal(s.signal, .Serial)
		}

		total_cycles += u64(steps)

		out := strings.to_string(output)
		if strings.contains(out, "Passed") || strings.contains(out, "Failed") {
			break
		}
	}

	out := strings.to_string(output)
	T.expect(
		t,
		strings.contains(out, "Passed"),
		fmt.tprintf("ROM %s did not pass after %d T-cycles (final PC=0x%04X):\n%s", rom_path, total_cycles, s.cpu.pc, out),
	)
}

// ─── cpu_instrs individual tests ────────────────────────────────────────────

@(test)
test_cpu_instrs_01_special :: proc(t: ^T.T) {
	run_blarg(t, fmt.tprintf("%s/cpu_instrs/individual/01-special.gb", ROM_DIR))
}

@(test)
test_cpu_instrs_02_interrupts :: proc(t: ^T.T) {
	run_blarg(t, fmt.tprintf("%s/cpu_instrs/individual/02-interrupts.gb", ROM_DIR))
}

@(test)
test_cpu_instrs_03_op_sp_hl :: proc(t: ^T.T) {
	run_blarg(t, fmt.tprintf("%s/cpu_instrs/individual/03-op sp,hl.gb", ROM_DIR))
}

@(test)
test_cpu_instrs_04_op_r_imm :: proc(t: ^T.T) {
	run_blarg(t, fmt.tprintf("%s/cpu_instrs/individual/04-op r,imm.gb", ROM_DIR))
}

@(test)
test_cpu_instrs_05_op_rp :: proc(t: ^T.T) {
	run_blarg(t, fmt.tprintf("%s/cpu_instrs/individual/05-op rp.gb", ROM_DIR))
}

@(test)
test_cpu_instrs_06_ld_r_r :: proc(t: ^T.T) {
	run_blarg(t, fmt.tprintf("%s/cpu_instrs/individual/06-ld r,r.gb", ROM_DIR))
}

@(test)
test_cpu_instrs_07_jr_jp_call_ret_rst :: proc(t: ^T.T) {
	run_blarg(t, fmt.tprintf("%s/cpu_instrs/individual/07-jr,jp,call,ret,rst.gb", ROM_DIR))
}

@(test)
test_cpu_instrs_08_misc_instrs :: proc(t: ^T.T) {
	run_blarg(t, fmt.tprintf("%s/cpu_instrs/individual/08-misc instrs.gb", ROM_DIR))
}

@(test)
test_cpu_instrs_09_op_r_r :: proc(t: ^T.T) {
	run_blarg(t, fmt.tprintf("%s/cpu_instrs/individual/09-op r,r.gb", ROM_DIR))
}

@(test)
test_cpu_instrs_10_bit_ops :: proc(t: ^T.T) {
	run_blarg(t, fmt.tprintf("%s/cpu_instrs/individual/10-bit ops.gb", ROM_DIR))
}

@(test)
test_cpu_instrs_11_op_a_hl :: proc(t: ^T.T) {
	run_blarg(t, fmt.tprintf("%s/cpu_instrs/individual/11-op a,(hl).gb", ROM_DIR))
}

// ─── instr_timing ───────────────────────────────────────────────────────────

@(test)
test_instr_timing :: proc(t: ^T.T) {
	run_blarg(t, fmt.tprintf("%s/instr_timing/instr_timing.gb", ROM_DIR))
}
