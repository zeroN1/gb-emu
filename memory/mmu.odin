package memory

// MMU - Memory Management Unit
// The central abstraction that controls I/O to and from the main
// RAM (also ROM?) that is 64KB in size

Mmu :: struct {
	mem: [65536]u8, // 64KB
}

init_mmu :: proc() -> ^Mmu {
	m, err := new(Mmu)
	if err != nil {
		panic("mmu init failed")
	}

	return m
}

read_mem :: proc(m: ^Mmu, add: u16) -> u8 {
	return m.mem[add]
}

write_mem :: proc(m: ^Mmu, add: u16, v: u8) {
	m.mem[add] = v
}
