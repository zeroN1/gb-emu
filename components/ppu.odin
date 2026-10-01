package components

/*
	PPU - Picture Processing Unit
	-----------------------------
*/

import Sys "../system"

Ppu :: struct {
	container: ^Sys.Container,
}

init_ppu :: proc(cont: ^Sys.Container) -> ^Ppu {
	p, err := new(Ppu)
	if err != nil {
		panic("ppu init failed")
	}

	p.container = cont
	cont.ppu = p

	return p
}

deinit_ppu :: proc(p: ^Ppu) {
	free(p)
}

read_ppu :: proc(p: ^Ppu, addr: u16) -> u8 {
	return 0xFF
}

write_ppu :: proc(p: ^Ppu, addr: u16, v: u8) {}
