package components_test

import Comp "../../components"
import Sys "../../system"
import "core:fmt"
import "core:log"
import T "core:testing"


setup_test :: proc(t: ^T.T) -> (^Sys.Container, ^Comp.Timer) {
	cont, cont_err := new(Sys.Container)
	if cont_err != nil {
		T.fail_now(t, "container init error")
	}
	timer := Comp.init_timer(cont)

	return cont, timer
}
@(test)
test_unused_tac_masking_on_read :: proc(t: ^T.T) {
	log.info("testing unused timer.tac masking on read")
	cont, timer := setup_test(t)
	defer {
		Comp.deinit_timer(timer)
		free(cont)
	}
	// initial
	Comp.write_timer(timer, u16(0xFF_07), u8(0x00))

	// pre
	T.expect(t, timer.ic == 0, "pre: expected timer.ic to be 0")
	T.expect(t, timer.tima == 0, "pre: expected timer.tima to be 0")
	T.expect(t, timer.tma == 0, "pre: expected timer.tma to be 0")

	tac := Comp.read_timer(timer, u16(0xFF_07))
	// post
	T.expect(t, tac == u8(0xF8), "post: expected bits 3-7 to be always HIGH (1)")
	T.expect(t, timer.ic == 0, "post: expected timer.ic to be 0")
	T.expect(t, timer.tima == 0, "post: expected timer.tima to be 0")
	T.expect(t, timer.tma == 0, "post: expected timer.tma to be 0")
}

@(test)
test_div_calculation_on_read :: proc(t: ^T.T) {
	log.info("testing dynamic div calculation on read")
	cont, timer := setup_test(t)
	defer {
		Comp.deinit_timer(timer)
		free(cont)
	}

	timer.ic = u16(0x12_34)
	T.expect(t, timer.ic == u16(0x12_34), "pre: expected timer.ic to be 0x12_34")
	value := Comp.read_timer(timer, u16(0xFF_04))
	T.expect(
		t,
		value == u8(0x12),
		"post: expected div to return the upper 8-bits of timer.ic 0x12",
	)
	T.expect(t, timer.ic == u16(0x12_34), "post: expected timer.ic to be unchanged 0x12_34")
}

@(test)
test_clock_mode_00_increment :: proc(t: ^T.T) {
	log.info("testung mode 00 increments TIMA on a falling edge of ic bit 9")
	cont, timer := setup_test(t)
	defer {
		Comp.deinit_timer(timer)
		free(cont)
	}

	Comp.write_timer(timer, u16(0xFF_07), u8(0x04))
	timer.ic = u16(0x03_FF)

	pre_timer_signal := Comp.get_timer_signal(timer)
	T.expect(t, pre_timer_signal == true, "pre: expected timer signal to be HIGH (true)")

	Comp.step_timer(timer, u32(4))
	T.expect(t, timer.ic == u16(0x04_03), "post: expted timer.ic to be 0x02_03")
	T.expect(t, timer.tima == u8(0x01), "post: expected timer.tima to be 0x01")
	T.expect(t, timer.reload_just_occured == false, "post: expected no reload flag to be set")
}

@(test)
test_clock_mode_01_increment :: proc(t: ^T.T) {
	log.info("testing mode 01 increments TIMA on a falling edge of ic bit 3")
	cont, timer := setup_test(t)
	defer {
		Comp.deinit_timer(timer)
		free(cont)
	}

	Comp.write_timer(timer, u16(0xFF_07), u8(0x05))
	timer.ic = u16(0x00_0F)

	pre_timer_signal := Comp.get_timer_signal(timer)
	T.expect(t, pre_timer_signal == true, "pre: expected timer signal to be HIGH")

	Comp.step_timer(timer, u32(4))
	T.expect(t, timer.ic == u16(0x00_13), "post: expected timer.ic to be 0x00_0B")
	T.expect(t, timer.tima == u8(0x01), "post: expected timer.tima to be 0x01")
}

