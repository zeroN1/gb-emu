package main

import "core:fmt"
import "memory"

main :: proc() {
	fmt.println("Starting emulator")
	regs := memory.Registers {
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
}
