package system

/*
	A DI container for GB. Passing around explicit references
	to component read/write and step methods is getting cumbersome.
	Also, the code has ended up with duplicate references to components
	like mmu, cpu, among other components. Instead, this DI container
	will init and deinit all components as dependencies and code
	can simply pass along the container. Individual methods can
	now get component wide access and also eliminates the need
	for complex signalling
*/

Container :: struct {
	cpu:       rawptr,
	mmu:       rawptr,
	apu:       rawptr,
	jpad:      rawptr,
	st:        rawptr,
	timer:     rawptr,
	signal:    rawptr,
	ticker:    rawptr,
	mbc:       rawptr,
	cartridge: rawptr,
	ppu:       rawptr,
	rom:       rawptr,
}

Dependency :: enum u8 {
	Cpu,
	Mmu,
	Joypad,
	SerialTransfer,
	Timer,
	SignalBus,
	Mbc,
}
