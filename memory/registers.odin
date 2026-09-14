package memory

/*
	The LR35902 has eight 8-bit registers:
	A (Accumulator), F (Flags), B, C, D, E, H, and L.
	These can be accessed individually as 8-bit values or combined in pairs as 16-bit registers:
	 - AF: Accumulator and Flags
	 - BC: General purpose / memory address storage
	 - DE: General purpose / memory address storage
	 - HL: High/Low pointer (the primary memory indirect addressing register)
	Additionally, there are two dedicated 16-bit registers:
	 - PC (Program Counter): Holds the memory address of the next instruction byte to read.
	 - SP (Stack Pointer): Holds the memory address pointing to the current top of the call stack in RAM.
*/
Registers :: struct {
	a:  u8, // accumulator
	b:  u8,
	c:  u8,
	d:  u8,
	e:  u8,
	f:  u8, // flags
	h:  u8, // high pointer
	l:  u8, // low pointer
	pc: u16,
	sp: u16,
}

Register8 :: enum {
	a,
	b,
	c,
	d,
	e,
	f,
	h,
	l,
}

Register16 :: enum {
	pc,
	sp,
	af,
	bc,
	de,
	hl,
}

/*
	The "f" register is a special register called the "flags" register. The lower four bits 
	of the register are always 0s and the CPU automatically writes to the upper four bits when 
	certain things happen. In other words, the CPU "flags" certain states. They have the following names and positions:

	Bit 0-3	: 0
	Bit 7	: "zero"
	Bit 6	: "subtraction"
	Bit 5	: "half carry"
	Bit 4	: "carry"
*/

FlagBit :: enum u8 {
	Zero        = 7,
	Subtraction = 6,
	HalfCarry   = 5,
	Carry       = 4,
}

Flags :: struct {
	carry:       bool,
	half_carry:  bool,
	subtraction: bool,
	zero:        bool,
}

// Constructor
init_registers :: proc() -> ^Registers {
	r, e := new(Registers)
	if e != nil {
		panic("Register init failed")
	}

	r^ = {
		a  = 0,
		b  = 0,
		c  = 0,
		d  = 0,
		e  = 0,
		f  = 0,
		h  = 0,
		l  = 0,
		pc = 0,
		sp = 0,
	}

	return r
}

// 8 bit single register accessors
get_register8 :: proc(r: ^Registers, type: Register8) -> u8 {
	switch type {
	case .a:
		return r.a
	case .b:
		return r.b
	case .c:
		return r.c
	case .d:
		return r.d
	case .e:
		return r.e
	case .f:
		return r.f
	case .h:
		return r.h
	case .l:
		return r.l
	case:
		panic("Bad 8 bit Register")
	}
}

set_register8 :: proc(r: ^Registers, type: Register8, v: u8) {
	switch type {
	case .a:
		r.a = v
	case .b:
		r.b = v
	case .c:
		r.c = v
	case .d:
		r.d = v
	case .e:
		r.e = v
	case .f:
		r.f = v & 0xF0
	case .h:
		r.h = v
	case .l:
		r.l = v
	case:
		panic("Bad 8 bit register")
	}
}

get_register16 :: proc(r: ^Registers, type: Register16) -> u16 {
	switch type {
	case .bc:
		return u16(r.b) << 8 | u16(r.c)
	case .de:
		return u16(r.d) << 8 | u16(r.e)
	case .af:
		// The bottom 4 bits of F are always zero on the LR35902
		return u16(r.a) << 8 | u16(r.f & 0xF0)
	case .hl:
		return u16(r.h) << 8 | u16(r.l)
	case .pc:
		return r.pc
	case .sp:
		return r.sp
	case:
		panic("Bad 16 bit register")
	}
}

set_register16 :: proc(r: ^Registers, type: Register16, v: u16) {
	// hi_mask := u16(0xFF00) // 11111111 00000000 high 8 bits untouched, low 8 bits set to 0
	// lo_mask := u16(0xFF) // 00000000 11111111 high 8 bits set to 0, low 8 bits untouched
	hi := u8(v >> 8) // equivalent to applying hi_mask
	lo := u8(v) // equivalent to applying lo_mask

	switch type {
	case .bc:
		r.b = hi
		r.c = lo
	case .pc:
		r.pc = v
	case .sp:
		r.sp = v
	case .de:
		r.d = hi
		r.e = lo
	case .hl:
		r.h = hi
		r.l = lo
	case .af:
		r.a = hi
		r.f = lo & 0xF0 // discard the lower 4 bits in F
	case:
		panic("Bad 16 bit registers")

	}
}

get_flags :: proc(r: ^Registers, f: ^Flags) {
	fbit := get_register8(r, Register8.f)
	f.zero = ((fbit >> FlagBit.Zero) & 1) != 0
	f.subtraction = ((fbit >> FlagBit.Subtraction) & 1) != 0
	f.half_carry = ((fbit >> FlagBit.HalfCarry) & 1) != 0
	f.carry = ((fbit >> FlagBit.Carry) & 1) != 0
}

set_flag :: proc(r: ^Registers, bit: FlagBit) {
	r.f |= (1 << u8(bit))
}

unset_flag :: proc(r: ^Registers, bit: FlagBit) {
	r.f &= ~u8(1 << u8(bit))
}

is_flag_set :: proc(r: ^Registers, bit: FlagBit) -> bool {
	return ((r.f >> u8(bit)) & 1) == 1
}
