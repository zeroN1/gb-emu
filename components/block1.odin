package components

import "core:log"

LD :: proc(c: ^Cpu, dest: Register8, src: Register8) {
	v := get_register8(c.r, src)
	set_register8(c.r, dest, v)
}

HALT :: proc(c: ^Cpu) {
	log.info("HALTING")
}
