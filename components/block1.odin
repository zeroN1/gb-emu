package components

import "core:log"

LD :: proc(c: ^Cpu, dest: Register8, src: Register8) {
	mmu := get_mmu(c.container)
	v := get_register8_or_hl(c, mmu, src)
	set_register8_or_hl(c, mmu, dest, v)
}

HALT :: proc(c: ^Cpu) {
	signal := get_signalbus(c.container)
	if signal != nil && !c.ime && (signal.flag & signal.ie) != 0 {
		// HALT bug: CPU doesn't halt; next fetch re-reads the same PC
		c.halt_bug = true
	} else {
		c.halted = true
	}
}
