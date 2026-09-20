package components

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
Registers8 :: struct {
	b:  u8, // 0
	c:  u8, // 1
	d:  u8, // 2
	e:  u8, // 3
	h:  u8, // 4 high pointer
	l:  u8, // 5 low pointer
	hl: u8, // 6
	a:  u8, // 7
}

Registers16 :: struct {
	pc: u16,
	sp: u16,
}

Register8 :: enum u8 {
	b,
	c,
	d,
	e,
	h,
	l,
	hl,
	a,
}

Register16 :: enum {
	// these are 2 8-bit registers packed into a 16-bit memory loc/register
	bc,
	de,
	hl,

	// only the following two are physical 16-bit registers
	sp,
	pc,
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
init_registers8 :: proc() -> ^Registers8 {
	r, e := new(Registers8)
	if e != nil {
		panic("8-bit registers init failed")
	}

	r^ = {
		a  = 0,
		b  = 0,
		c  = 0,
		d  = 0,
		e  = 0,
		h  = 0,
		l  = 0,
		hl = 0,
	}

	return r
}

init_registers16 :: proc() -> ^Registers16 {
	r16, e := new(Registers16)
	if e != nil {
		panic("16-bit registers init failed")
	}

	r16^ = {
		sp = 0,
		pc = 0,
	}

	return r16
}

// 8 bit single register accessors
get_register8 :: proc(r: ^Registers8, type: Register8) -> u8 {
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
	case .hl:
		return r.hl
	case .h:
		return r.h
	case .l:
		return r.l
	case:
		panic("Bad 8 bit Register")
	}
}

set_register8 :: proc(r: ^Registers8, type: Register8, v: u8) {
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
	case .h:
		r.h = v
	case .l:
		r.l = v
	case .hl:
		r.hl = v
	case:
		panic("Bad 8 bit register")
	}
}

get_register16 :: proc(r: ^Registers8, r16: ^Registers16, type: Register16, f: u8) -> u16 {
	switch type {
	case .bc:
		return u16(r.b) << 8 | u16(r.c)
	case .de:
		return u16(r.d) << 8 | u16(r.e)
	case .sp:
		return r16.sp
	case .pc:
		return r16.pc
	case .hl:
		return u16(r.h) << 8 | u16(r.l)
	case:
		panic("Bad 16 bit register")
	}
}

set_register16 :: proc(r: ^Registers8, r16: ^Registers16, type: Register16, v: u16) {
	// hi_mask := u16(0xFF00) // 11111111 00000000 high 8 bits untouched, low 8 bits set to 0
	// lo_mask := u16(0xFF) // 00000000 11111111 high 8 bits set to 0, low 8 bits untouched
	hi := u8(v >> 8) // equivalent to applying hi_mask
	lo := u8(v) // equivalent to applying lo_mask

	switch type {
	case .bc:
		r.b = hi
		r.c = lo
	case .de:
		r.d = hi
		r.e = lo
	case .hl:
		r.h = hi
		r.l = lo
	case .sp:
		r16.sp = v
	case .pc:
		r16.pc = v
	case:
		panic("Bad 16 bit registers")

	}
}
