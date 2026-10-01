package components

import Sys "../system"
import "core:fmt"

Cpu :: struct {
	f:               u8, // flag bit
	r:               ^Registers8,
	r16:             ^Registers16,
	pc:              u16,
	ime:             bool, // interrupt master enable

	// 2 flags when imm8 and imm16 instructions are encountered; this will allow the CPU
	// to read the next 1 or 2 bytes as real value rather than instructions to execute
	// the 3rd flag is for 2 bytes value, set to true when 1st byte is read into memory
	// so next instruction exe cycle, decoding_imm16 == true && imm16_b1_loaded == true
	// which instructs to load the 2nd byte and reset the flag for next instruction
	decoding_imm8:   bool,
	decoding_imm16:  bool,
	imm16_b1_loaded: bool,
	container:       ^Sys.Container,
}

init_cpu :: proc(container: ^Sys.Container) -> ^Cpu {
	c, e := new(Cpu)
	if e != nil {
		panic("Cpu init failed")
	}
	c.container = container
	c.r = init_registers8()
	c.r16 = init_registers16()
	c.f = 0
	c.pc = 0

	// hoist itself to the container
	container.cpu = c

	return c
}

deinit_cpu :: proc(c: ^Cpu) {
	free(c.r)
	c.r = nil
	free(c.r16)
	c.r16 = nil

	ensure(c.r == nil, "failed 8-bit register deinit")
	ensure(c.r16 == nil, "failed 16-bit register deinit")

	free(c)
}

get_flags :: proc(c: ^Cpu, f: ^Flags) {
	fbit := c.f
	f.zero = ((fbit >> u8(FlagBit.Zero)) & 1) != 0
	f.subtraction = ((fbit >> u8(FlagBit.Subtraction)) & 1) != 0
	f.half_carry = ((fbit >> u8(FlagBit.HalfCarry)) & 1) != 0
	f.carry = ((fbit >> u8(FlagBit.Carry)) & 1) != 0
}

set_flag_bit :: proc(c: ^Cpu, bit: FlagBit) {
	c.f |= (1 << u8(bit))
}

unset_flag_bit :: proc(c: ^Cpu, bit: FlagBit) {
	c.f &= ~u8(1 << u8(bit))
}

is_flag_set :: proc(c: ^Cpu, bit: FlagBit) -> bool {
	return ((c.f >> u8(bit)) & 1) == 1
}

update_flags :: proc(c: ^Cpu, z: bool, n: bool, h: bool, carry: bool) {
	if z {
		set_flag_bit(c, FlagBit.Zero)
	} else {
		unset_flag_bit(c, FlagBit.Zero)
	}

	if n {
		set_flag_bit(c, FlagBit.Subtraction)
	} else {
		unset_flag_bit(c, FlagBit.Subtraction)
	}

	if h {
		set_flag_bit(c, FlagBit.HalfCarry)
	} else {
		unset_flag_bit(c, FlagBit.HalfCarry)
	}

	if carry {
		set_flag_bit(c, FlagBit.Carry)
	} else {
		unset_flag_bit(c, FlagBit.Carry)
	}
}

// compare operation that can be shared among block commands
cp_val :: proc(c: ^Cpu, val: u8) {
	a := get_register8(c.r, Register8.a)
	diff := i16(a) - i16(val)

	h := (a & 0x0F) < (val & 0x0F)

	update_flags(c, diff == 0, true, h, a < val)
}

execute :: proc(c: ^Cpu, opcode: u8) {
	x := (opcode >> 6) & 0x03
	y := (opcode >> 3) & 0x07
	z := opcode & 0x07

	switch x {

	case 0:
	// block0 command
	case 1:
		// block 1 command
		exe_block1_cmd(c, y, z)
	case 2:
		// block 2 command
		exe_block2_cmd(c, y, z)
	case 3:
	// block 3 command
	case:
		panic("unknown block")
	}
}

// after each execution block, track total
// cycles and return at the end
step_cpu :: proc(c: ^Cpu) -> u32 {
	return u32(0)
}

exe_block0_cmd :: proc(c: ^Cpu, y: u8, z: u8) {}

exe_block1_cmd :: proc(c: ^Cpu, y: u8, z: u8) {

	if (y == u8(Register8.hl) && z == y) {
		// halt
		HALT(c)
	} else {
		dest := Register8(y)
		src := Register8(z)

		LD(c, dest, src)
	}

}

exe_block2_cmd :: proc(c: ^Cpu, y: u8, z: u8) {
	src := Register8(z)
	switch y {
	case 0:
		ADD(c, src)
	case 1:
		ADC(c, src)
	case 2:
		SUB(c, src)
	case 3:
		SBC(c, src)
	case 4:
		AND(c, src)
	case 5:
		XOR(c, src)
	case 6:
		OR(c, src)
	case 7:
		CP(c, src)
	case:
		panic(fmt.tprintf("unknown block2 instruction: y = %d, z = %d", y, z))
	}
}

exe_block3_cmd :: proc(c: ^Cpu, y: u8, z: u8) {}

inc_pc :: proc(c: ^Cpu) {
	c.pc += 1
}

get_pc :: proc(c: ^Cpu) -> u16 {
	return c.pc
}

set_pc :: proc(c: ^Cpu, v: u16) {
	c.pc = v
}
