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
	reg: [8]u8,
	f:   u8, // this 8-bit register is mapped out to keep symmetry for selection logic; adding it to reg breaks at Register8(X) code
}

Registers16 :: struct {
	// 0: pc
	// 1: sp
	reg: [2]u16,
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
	af,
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

	return r
}

init_registers16 :: proc() -> ^Registers16 {
	r16, e := new(Registers16)
	if e != nil {
		panic("16-bit registers init failed")
	}

	return r16
}

// 8 bit single register accessors
get_register8 :: proc(r: ^Registers8, type: Register8) -> u8 {
	return r.reg[u8(type) % 8]
}

set_register8 :: proc(r: ^Registers8, type: Register8, v: u8) {
	r.reg[u8(type) % 8] = v
}

get_register16 :: proc(r: ^Registers8, r16: ^Registers16, type: Register16) -> u16 {
	switch type {
	case .bc:
		return u16(r.reg[u8(Register8.b)]) << 8 | u16(r.reg[u8(Register8.c)])
	case .de:
		return u16(r.reg[u8(Register8.d)]) << 8 | u16(r.reg[u8(Register8.e)])
	case .sp:
		return r16.reg[1]
	case .pc:
		return r16.reg[0]
	case .hl:
		return u16(r.reg[u8(Register8.h)]) << 8 | u16(r.reg[u8(Register8.l)])
	case .af:
		return u16(r.reg[u8(Register8.a)]) << 8 | u16(r.f)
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
		r.reg[u8(Register8.b)] = hi
		r.reg[u8(Register8.c)] = lo
	case .de:
		r.reg[u8(Register8.d)] = hi
		r.reg[u8(Register8.e)] = lo
	case .hl:
		r.reg[u8(Register8.h)] = hi
		r.reg[u8(Register8.l)] = lo
	case .sp:
		r16.reg[1] = v
	case .pc:
		r16.reg[0] = v
	case .af:
		r.reg[u8(Register8.a)] = hi
		r.f = lo
	case:
		panic("Bad 16 bit registers")

	}
}
