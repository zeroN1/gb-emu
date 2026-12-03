package components

import Sys "../system"
import "core:fmt"

PendingOp :: enum {
	None,
	LD_RR,
	LD_SP,
	IMM_8,
	JP_UNCOND,
	RET_COND,
	POP,
	PUSH,
	CALL_UNCOND,
	CALL_COND,
	IMM_ALU,
	RET,
	RETI,
	JP_COND,
	LD_IMM16_A,
	LD_A_IMM16,
	RST,
}

Cpu :: struct {
	decoding_imm16_reg: u8,
	decoding_imm8_reg:  u8,
	r:                  ^Registers8,
	r16:                ^Registers16,
	pc:                 u16,
	pending:            PendingOp,
	ime:                bool, // interrupt master enable
	// 2 flags when imm8 and imm16 instructions are encountered; this will allow the CPU
	// to read the next 1 or 2 bytes as real value rather than instructions to execute
	// the 3rd flag is for 2 bytes value, set to true when 1st byte is read into memory
	// so next instruction exe cycle, decoding_imm16 == true && imm16_b1_loaded == true
	// which instructs to load the 2nd byte and reset the flag for next instruction
	imm16_b1_loaded:    bool,
	imm16_b2_loaded:    bool,
	stopped:            bool, // when STOP is encountered this flag is set. Joypad interrupt awakens it. Set in cycle after stop is instrcuted
	stop_read_next:     bool, // to read the following byte after stop; always 0x00; this is set on cycle stop is instructed
	pending_ime:        bool,
	halted:             bool, // skip step_cpu if halted
	imm16_bytes:        [2]u8,
	container:          ^Sys.Container,
}

init_cpu :: proc(container: ^Sys.Container) -> ^Cpu {
	c, e := new(Cpu)
	if e != nil {
		panic("Cpu init failed")
	}
	c.container = container
	c.r = init_registers8()
	c.r16 = init_registers16()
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
	fbit := c.r.f
	f.zero = ((fbit >> u8(FlagBit.Zero)) & 1) != 0
	f.subtraction = ((fbit >> u8(FlagBit.Subtraction)) & 1) != 0
	f.half_carry = ((fbit >> u8(FlagBit.HalfCarry)) & 1) != 0
	f.carry = ((fbit >> u8(FlagBit.Carry)) & 1) != 0
}

set_flag_bit :: proc(c: ^Cpu, bit: FlagBit) {
	c.r.f |= (1 << u8(bit))
}

unset_flag_bit :: proc(c: ^Cpu, bit: FlagBit) {
	c.r.f &= ~u8(1 << u8(bit))
}

