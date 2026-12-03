package components_test

import Comp "../../components"
import Sys "../../system"
import "core:log"
import T "core:testing"

setup_serial_test :: proc(t: ^T.T) -> (^Sys.Container, ^Comp.SerialTransfer, ^Comp.SignalBus) {
	cont, err := new(Sys.Container)
	if err != nil {
		T.fail_now(t, "container init failed")
	}
	signal := Comp.init_signalbus(cont)
	st := Comp.init_serialtransfer(cont)
	return cont, st, signal
}

teardown_serial_test :: proc(
	cont: ^Sys.Container,
	st: ^Comp.SerialTransfer,
	signal: ^Comp.SignalBus,
) {
	Comp.deinit_serialtransfer(st)
	Comp.deinit_signalbus(signal)
	free(cont)
}

// --- read / write registers ---

@(test)
test_serial_write_read_sb :: proc(t: ^T.T) {
	log.info("testing serial SB read/write")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	Comp.write_serialtransfer(st, 0xFF_01, 0xAB)
	T.expect_value(t, Comp.read_serialtransfer(st, 0xFF_01), u8(0xAB))
}

@(test)
test_serial_write_read_sc :: proc(t: ^T.T) {
	log.info("testing serial SC read/write")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	Comp.write_serialtransfer(st, 0xFF_02, 0x01)
	T.expect_value(t, Comp.read_serialtransfer(st, 0xFF_02), u8(0x01))
}

// --- write SC 0x81 starts transfer ---

@(test)
test_serial_start_transfer_sets_rem_cycle :: proc(t: ^T.T) {
	log.info("testing serial SC=0x81 sets rem_cycle")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	Comp.write_serialtransfer(st, 0xFF_02, 0x81)
	T.expect_value(t, st.rem_cycle, u32(512))
}

@(test)
test_serial_start_transfer_sets_serialwrite_flag :: proc(t: ^T.T) {
	log.info("testing serial SC=0x81 sets SerialWrite cflag")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	Comp.write_serialtransfer(st, 0xFF_02, 0x81)
	T.expect(t, .SerialWrite in signal.cflags, "expected SerialWrite cflag to be set")
}

@(test)
test_serial_sc_without_b0_does_not_start :: proc(t: ^T.T) {
	log.info("testing serial SC=0x80 (no internal clock) does not start transfer")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	Comp.write_serialtransfer(st, 0xFF_02, 0x80)
	T.expect_value(t, st.rem_cycle, u32(0))
	T.expect(t, .SerialWrite not_in signal.cflags, "expected SerialWrite cflag to not be set")
}

// --- step: early returns ---

@(test)
test_serial_step_b7_clear_no_op :: proc(t: ^T.T) {
	log.info("testing serial step does nothing when b7=0")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	// no SC write; b7 = 0
	Comp.step_serialtransfer(st, 100)
	T.expect_value(t, st.rem_cycle, u32(0))
	T.expect(t, !Comp.is_flag_set_signal(signal, .Serial), "expected Serial IF not set")
}

@(test)
test_serial_step_b0_clear_no_op :: proc(t: ^T.T) {
	log.info("testing serial step does nothing when b0=0 (external clock)")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	// b7=1, b0=0 — external clock, no internal transfer
	st.sc = 0x80
	Comp.step_serialtransfer(st, 100)
	T.expect(t, !Comp.is_flag_set_signal(signal, .Serial), "expected Serial IF not set")
}

// --- step: countdown ---

@(test)
test_serial_step_decrements_rem_cycle :: proc(t: ^T.T) {
	log.info("testing serial step decrements rem_cycle")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	Comp.write_serialtransfer(st, 0xFF_02, 0x81)
	Comp.step_serialtransfer(st, 256)
	T.expect_value(t, st.rem_cycle, u32(256))
	T.expect(t, !Comp.is_flag_set_signal(signal, .Serial), "expected Serial IF not yet set")
}

