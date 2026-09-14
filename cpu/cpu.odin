package cpu

import mem "./../memory"
import "core:fmt"
import "core:math/bits"

AddInstruction :: struct {
	target: mem.Register8,
}

AdcInstruction :: struct {
	target: mem.Register8,
}

AndInstruction :: struct {
	target: mem.Register8,
}

Instruction :: union {
	AddInstruction,
	AdcInstruction,
	AndInstruction,
}

execute :: proc(r: ^mem.Registers, instruction: Instruction) {
	switch i in instruction {
	case AddInstruction:
		value := mem.get_register8(r, i.target)
		add(r, value)
	case AdcInstruction:
		value := mem.get_register8(r, i.target)
		adc(r, value)
	case AndInstruction:
		and(r, i.target)
	case:
		panic("Bad instruction")
	}
}

add :: proc(r: ^mem.Registers, value: u8) -> u8 {
	low_mask := u8(0xF)
	half_carry :=
		((mem.get_register8(r, mem.Register8.a) & low_mask) + (value & low_mask)) > low_mask

	sum, overflowed := bits.overflowing_add(r.a, value)
	mem.set_register8(r, mem.Register8.a, sum)

	if sum == 0 {
		mem.set_flag(r, mem.FlagBit.Zero)
	} else {
		mem.unset_flag(r, mem.FlagBit.Zero)
	}

	mem.unset_flag(r, mem.FlagBit.Subtraction)

	if (overflowed) {
		mem.set_flag(r, mem.FlagBit.Carry)
	} else {
		mem.unset_flag(r, mem.FlagBit.Carry)
	}

	if half_carry {
		mem.set_flag(r, mem.FlagBit.HalfCarry)
	} else {
		mem.unset_flag(r, mem.FlagBit.HalfCarry)
	}

	return sum
}

adc :: proc(r: ^mem.Registers, value: u8) -> u8 {
	low_mask := u8(0xF)
	// 1. Extract Carry Bit
	c := u8(1) if mem.is_flag_set(r, mem.FlagBit.Carry) else u8(0)
	a := mem.get_register8(r, mem.Register8.a)

	// 2. Evaluate Half Carry
	half_carry := ((a & low_mask) + (value & low_mask) + c) > low_mask

	// 3. Evaluate Full Carry
	full_sum := u16(a) + u16(value) + u16(c)
	full_carry := full_sum > 0xFF

	// 4. Calculate Final 8-bit Result
	sum := u8(full_sum)

	// 5. Update State
	mem.set_register8(r, mem.Register8.a, sum)
	if sum == 0 {
		mem.set_flag(r, mem.FlagBit.Zero)
	} else {
		mem.unset_flag(r, mem.FlagBit.Zero)
	}
	mem.unset_flag(r, mem.FlagBit.Subtraction)
	if half_carry {
		mem.set_flag(r, mem.FlagBit.HalfCarry)
	} else {
		mem.unset_flag(r, mem.FlagBit.HalfCarry)
	}

	if full_carry {
		mem.set_flag(r, mem.FlagBit.Carry)
	} else {
		mem.unset_flag(r, mem.FlagBit.Carry)
	}

	return sum
}

and :: proc(r: ^mem.Registers, tgt: mem.Register8) {
	// 1. Perform logical AND and update register
	anded := mem.get_register8(r, mem.Register8.a) & mem.get_register8(r, tgt)
	mem.set_register8(r, mem.Register8.a, anded)

	// 2. Update flags
	if anded == 0 {
		mem.set_flag(r, mem.FlagBit.Zero)
	} else {
		mem.unset_flag(r, mem.FlagBit.Zero)
	}
	mem.unset_flag(r, mem.FlagBit.Subtraction)
	// Half Carry Flag
	// Always set to 1 (this is a hardware quirk of the Game Boy CPU for AND operations)
	mem.set_flag(r, mem.FlagBit.HalfCarry)

	// Carry Flag (C): Always reset to 0
	mem.unset_flag(r, mem.FlagBit.Carry)
}

or :: proc(r: ^mem.Registers, tgt: mem.Register8) {
	// 1. Perform bitwise OR
	ored := mem.get_register8(r, mem.Register8.a) | mem.get_register8(r, tgt)
	mem.set_register8(r, mem.Register8.a, ored)

	// 2. Update flags
	if ored == 0 {
		mem.set_flag(r, mem.FlagBit.Zero)
	} else {
		mem.unset_flag(r, mem.FlagBit.Zero)
	}

	mem.unset_flag(r, mem.FlagBit.Subtraction)
	// Half Carry and Carry always set to 0
	mem.unset_flag(r, mem.FlagBit.HalfCarry)
	mem.unset_flag(r, mem.FlagBit.Carry)
}
