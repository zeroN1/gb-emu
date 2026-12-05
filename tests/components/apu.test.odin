package components_test

import Comp "../../components"
import Sys "../../system"
import "core:log"
import T "core:testing"


// ---- Helpers ----
init_test :: proc(t: ^T.T) -> (^Comp.Apu, ^Sys.Container) {
	cont, cont_err := new(Sys.Container)
	if cont_err != nil {
		T.fail_now(t, "container init failed")
	}
	apu := Comp.init_apu(cont)
	cont.apu = apu

	return apu, cont
}

// ---- I/O Behavior Tests ----
@(test)
master_power_off :: proc(t: ^T.T) {
	log.info("testing master power off behavior and I/O read/write")
	apu, cont := init_test(t)
	defer {
		Comp.deinit_apu(apu)
		free(cont)
	}

	T.expect(t, apu == cont.apu, "expected apu and container.apu references to be same")
	Comp.write_apu(apu, u16(0xFF_26), u8(0x00))
	T.expect(t, Comp.read_apu(apu, u16(0xFF_26)) == u8(0x70), "expected NR52 value to be 0x70 (APU off, bits 4-6 always set)")

	// perform some random write to registers and wave ram
	// register writes should have no effect; wave ram write and read should work

	for addr in u16(0xFF_10) ..= u16(0xFF_25) {
		Comp.write_apu(apu, addr, u8(0x01))
		T.expect(
			t,
			Comp.read_apu(apu, addr) == u8(0x00),
			"expected register write to fail when power is off",
		)
	}

	ram_addrs := [3]u16{0xFF_30, 0xFF_31, 0xFF_32}
	for addr in ram_addrs {
		T.expect(t, Comp.read_apu(apu, addr) == u8(0x00), "expected wave ram address to be empty")
		Comp.write_apu(apu, addr, u8(0x01))
		T.expect(
			t,
			Comp.read_apu(apu, addr) == u8(0x01),
			"expected wave ram write to addr with value 0x01",
		)
	}
}

@(test)
master_power_controls_reset :: proc(t: ^T.T) {
	log.info("testing master power on behavior, master control read/write and reset APU")
	apu, cont := init_test(t)
	defer {
		Comp.deinit_apu(apu)
		free(cont)
	}

	// enable APU
	Comp.write_apu(apu, u16(0xFF_26), u8(0x80))
	T.expect(t, Comp.read_apu(apu, u16(0xFF_26)) == u8(0xF0), "expected NR52 value to be 0xF0 (APU on, no channels active, bits 4-6 set)")
	T.expect(t, apu.enabled == true, "expected the APU to be enabled after NR52 write")

	// set master volume to full NR50
	Comp.write_apu(apu, u16(0xFF_24), u8(0x77))
	T.expect(
		t,
		apu.master_vol_left == u8(0x07),
		"expected master volume left to be 0x07 (full-volume)",
	)
	T.expect(
		t,
		apu.master_vol_right == u8(0x07),
		"expected master volume right to be 0x07 (full-volume)",
	)

	// set panning NR51
	Comp.write_apu(apu, u16(0xFF_25), u8(0x98))
	T.expect(t, apu.panning_left == u8(0x09), "expected panning left to be 0x09")
	T.expect(t, apu.panning_right == u8(0x08), "expected panning right to be 0x08")

	// reset behavior
	Comp.write_apu(apu, u16(0xFF_26), u8(0x_00))
	T.expect(t, apu.ch1.enabled == false, "expected ch1 to be disabled after reset")
	T.expect(t, apu.ch2.enabled == false, "expected ch2 to be disabled after reset")
	T.expect(t, apu.ch3.enabled == false, "expected ch3 to be disabled after reset")
	T.expect(t, apu.ch4.enabled == false, "expected ch4 to be disabled after reset")
	T.expect(t, apu.ch1.envelope.volume == 0, "expected ch1 envelope volume to be 0 after reset")
	T.expect(t, apu.ch2.envelope.volume == 0, "expected ch2 envelope volume to be 0 after reset")
	T.expect(t, apu.ch4.envelope.volume == 0, "expected ch4 envelope volume to be 0 after reset")
	T.expect(t, apu.ch1.sweep.period == 0, "expected ch1.sweep.period to be 0 after reset")
	T.expect(
		t,
		apu.ch1.sweep.enabled == false,
		"expected ch1.sweep.enabled to be false after reset",
	)
	T.expect(t, apu.ch1.sweep.timer == 0, "expected ch1.sweep.timer to be 0 after reset")
	T.expect(t, apu.ch1.sweep.shift == 0, "expected ch1.sweep.shift to be 0 after reset")
	T.expect(
		t,
		apu.ch1.sweep.shadow_freq == 0,
		"expected ch1.sweep.shadow_freq to be 0 after reset",
	)
	T.expect(t, apu.ch3.sample_index == 0, "expected ch3.sample_index to be 0 after reset")

	for i in 0 ..< len(apu.regs) {
		T.expect(t, apu.regs[i] == u8(0x00), "expected APU register to be empty (0) after reset")
	}

}
