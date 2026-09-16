package cpu

import M "../memory"
import "core:log"

LD :: proc(c: ^Cpu, dest: M.Register8, src: M.Register8) {
	v := M.get_register8(c.r, src)
	M.set_register8(c.r, dest, v)
}

HALT :: proc(c: ^Cpu) {
	log.info("HALTING")
}