@(test)
test_serial_step_multiple_steps :: proc(t: ^T.T) {
	log.info("testing serial step across multiple partial steps")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	Comp.write_serialtransfer(st, 0xFF_02, 0x81)
	Comp.step_serialtransfer(st, 100)
	Comp.step_serialtransfer(st, 100)
	Comp.step_serialtransfer(st, 100)
	T.expect_value(t, st.rem_cycle, u32(212))
	T.expect(t, !Comp.is_flag_set_signal(signal, .Serial), "expected Serial IF not yet set")
}

// --- step: completion ---

@(test)
test_serial_completes_exact_cycles :: proc(t: ^T.T) {
	log.info("testing serial completes after exactly 512 cycles")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	Comp.write_serialtransfer(st, 0xFF_01, 0x42)
	Comp.write_serialtransfer(st, 0xFF_02, 0x81)
	Comp.step_serialtransfer(st, 512)

	T.expect_value(t, st.sb, u8(0xFF))
	T.expect_value(t, st.sc & 0x80, u8(0))
	T.expect(t, Comp.is_flag_set_signal(signal, .Serial), "expected Serial IF set on completion")
	T.expect(t, .SerialWrite not_in signal.cflags, "expected SerialWrite cleared on completion")
}

@(test)
test_serial_completes_overflow_cycles :: proc(t: ^T.T) {
	log.info("testing serial completes when step exceeds rem_cycle (saturating)")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	Comp.write_serialtransfer(st, 0xFF_02, 0x81)
	Comp.step_serialtransfer(st, 1000)

	T.expect_value(t, st.sb, u8(0xFF))
	T.expect_value(t, st.sc & 0x80, u8(0))
	T.expect(t, Comp.is_flag_set_signal(signal, .Serial), "expected Serial IF set on completion")
	T.expect(t, .SerialWrite not_in signal.cflags, "expected SerialWrite cleared on completion")
}

@(test)
test_serial_completes_two_steps :: proc(t: ^T.T) {
	log.info("testing serial completes across two steps summing to 512")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	Comp.write_serialtransfer(st, 0xFF_02, 0x81)
	Comp.step_serialtransfer(st, 256)
	T.expect(t, !Comp.is_flag_set_signal(signal, .Serial), "expected Serial IF not yet set at half")
	Comp.step_serialtransfer(st, 256)
	T.expect(t, Comp.is_flag_set_signal(signal, .Serial), "expected Serial IF set after full 512")
	T.expect_value(t, st.sc & 0x80, u8(0))
}

@(test)
test_serial_sb_set_to_ff_on_complete :: proc(t: ^T.T) {
	log.info("testing serial SB receives 0xFF dummy byte on completion")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	Comp.write_serialtransfer(st, 0xFF_01, 0x55)
	Comp.write_serialtransfer(st, 0xFF_02, 0x81)
	Comp.step_serialtransfer(st, 512)

	T.expect_value(t, st.sb, u8(0xFF))
}

// --- no spurious completion after b7 cleared ---

@(test)
test_serial_no_step_after_complete :: proc(t: ^T.T) {
	log.info("testing serial does not re-trigger after completion")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	Comp.write_serialtransfer(st, 0xFF_02, 0x81)
	Comp.step_serialtransfer(st, 512)
	// b7 is now cleared; manually clear Serial IF to simulate CPU servicing it
	Comp.unset_flag_signal(signal, .Serial)

	// stepping again should be a no-op since b7 is 0
	Comp.step_serialtransfer(st, 512)
	T.expect(t, !Comp.is_flag_set_signal(signal, .Serial), "expected no re-trigger after b7 cleared")
}

// --- write_serial (Blargg shortcut) ---

@(test)
test_write_serial_sets_serial_flag :: proc(t: ^T.T) {
	log.info("testing write_serial sets Serial interrupt flag")
	cont, st, signal := setup_serial_test(t)
	defer teardown_serial_test(cont, st, signal)

	signal.cflags += {.SerialWrite}
	Comp.write_serial(st, 0x41) // 'A'
	T.expect(t, Comp.is_flag_set_signal(signal, .Serial), "expected Serial IF set after write_serial")
	T.expect(t, .SerialWrite not_in signal.cflags, "expected SerialWrite cleared after write_serial")
}
