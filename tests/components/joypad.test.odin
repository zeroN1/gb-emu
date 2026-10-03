package components_test

import Comp "../../components"
import Sys "../../system"
import "core:log"
import T "core:testing"

setup_joypad_test :: proc(t: ^T.T) -> (^Sys.Container, ^Comp.Joypad, ^Comp.SignalBus) {
	cont, cont_err := new(Sys.Container)
	if cont_err != nil {
		T.fail_now(t, "container init failed")
	}
	j := Comp.init_joypad(cont)
	sig := Comp.init_signalbus(cont)

	return cont, j, sig
}

teardown_joypad_test :: proc(cont: ^Sys.Container, j: ^Comp.Joypad, sig: ^Comp.SignalBus) {
	Comp.deinit_joypad(j)
	Comp.deinit_signalbus(sig)
	free(cont)
}

@(test)
test_default_unselected_state :: proc(t: ^T.T) {
	log.info("testing default HIGH state (unselected) for joypad buttons")
	cont, jpad, sig := setup_joypad_test(t)
	defer teardown_joypad_test(cont, jpad, sig)

	T.expectf(
		t,
		jpad.flag == 0x30,
		"pre: expected jpad.flag to be init with 0x30, got %X",
		jpad.flag,
	)
	none_selected := jpad.selected & bit_set[Comp.JoypadInput]{} == {}
	T.expectf(
		t,
		none_selected == true,
		"pre: expected no joypad buttons to be selected at init, got %v",
		jpad.selected,
	)

	v := Comp.read_joypad(jpad)
	T.expectf(t, v == 0xFF, "post: expected 0xFF from joypad read, got %X", v)
	T.expectf(
		t,
		jpad.flag == 0x30,
		"post: expected jpad.flag to remain unchanged with value 0x30, got %X",
		jpad.flag,
	)
	none_selected = jpad.selected & bit_set[Comp.JoypadInput]{} == {}
	T.expectf(
		t,
		none_selected == true,
		"post: expected no joypad buttons to be selected after read, got %v",
		jpad.selected,
	)
}

@(test)
test_actions_button_read :: proc(t: ^T.T) {
	log.info("testing action buttons read on joypad")
	cont, jpad, sig := setup_joypad_test(t)
	defer teardown_joypad_test(cont, jpad, sig)

	Comp.write_joypad(jpad, 0x10)
	Comp.button_pressed_joypad(jpad, .A)
	Comp.button_pressed_joypad(jpad, .Start)
	T.expect(t, .A in jpad.selected, "pre: expected A button to be selected")
	T.expect(t, .Start in jpad.selected, "pre: expected Start button to be selected")

	v := Comp.read_joypad(jpad)
	T.expectf(t, v == 0xD6, "post: expected 0xD6 as jpad.flag (A and Start selected), got %X", v)
}

@(test)
test_dpad_read :: proc(t: ^T.T) {
	log.info("testing direction (d-pad) buttons read on joypad")
	cont, jpad, sig := setup_joypad_test(t)
	defer teardown_joypad_test(cont, jpad, sig)

	Comp.write_joypad(jpad, 0x20)
	Comp.button_pressed_joypad(jpad, .A)
	Comp.button_pressed_joypad(jpad, .Left)

	T.expect(
		t,
		.A in jpad.selected && .Left in jpad.selected,
		"pre: expected A and Left d-pad button to be selected",
	)
	v := Comp.read_joypad(jpad)
	T.expectf(t, v == 0xED, "post: expected 0xED set as jpad.flag, got %X", v)
}

@(test)
test_dual_line_selection :: proc(t: ^T.T) {
	log.info("testing dual line selection")
	cont, jpad, sig := setup_joypad_test(t)
	defer teardown_joypad_test(cont, jpad, sig)

	Comp.write_joypad(jpad, 0x00)
	Comp.button_pressed_joypad(jpad, .A)
	Comp.button_pressed_joypad(jpad, .Up)

	T.expect(
		t,
		.A in jpad.selected && .Up in jpad.selected,
		"pre: expected A and Up buttons to be selected",
	)
	v := Comp.read_joypad(jpad)
	T.expectf(t, v == 0xCA, "post: expected 0xCA set for jpad.flag, got %X", v)
}