@(test)
test_tima_overflow_phase1 :: proc(t: ^T.T) {
	log.info(
		"testing when TIMA overflows from 0xFF, it enters a 1 M-cycle delay state where TIMA reads as 0x00 before TMA reload and interrupt triggering happen",
	)
	cont, timer := setup_test(t)
	signal := Comp.init_signalbus(cont)
	defer {
		Comp.deinit_timer(timer)
		Comp.deinit_signalbus(signal)
		free(cont)
	}

	Comp.write_timer(timer, u16(0xFF_07), u8(0x05))
	Comp.write_timer(timer, u16(0xFF_06), u8(0x42))
	Comp.write_timer(timer, u16(0xFF_05), u8(0xFF))
	timer.ic = u16(0x00_0F)

	pre_timer_signal := Comp.get_timer_signal(timer)
	T.expect(t, pre_timer_signal == true, "pre: expected timer signal to be HIGH")
	T.expect(
		t,
		timer.tima_overflow_delay_enabled == false,
		"pre: expected tima overflow flag to be false",
	)
	T.expect(
		t,
		Comp.is_flag_set_signal(signal, Comp.SIFlags.Timer) == false,
		"pre: expected timer interrupt to be unset (false)",
	)

	Comp.step_timer(timer, u32(4))
	T.expect(t, timer.ic == u16(0x00_13), "post: expected timer.ic to be 0x00_13")
	T.expect(t, timer.tima == 0, "post: expected timer.tima to be 0x00")
	T.expect(
		t,
		timer.tima_overflow_delay_enabled == true,
		"post: expected timer overflow flag to be true",
	)
	T.expect(t, timer.reload_just_occured == false, "post: expected reload flag to be false")
	T.expect(
		t,
		Comp.is_flag_set_signal(signal, Comp.SIFlags.Timer) == false,
		"post: expected timer interrupt to remain unset (false)",
	)
}

@(test)
test_tima_overflow_phase2 :: proc(t: ^T.T) {
	log.info(
		"testing the M-cycle following an overflow, TMA is reloaded into TIMA and the timer interrupt is set on the signal bus",
	)
	cont, timer := setup_test(t)
	signal := Comp.init_signalbus(cont)
	defer {
		Comp.deinit_signalbus(signal)
		Comp.deinit_timer(timer)
		free(cont)
	}

	Comp.write_timer(timer, u16(0xFF_07), u8(0x05))
	Comp.write_timer(timer, u16(0xFF_06), u8(0x42))
	timer.tima_overflow_delay_enabled = true
	timer.ic = u16(0x00_13)

	T.expect(
		t,
		Comp.is_flag_set_signal(signal, Comp.SIFlags.Timer) == false,
		"pre: expected timer IF flag to be false",
	)
	Comp.step_timer(timer, u32(4))

	T.expect(t, timer.ic == u16(0x00_17), "post: expected timer.ic to be 0x00_17")
	T.expect(t, timer.tima == u8(0x42), "post: expected timer.tima to be reloaded to 0x42")
	T.expect(
		t,
		timer.tima_overflow_delay_enabled == false,
		"post: expected tima overflow flag to be false",
	)
	T.expect(
		t,
		timer.reload_just_occured == true,
		"post: expected reload just occured flag to be true",
	)
	T.expect(
		t,
		Comp.is_flag_set_signal(signal, Comp.SIFlags.Timer) == true,
		"post: expected timer interrupt flag to be true",
	)
}