is_flag_set :: proc(c: ^Cpu, bit: FlagBit) -> bool {
	return ((c.r.f >> u8(bit)) & 1) == 1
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

execute :: proc(c: ^Cpu, opcode: u8) -> u32 {
	x := (opcode >> 6) & 0x03
	y := (opcode >> 3) & 0x07
	z := opcode & 0x07

	switch x {

	case 0:
		// block0 command
		exe_block0_cmd(c, y, z)
	case 1:
		// block 1 command
		exe_block1_cmd(c, y, z)
	case 2:
		// block 2 command
		exe_block2_cmd(c, y, z)
	case 3:
		is_cb := opcode == 0xCB
		exe_block3_cmd(c, y, z, is_cb)
	case:
		panic("unknown block")
	}

	return Sys.C_1M
}

decode_imm16 :: proc(c: ^Cpu) {
	if !c.imm16_b1_loaded {
		LD_RR(c, 0) // y is ignored in these states
	} else if !c.imm16_b2_loaded {
		LD_RR(c, 0)
	} else {
		// both bytes read and cached; load
		v := (u16(c.imm16_bytes[1]) << 8) | u16(c.imm16_bytes[0])
		set_register16(c.r, c.r16, Register16(c.decoding_imm16_reg), v)
		// reset
		unset_decoding16_state(c)
	}
}

decode_imm8 :: proc(c: ^Cpu) {
	mmu := get_mmu(c.container)
	next_byte := read_mmu(mmu, c.pc)
	reg := Register8(c.decoding_imm8_reg)
	if reg != Register8.hl {
		set_register8(c.r, Register8(c.decoding_imm8_reg), next_byte)
	} else {
		addr := get_register16(c.r, c.r16, Register16.hl)
		write_mmu(mmu, addr, next_byte)
	}

	c.pending = PendingOp.None
	c.decoding_imm8_reg = 0
	c.pc += 1
}

decode_ld_sp :: proc(c: ^Cpu) {
	mmu := get_mmu(c.container)
	if !c.imm16_b1_loaded {
		LD_SP(c)
	} else if !c.imm16_b2_loaded {
		LD_SP(c)
	} else {
		addr := (u16(c.imm16_bytes[1]) << 8) | u16(c.imm16_bytes[0])
		sp_v := get_register16(c.r, c.r16, Register16.sp)
		write_mmu(mmu, addr, u8(sp_v & 0x00_FF))
		write_mmu(mmu, addr + 1, u8((sp_v >> 8) & 0x00_FF))
		unset_decoding16_state(c)

	}
}

// after each execution block, track total
// cycles and return at the end
step_cpu :: proc(c: ^Cpu) -> u32 {

	// 2. check halt state
	if c.halted {
		signal := get_signalbus(c.container)
		if (signal.flag & signal.ie) != 0 {
			c.halted = false
		}

		if c.halted {
			return Sys.C_1M // 4 T-Cycles consumed at halt
		}
	}

	ticker := get_ticker(c.container)
	signal := get_signalbus(c.container)
	mmu := get_mmu(c.container)

	// 3. check pending ops
	switch c.pending {
	case .None:
		break
	case .LD_RR:
		decode_imm16(c)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .LD_SP:
		decode_ld_sp(c)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .IMM_8:
		decode_imm8(c)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .RET_COND:
		RET_COND(c, c.decoding_imm16_reg)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .POP:
		POP(c, c.decoding_imm16_reg)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .PUSH:
		PUSH(c, c.decoding_imm16_reg)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .CALL_UNCOND:
		CALL_UNCOND(c, c.decoding_imm16_reg)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .CALL_COND:
		CALL_COND(c, c.decoding_imm16_reg)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .IMM_ALU:
		IMM_ALU(c, c.decoding_imm8_reg)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .JP_UNCOND:
		JP_UNCOND_CB(c)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .RET:
		RET(c)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .RETI:
		RETI(c)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M
	case .JP_COND:
		JP_COND(c, c.decoding_imm16_reg)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .LD_IMM16_A:
		LD_IMM16_A(c, c.decoding_imm16_reg)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .LD_A_IMM16:
		LD_A_IMM16(c, c.decoding_imm16_reg)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	case .RST:
		RST(c, c.decoding_imm16_reg)
		advance_ticker(ticker, Sys.C_1M)
		return Sys.C_1M

	}

	// 4. handle stop
	if c.stopped {
		if is_flag_set_signal(signal, SIFlags.Joypad) {
			c.stopped = false
			unset_flag_signal(signal, .Joypad)
		} else {
			advance_ticker(ticker, Sys.C_1M)
			return Sys.C_1M
		}
	}

	// 5. handle interrupts
	if c.ime {
		if (signal.flag & signal.ie) != 0 {
			for flag in SIF_FLAGS_LIST {
				if (signal.flag & signal.ie & (1 << u8(flag))) != 0 {

					unset_flag_signal(signal, flag)
					c.ime = false

					sp := get_register16(c.r, c.r16, Register16.sp)
					set_register16(c.r, c.r16, Register16.sp, sp - 1)
					sp = get_register16(c.r, c.r16, Register16.sp)
					write_mmu(mmu, sp, u8(c.pc >> 8))

					set_register16(c.r, c.r16, Register16.sp, sp - 1)
					write_mmu(mmu, sp - 1, u8(c.pc & 0x00_FF))

					switch flag {
					case .VBlank:
						c.pc = IEH_VECTOR[0]
					case .LcdStat:
						c.pc = IEH_VECTOR[1]
					case .Timer:
						c.pc = IEH_VECTOR[2]
					case .Serial:
						c.pc = IEH_VECTOR[3]
					case .Joypad:
						c.pc = IEH_VECTOR[4]
					}

					advance_ticker(ticker, Sys.C_1M * 5)
					return Sys.C_1M * 5
				}
			}
		}
	}

	// 6. fetch and execute
	total := u32(0)
	opcode := read_mmu(mmu, c.pc)
	c.pc += 1
	advance_ticker(ticker, Sys.C_1M)
	total += Sys.C_1M

	count := execute(c, opcode)
	advance_ticker(ticker, count)
	total += count
	sync_comp_cycles(ticker, .Timer)
	sync_comp_cycles(ticker, .Ppu)
	sync_comp_cycles(ticker, .Apu)
	sync_comp_cycles(ticker, .SerialTransfer)

	if c.pending_ime {
		c.pending_ime = false
		c.ime = true
	}

	return total
}

exe_block0_cmd :: proc(c: ^Cpu, y: u8, z: u8) {
	if z == 0 {
		// nop and jumps
		switch y {
		case 0:
			NOP(c)
		case 1:
			STOP(c)
		case 3:
			JR_UNCOND(c)
		case 4 ..= 7:
			JR_COND(c, y)
		case:
			panic("unknown block 0 command")
		}
	} else if z == 1 {
		// 16-bit load imm and add hl, rr
		q := y & 1
		if q == 0 {
			// LD_RR
			LD_RR(c, y)
		} else {
			// ADD
			ADD_HL(c, y)
		}
	} else if z == 2 {
		// indirect 8-bit loads
		q := y & 1
		p := y >> 1
		mmu := get_mmu(c.container)
		if q == 0 {
			// STORE
			reg := Register16.hl if p >= 2 else Register16(p)
			addr := get_register16(c.r, c.r16, reg)
			v := get_register8(c.r, Register8.a)
			write_mmu(mmu, addr, v)
			if p >= 2 {
				if p == 2 {
					INC_RR(c, Register16.hl)
				} else {
					DEC_RR(c, Register16.hl)
				}
			}

		} else {
			// LD
			reg := Register16.hl if p >= 2 else Register16(p)
			addr := get_register16(c.r, c.r16, reg)
			v := read_mmu(mmu, addr)
			set_register8(c.r, Register8.a, v)
			if p >= 2 {
				if p == 2 {
					INC_RR(c, Register16.hl)
				} else {
					DEC_RR(c, Register16.hl)
				}
			}
		}
	} else if z == 3 {
		// INC/DEC rr
		q := y & 1
		reg := Register16(y >> 1)
		if q == 0 {
			INC_RR(c, reg)
		} else {
			DEC_RR(c, reg)
		}
	} else if z == 4 {
		INCR(c, Register8(y))
	} else if z == 5 {
		DECR(c, Register8(y))
	} else if z == 6 {
		// 8-bit imm read
		c.pending = PendingOp.IMM_8
		c.decoding_imm8_reg = y
	} else if z == 7 {
		// rotate a and special instructions
		switch SpecialCmds(y) {
		case .rlca:
			RLCA(c)
		case .ld:
			LD_SP(c)
		case .rla:
			RLA(c)
		case .rra:
			RRA(c)
		case .daa:
			DAA(c)
		case .cpl:
			CPL(c)
		case .scf:
			SCF(c)
		case .ccf:
			CCF(c)

		}
	}
}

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

exe_block3_cmd :: proc(c: ^Cpu, y: u8, z: u8, is_cb: bool = false) {
	if is_cb {
		exe_cb_cmd(c)
		return
	}
	switch z {
	case 0:
		switch y {
		case 0 ..= 3:
			RET_COND(c, y)
		case 4:
			LDH(c, y)
		case 5:
			ADD_SP(c, y)
		case 6:
			LDH_A(c, y)
		case 7:
			LD_HL(c, y)
		}

	case 1:
		q := y & 1
		p := y >> 1
		if q == 0 {
			POP(c, y)
		} else {
			switch p {
			case 0:
				RET(c)
			case 1:
				RETI(c)
			case 2:
				JP_HL(c)
			case 3:
				LD_SP_HL(c, y)
			}
		}

	case 2:
		switch y {
		case 0 ..= 3:
			JP_COND(c, y)
		case 4:
			LD_C_A(c, y)
		case 5:
			LD_IMM16_A(c, y)
		case 6:
			LD_A_C(c, y)
		case 7:
			LD_A_IMM16(c, y)
		}

	case 3:
		switch y {
		case 0:
			JP_UNCOND_CB(c)

		case 6:
			DI(c)
		case 7:
			EI(c)

		}

	case 4:
		switch y {
		case 0 ..= 3:
			CALL_COND(c, y)
		}

	case 5:
		q := y & 1
		p := y >> 1

		if q == 0 {
			PUSH(c, y)
		} else {
			if p == 0 {
				CALL_UNCOND(c, y)
			}
		}

	case 6:
		IMM_ALU(c, y)

	case 7:
		RST(c, y)

	case:
		panic("unknown block3 cmd")
	}
}

exe_cb_cmd :: proc(c: ^Cpu) {
	mmu := get_mmu(c.container)
	sub_op := read_mmu(mmu, c.pc)
	c.pc += 1

	x := (sub_op >> 6) & 0x03
	y := (sub_op >> 3) & 0x07
	z := sub_op & 0x07

	switch x {
	case 0:
		// rotate and shift on HL
		switch y {
		case 0:
			CB_RLC(c, z)
		case 1:
			CB_RRC(c, z)
		case 2:
			CB_RL(c, z)
		case 3:
			CB_RR(c, z)
		case 4:
			CB_SLA(c, z)
		case 5:
			CB_SRA(c, z)
		case 6:
			CB_SWAP(c, z)
		case 7:
			CB_SRL(c, z)
		}
	case 1:
		CB_BIT(c, y, z)
	case 2:
		CB_RES(c, y, z)
	case 3:
		CB_SET(c, y, z)
	}
}

inc_pc :: proc(c: ^Cpu) {
	c.pc += 1
}

get_pc :: proc(c: ^Cpu) -> u16 {
	return c.pc
}

set_pc :: proc(c: ^Cpu, v: u16) {
	c.pc = v
}
