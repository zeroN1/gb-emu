/*

Key Architectural Detail: Machine Cycles vs. T-Cycles
-----------------------------------------------------

The Game Boy CPU (LR35902) clock is 4,194,304 Hz (T-Cycles), while instructions execute on M-Cycles
 (1 M-Cycle = 4 T-Cycles).
 - CPU Execution: Each instruction takes 1 to 6 M-Cycles (4 to 24 T-Cycles).
 - MMU Bus Access: Every memory read or write takes exactly 1M-Cycle (4T-Cycles).
 - APU & Timers: Advance on T-Cycles (or M-Cycles, since 1M-Cycle = 4T-Cycles).By incrementing the Ticker by 4 T-Cycles 
    per M-Cycle (or per memory read/write phase during instruction execution), all components stay synchronized 
    without complex function return values.


Component Cycle Cost Reference
------------------------------

Component / Operation       |   Execution Duration      |       T-Cycles Added      |       Notes
-----------------------------------------------------------------------------------------------------------------------
    Opcode Fetch            |       1M-Cycle            |           4               | Every opcode read consumes 1 M-Cycle.
-----------------------------------------------------------------------------------------------------------------------
    8-bit Memory Read/Write |       1M-Cycle            |           4               | E.g., LD A, (HL) or LD (HL), A.
-----------------------------------------------------------------------------------------------------------------------
    16-bit Immediate Read   |       2M-Cycles           |           8               | E.g., LD BC, u16 (2 byte reads).
-----------------------------------------------------------------------------------------------------------------------
Register-to-Register ALU    |       1 M-Cycle           |           4               | E.g., ADD A, B (no extra memory access).
-----------------------------------------------------------------------------------------------------------------------
    Register 16-bit ALU     |       2 M-Cycles          |           8               | E.g., ADD HL, BC.
-----------------------------------------------------------------------------------------------------------------------
    Taken Branch / Jump     |       +1M-Cycles          |           +4              | Branch taken penalty (e.g., JR Z, rel).
------------------------------------------------------------------------------------------------------------------------
Hardware I/O Read / Write   |       1M-Cycle            |           4               | Handled via MMU read/write cycle.
-----------------------------------------------------------------------------------------------------------------------
Timer / APU / Joypad Step   |       Driven by CPU       |           0               | These consume cycles; they do not generate them.
-----------------------------------------------------------------------------------------------------------------------


The Ticker Abstraction Model
----------------------------
Rather than keeping separate cycle counters per component, the standard design uses a Global Cycle Counter 
alongside a Catch-Up Mechanism for child components.

Possible Fields:
    - master_t_cycles (u64): The total accumulated T-cycles since emulator power-on.
    - master_m_cycles (u64): Total M-cycles (master_t_cycles / 4).
    - component_last_t (Map/Struct per component):
        -- apu_last_t: Timestamp of the last T-cycle when the APU was ticked.
        -- timer_last_t: Timestamp of the last T-cycle when the Timer was ticked.
        -- ppu_last_t: Timestamp of the last T-cycle when the PPU was ticked.


Execution Flow in the Main Emulator Loop
----------------------------------------

- CPU Advances: Executing an instruction (or memory read/write) calls ticker_add(4) to advance master_t_cycles.
- Catch-Up Synchronization (On Demand or Per Loop):
    -- Before a component processes data or performs an I/O side-effect, it checks:
            Delta T = master_t_cycles - component_last_t
    -- The component steps forward by Delta T cycles to catch up to the current CPU time.
    -- component_last_t is updated to master_t_cycles.

- End-of-Frame Throttling: After a frame completes (70,224 T-Cycles), compare master_t_cycles 
    against host system clock time to regulate emulation speed to 59.73 Hz.


*/

package components

import Sys "../system"

TickerComponent :: enum u8 {
	Ppu,
	Timer,
	Apu,
	SerialTransfer,
}

Ticker :: struct {
	master_t_cycles: u64,
	master_m_cycles: u64,
	comp_last_t:     map[TickerComponent]u64,
	container:       ^Sys.Container,
}

init_ticker :: proc(cont: ^Sys.Container) -> ^Ticker {
	t, err := new(Ticker)
	if err != nil {
		panic("ticker init failed")
	}

	t.container = cont
	cont.ticker = t

	return t
}

deinit_ticker :: proc(t: ^Ticker) {
	delete(t.comp_last_t)
	free(t)
}

/*
	Component catch-up and sync with master clock
*/
sync_comp_cycles :: proc(t: ^Ticker, comp: TickerComponent) {
	last := t.comp_last_t[comp]
	if last < t.master_t_cycles {
		delta_t := u32(t.master_t_cycles - last)
		// update last_ticker
		t.comp_last_t[comp] = t.master_t_cycles

		#partial switch comp {
		case .Apu:
			apu := get_apu(t.container)
			step_apu(apu, delta_t)
		case .Ppu:
			ppu := get_ppu(t.container)
			step_ppu(ppu, delta_t)
		case .Timer:
			timer := get_timer(t.container)
			step_timer(timer, delta_t)
		case .SerialTransfer:
			serial := get_serialtransfer(t.container)
			step_serialtransfer(serial, delta_t)
		}
	}
}

/*
	Called by CPU/MMU and only advances the master tickers
*/
advance_ticker :: proc(t: ^Ticker, t_cycles: u32) {
	// update master cycle
	t.master_t_cycles += u64(t_cycles)
	t.master_m_cycles = t.master_t_cycles / 4
}
