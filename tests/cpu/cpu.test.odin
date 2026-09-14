package cpu_tests

import "../../cpu"
import mem "../../memory"
import "core:log"
import T "core:testing"

@(test)
test_add_simple :: proc(t: ^T.T) {
	log.info("Testing ADD opcode simple case")
	r := mem.init_registers()
	f: mem.Flags
	defer free(r)

	mem.set_register8(r, mem.Register8.a, u8(5))
	T.expect_value(t, mem.get_register8(r, mem.Register8.a), u8(5))

	inst := cpu.AddInstruction {
		target = mem.Register8.a,
	}

	cpu.execute(r, inst)
	mem.get_flags(r, &f)
	T.expect_value(t, mem.get_register8(r, mem.Register8.a), u8(10))
	T.expect_value(t, f.carry, false)
	T.expect_value(t, f.zero, false)
	T.expect_value(t, f.subtraction, false)
	T.expect_value(t, f.half_carry, false)
}