@(test)
test_div_write_triggers_tima_increment :: proc(t: ^T.T) {
	log.info(
		"testing any value written to $FF04 resets ic to 0x0000. If the monitored clock bit was 1 prior to reset, resetting ic creates an artificial falling edge, incrementing TIMA",
	)
	cont, timer := setup_test(t)
	defer {
		Comp.deinit_timer(timer)
		free(cont)
	}

	Comp.write_timer(timer, u16(0xFF_07), u8(0x05))
	timer.ic = u16(0x00_08)
	Comp.write_timer(timer, u16(0xFF_05), u8(0x10))

	pre_timer_signal := Comp.get_timer_signal(timer)
	T.expect(t, pre_timer_signal == true, "pre: expected timer signal to be true")

	Comp.write_timer(timer, u16(0xFF_04), u8(0x11)) // writing any non-zero byte works

	T.expect(t, timer.ic == 0, "post: expected timer.ic to be 0")
	post_timer_signal := Comp.get_timer_signal(timer)
	T.expect(t, post_timer_signal == false, "post: expected timer signal to change to false")
	T.expect(t, timer.tima == u8(0x11), "post: expected timer.tima to increment to 0x11")
	T.expect(t, Comp.read_timer(timer, 0xFF_04) == 0, "post: expected DIV to be 0")
}

@(test)
test_div_write_does_not_incrment_tima_clock_bit_low :: proc(t: ^T.T) {
	log.info(
		"testing resetting ic when the monitored clock bit is already 0 generates no falling edge, so TIMA must not increment",
	)
	cont, timer := setup_test(t)
	defer {
		Comp.deinit_timer(timer)
		free(cont)
	}

	Comp.write_timer(timer, u16(0xFF_07), u8(0x05))
	timer.ic = u16(0x00_04)
	Comp.write_timer(timer, u16(0xFF_05), u8(0x10))

	pre_timer_signal := Comp.get_timer_signal(timer)
	T.expect(t, pre_timer_signal == false, "pre: expected timer signal to be false")

	Comp.write_timer(timer, u16(0xFF_04), u8(0xFF))

	T.expect(t, timer.ic == 0, "post: expected timer.ic to be 0")
	T.expect(t, timer.tima == u8(0x10), "post: expected timer.tima to remain unchanged")
}

@(test)
test_disabling_tac_triggers_tima_increment :: proc(t: ^T.T) {
	log.info(
		"testing changing TAC Enable bit from 1 to 0 while the internal bit is High causes the signal gate output to drop from 1 to 0, generating a falling edge",
	)
	cont, timer := setup_test(t)
	defer {
		Comp.deinit_timer(timer)
		free(cont)
	}

	Comp.write_timer(timer, u16(0xFF_07), u8(0x05))
	timer.ic = u16(0x00_08)
	Comp.write_timer(timer, u16(0xFF_05), u8(0x20))

	pre_timer_signal := Comp.get_timer_signal(timer)
	T.expect(t, pre_timer_signal == true, "pre: expected timer signal to be true")

	Comp.write_timer(timer, u16(0xFF_07), u8(0x01))
	T.expect(
		t,
		Comp.read_timer(timer, u16(0xFF_07)) == u8(0xF9),
		"post: expected tac to be 0xF9 (0x01)",
	)
	post_timer_signal := Comp.get_timer_signal(timer)
	T.expect(t, post_timer_signal == false, "post: expected timer signal to be false")
	T.expect(t, timer.tima == u8(0x21), "post: expected timer.tima to increment by 1 to 0x21")
	T.expect(t, timer.ic == u16(0x00_08), "post: expected timer.ic to be unchanged")
}

@(test)
test_changing_tac_freq_mode_triggers_increment_glitch :: proc(t: ^T.T) {
	log.info(
		"testing changing TAC clock select bits while TAC is enabled triggers a falling edge if the old mode's bit was High and the new mode's bit is Low",
	)
	cont, timer := setup_test(t)
	defer {
		Comp.deinit_timer(timer)
		free(cont)
	}

	Comp.write_timer(timer, u16(0xFF_07), u8(0x05))
	timer.ic = u16(0x00_08)
	Comp.write_timer(timer, u16(0xFF_05), u8(0x30))

	pre_timer_signal := Comp.get_timer_signal(timer)
	T.expect(t, pre_timer_signal == true, "pre: expected timer signal to be true")

	Comp.write_timer(timer, u16(0xFF_07), u8(0x06))
	T.expect(
		t,
		timer.tima == u8(0x31),
		"post: expected timer.tima to be incremented by the glitch to 0x31",
	)
	T.expect(t, timer.ic == u16(0x00_08), "post: expected timer.ic to remain unchanged")
}

