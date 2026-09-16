package cpu_tests

import "../../cpu"
import mem "../../memory"
import "core:log"
import T "core:testing"

@(test)
test_cpu_init :: proc(t: ^T.T) {
	log.info("Testing CPU init")
	c := cpu.init_cpu()


	defer {
		cpu.deinit_cpu(c)
	}

	T.expect_value(t, c != nil, true)
	T.expect_value(t, c.r != nil, true)
	T.expect_value(t, c.r.a, 0)
	T.expect_value(t, c.r.b, 0)
	T.expect_value(t, c.r.c, 0)
	T.expect_value(t, c.r.d, 0)
	T.expect_value(t, c.r.e, 0)
	T.expect_value(t, c.r.h, 0)
	T.expect_value(t, c.r.l, 0)
}

@(test)
test_cpu_opcode_decode :: proc(t: ^T.T) {
	log.info("Testing CPU opcode decoding")
	c := cpu.init_cpu()

	defer {
		cpu.deinit_cpu(c)
	}

	mem.set_register8(c.r, mem.Register8.a, u8(0x42))
	T.expect_value(t, mem.get_register8(c.r, mem.Register8.a), u8(0x42))

	ld_b_a := u8(0x47) // LD B, A
	ld_c_b := u8(0x48) // LD C, B
	ld_d_c := u8(0x51) // LD D, C
	ld_e_d := u8(0x5A) // LD E, D
	ld_h_e := u8(0x63) // LD H, E
	ld_l_h := u8(0x6C) // LD L, H

	cpu.execute(c, ld_b_a)
	T.expect_value(t, c.r.b, c.r.a)
	c.r.b = 0
	c.r.a = 0

	T.expect_value(t, c.r.b, 0)
	T.expect_value(t, c.r.a, 0)


}
