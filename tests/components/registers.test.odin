package components_test

import Comp "../../components"
import "core:log"
import T "core:testing"

@(test)
test_reg8_init :: proc(t: ^T.T) {
	log.info("testing 8-bit register init")
	r := Comp.init_registers8()
	defer free(r)

	T.expect_value(t, Comp.get_register8(r, Comp.Register8.b), 0)
	T.expect_value(t, Comp.get_register8(r, Comp.Register8.c), 0)
	T.expect_value(t, Comp.get_register8(r, Comp.Register8.d), 0)
	T.expect_value(t, Comp.get_register8(r, Comp.Register8.e), 0)
	T.expect_value(t, Comp.get_register8(r, Comp.Register8.h), 0)
	T.expect_value(t, Comp.get_register8(r, Comp.Register8.l), 0)
	T.expect_value(t, Comp.get_register8(r, Comp.Register8.hl), 0)
	T.expect_value(t, Comp.get_register8(r, Comp.Register8.a), 0)
}

@(test)
test_reg8_setter :: proc(t: ^T.T) {
	log.info("testing 8-bit register setter and getter")
	r := Comp.init_registers8()
	defer free(r)

	for i in 0 ..< 8 {
		dest := Comp.Register8(u8(i))
		v := u8(i + 1)
		Comp.set_register8(r, dest, v)
		T.expect_value(t, Comp.get_register8(r, dest), v)
	}

}