@(test)
test_write_to_tima_ignored_during_tma_reload :: proc(t: ^T.T) {
	log.info(
		"testing the exact M-cycle where TMA is reloaded into TIMA, a CPU write to TIMA ($FF05) is overwritten by the reload",
	)
	cont, timer := setup_test(t)
	signal := Comp.init_signalbus(cont)
	defer {
		Comp.deinit_timer(timer)
		Comp.deinit_signalbus(signal)
		free(cont)
	}

	timer.tima_overflow_delay_enabled = true
	Comp.write_timer(timer, u16(0xFF_06), u8(0x55))
	Comp.step_timer(timer, u32(4))
	Comp.write_timer(timer, u16(0xFF_05), u8(0xAA))

	T.expect(t, timer.tima == u8(0x55), "post: expected timer.tima to reload")
	T.expect(t, timer.reload_just_occured == true, "post: expected the reload flag to be set")
}

@(test)
test_write_to_tma_during_reload_updates_tima :: proc(t: ^T.T) {
	log.info(
		"testing if TMA ($FF06) is written to on the exact cycle a TMA reload occurs, the newly written TMA value is loaded into TIMA immediately",
	)
	cont, timer := setup_test(t)
	signal := Comp.init_signalbus(cont)
	defer {
		Comp.deinit_signalbus(signal)
		Comp.deinit_timer(timer)
		free(cont)
	}

	timer.tima_overflow_delay_enabled = true
	Comp.write_timer(timer, u16(0xFF_06), u8(0x10))

	Comp.step_timer(timer, u32(4))
	Comp.write_timer(timer, u16(0xFF_06), u8(0x99))

	T.expect(t, timer.tma == u8(0x99), "post: expected timer.tma to be 0x99")
	T.expect(t, timer.tima == u8(0x99), "post: expected timer.tima to be overwritten with 0x99")
	T.expect(
		t,
		Comp.is_flag_set_signal(signal, Comp.SIFlags.Timer) == true,
		"post: expected timer interrupt flag to be still set to true",
	)
}

@(test)
test_write_to_tima_during_overflow_delay_cancels_reload :: proc(t: ^T.T) {
	log.info(
		"testing write to TIMA ($FF05) on the cycle before reload occurs (tima_overflow_delay_enabled is true) cancels the scheduled reload and interrupt",
	)
	cont, timer := setup_test(t)
	signal := Comp.init_signalbus(cont)
	defer {
		Comp.deinit_signalbus(signal)
		Comp.deinit_timer(timer)
		free(cont)
	}

	Comp.write_timer(timer, u16(0xFF_07), u8(0x05))
	Comp.write_timer(timer, u16(0xFF_06), u8(0x33))
	Comp.write_timer(timer, u16(0xFF_05), u8(0xFF))
	timer.ic = u16(0x00_0F)
	Comp.step_timer(timer, u32(4))

	T.expect(t, timer.tima == 0, "pre: expected timer.tima to 0")
	T.expect(
		t,
		timer.tima_overflow_delay_enabled == true,
		"pre: expected tima overflag flag to be true",
	)

	Comp.write_timer(timer, u16(0xFF_05), u8(0x77))
	Comp.step_timer(timer, u32(4))

	T.expect(
		t,
		timer.tima == u8(0x77),
		"post: expected timer.tima to be 0x77 and not reloaded with 0x33",
	)
	T.expect(
		t,
		timer.tima_overflow_delay_enabled == false,
		"post: expected tima overflag flag to be false",
	)
}
