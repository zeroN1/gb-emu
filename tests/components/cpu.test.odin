package components_test

import Comp "../../components"
import Sys "../../system"
import "core:fmt"
import "core:log"
import T "core:testing"


@(test)
test_cpu_init :: proc(t: ^T.T) {
	log.info("testing cpu init")

	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	T.expect_value(t, c == cont.cpu, true)
	T.expect(
		t,
		typeid_of(type_of(c.r)) == typeid_of(^Comp.Registers8),
		"expected r to be of type ^Registers8",
	)
	T.expect(
		t,
		typeid_of(type_of(c.r16)) == typeid_of(^Comp.Registers16),
		"expected r16 to be of type ^Registers16",
	)
	T.expect(t, c.r.f == 0, "expected flag bit to be 0 at init")
	T.expect(t, c.pc == 0, "expected pc to be 0 at init")
	T.expect(t, type_of(c.pc) == u16, "expected pc to be of type u16")
}

@(test)
test_flag_set_unset :: proc(t: ^T.T) {
	log.info("testing flag set and unset")
	cont := new(Sys.Container)
	c := Comp.init_cpu(cont)
	defer {
		Comp.deinit_cpu(c)
		free(cont)
	}

	T.expect(t, c.r.f == 0, "expected flag to 0 at init")

	for i in 4 ..= 7 {
		bit := Comp.FlagBit(u8(i))
		Comp.set_flag_bit(c, bit)
		msg := fmt.tprintf("expected bit %d to be set", bit, true)
		T.expect(t, Comp.is_flag_set(c, bit) == true, msg)
	}

	for i in 4 ..= 7 {
		bit := Comp.FlagBit(u8(i))
		Comp.unset_flag_bit(c, bit)
		msg := fmt.tprintf("expected bit %d to be unset", bit, true)
		T.expect(t, Comp.is_flag_set(c, bit) == false, msg)
	}

	Comp.update_flags(c, true, true, false, false)
	T.expect(t, Comp.is_flag_set(c, Comp.FlagBit.Zero) == true, "expected zero bit to be set")
	T.expect(
		t,
		Comp.is_flag_set(c, Comp.FlagBit.Subtraction) == true,
		"expected subtraction bit to be set",
	)
	T.expect(
		t,
		Comp.is_flag_set(c, Comp.FlagBit.HalfCarry) == false,
		"expected half carry bit to be unset",
	)
	T.expect(t, Comp.is_flag_set(c, Comp.FlagBit.Carry) == false, "expected carry bit to be unset")

	flags: Comp.Flags
	Comp.get_flags(c, &flags)
	T.expect(t, flags.zero == true, "expected zero bit to be set")
	T.expect(t, flags.subtraction == true, "expected subtraction bit to be set")
	T.expect(t, flags.half_carry == false, "expected half carry bit to be unset")
	T.expect(t, flags.carry == false, "expected half carry bit to be unset")

}