@(test)
test_write_masking_read_only_nibble :: proc(t: ^T.T) {
	log.info(
		"testing write to $FF00 only update selection bits 4 and 5; attempts to write to bits 0-3 or bits 6-7 are ignored",
	)
	cont, jpad, sig := setup_joypad_test(t)
	mmu := Comp.init_mmu(cont)
	defer {
		Comp.deinit_mmu(mmu)
		teardown_joypad_test(cont, jpad, sig)
	}

	Comp.write_joypad(jpad, 0x30)
	pre_v := Comp.read_mmu(mmu, 0xFF_00)
	T.expectf(t, pre_v == 0xFF, "pre: expected 0xFF from read at %X, got %X", 0xFF_00, pre_v)

	Comp.write_joypad(jpad, 0x0F)
	T.expectf(t, jpad.flag == 0xC0, "post: expected 0xC0 in jpad.flag, got %X", jpad.flag)
	post_jflag := Comp.read_joypad(jpad)
	T.expectf(
		t,
		post_jflag == 0xCF,
		"post: expected 0xCF from a subsequent read, got %X",
		post_jflag,
	)
}

@(test)
test_interrupt_triggered_on_button_matrix_selection :: proc(t: ^T.T) {
	log.info(
		"testing switching select lines via write_joypad triggers a Joypad interrupt if a pressed button becomes active",
	)
	cont, jpad, sig := setup_joypad_test(t)
	defer teardown_joypad_test(cont, jpad, sig)

	Comp.write_joypad(jpad, 0x10)
	Comp.button_pressed_joypad(jpad, .Left)
	pre_f := Comp.read_joypad(jpad)
	T.expect(
		t,
		Comp.is_flag_set_signal(sig, .Joypad) == false,
		"pre: expected Joypad flag to be unset",
	)
	T.expectf(t, pre_f == 0xDF, "expected 0xDF in jpad.flag, got %X", pre_f)

	Comp.write_joypad(jpad, 0x20)
	post_f := Comp.read_joypad(jpad)
	T.expectf(t, post_f == 0xED, "post: expected 0xED in jpad.flag, got %X", post_f)
	T.expect(
		t,
		Comp.is_flag_set_signal(sig, .Joypad) == true,
		"post: expected Joypad flag to be set",
	)
}

@(test)
test_no_interrupt_on_button_release :: proc(t: ^T.T) {
	log.info(
		"testing releasing a button produces a low-to-high transition (0 $\rightarrow$ 1) and must NOT fire an interrupt",
	)
	cont, jpad, sig := setup_joypad_test(t)
	defer teardown_joypad_test(cont, jpad, sig)

	Comp.write_joypad(jpad, 0x20)
	Comp.button_pressed_joypad(jpad, .Up)
	Comp.unset_flag_signal(sig, .Joypad)
	T.expect(
		t,
		Comp.is_flag_set_signal(sig, .Joypad) == false,
		"pre: expected Joypad interrup flag to be unset",
	)
	pre_f := Comp.read_joypad(jpad)
	T.expectf(t, pre_f == 0xEB, "pre: expected 0xEB in jpad.flag, got %X", pre_f)

	Comp.button_released_joypad(jpad, .Up)
	T.expect(t, .Up not_in jpad.selected, "post: expected Up button to not be in selection matrix")
	post_f := Comp.read_joypad(jpad)
	T.expectf(t, post_f == 0xEF, "post: expected 0xEF in jpad.flag, got %X", post_f)
	T.expect(
		t,
		Comp.is_flag_set_signal(sig, .Joypad) == false,
		"post: expected Joypad interrup flag to remain unset",
	)
}

@(test)
test_no_interrupt_on_inactive_line_button_press :: proc(t: ^T.T) {
	log.info(
		"testing pressing a button on an unselected line does not lower any bit in the read nibble and must NOT fire an interrupt",
	)
	cont, jpad, sig := setup_joypad_test(t)
	defer teardown_joypad_test(cont, jpad, sig)

	Comp.write_joypad(jpad, 0x10)
	T.expect(
		t,
		Comp.is_flag_set_signal(sig, .Joypad) == false,
		"pre: expected Joypad flag to be unset",
	)
	pre_f := Comp.read_joypad(jpad)
	T.expectf(t, pre_f == 0xDF, "pre: expected 0xDF in jpad.flag, got %X", pre_f)

	Comp.button_pressed_joypad(jpad, .Right)
	T.expect(t, .Right in jpad.selected, "post: expected Right button to be in selection matrix")
	post_f := Comp.read_joypad(jpad)
	T.expectf(t, post_f == 0xDF, "post: expected 0xDF in jpad.flag, got %X", post_f)
	T.expect(
		t,
		Comp.is_flag_set_signal(sig, .Joypad) == false,
		"post: expected Joypad flag to remain unset",
	)
}
