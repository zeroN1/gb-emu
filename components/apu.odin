package components

/*
	Audio Processing Unit (APU)
	===========================
	
	1. Where Does Sound Come From? (Cartridge vs. Console)
	------------------------------------------------------
	
	The Game Boy cartridge does not contain recorded sound files (like MP3s or WAVs). Game Boy ROMs are tiny (often 32KB to 1MB total),
	so storing pre-recorded audio was impossible.Instead, the cartridge only contains instructions 
	(e.g., "Play a C4 note on Channel 1 for 0.5 seconds, then sweep pitch up").
	
	The Game Boy console itself contains the synthesizer 
	hardware (the APU). The CPU reads instructions from the cartridge, writes to the APU registers (0xFF10–0xFF3F), 
	and the APU hardware generates physical electrical waves to feed into the speaker.

	2. Why Are There 4 Channels?
	----------------------------
	
	In the late 1980s, game music required distinct musical roles (melody, harmony, bass, and percussion). 
	The 4 channels each serve a specialized purpose:

		- Channels 1 & 2 (Pulse/Square Waves): Used for Lead Melody and Harmony. They produce the classic "chiptune" beep-boop sound.

		- Channel 3 (Custom Wave RAM): Used for Basslines or Low-frequency instruments. It can play smoother, deeper tones because you give it custom wave shapes.

		- Channel 4 (Noise): Used for Percussion (hi-hats, snare drums) and Sound Effects (explosions, wind). It makes unpitched, static crackle.

	+-----------------------------------------------------------------------+
	|                             GAME BOY APU                              |
	|                                                                       |
	|  +-------------------+  +-------------------+  +-------------------+  |
	|  | Channel 1: Pulse  |  | Channel 2: Pulse  |  | Channel 3: Wave   |  |
	|  | (Melody + Sweep)  |  | (Harmony/Counter) |  | (Basslines)       |  |
	|  +---------+---------+  +---------+---------+  +---------+---------+  |
	|            |                      |                      |            |
	|            +----------------------+----------------------+            |
	|                                   |                                   |
	|                         +---------v---------+                         |
	|                         | Channel 4: Noise  |                         |
	|                         | (Drums/Explosions)|                         |
	|                         +---------+---------+                         |
	|                                   |                                   |
	|                         +---------v---------+                         |
	|                         |   Stereo Mixer    |                         |
	|                         +---------+---------+                         |
	|                                   |                                   |
	+-----------------------------------|-----------------------------------+
                                    	v
                           	[ Raylib Audio Stream ]

	3. How Are Waveforms Generated digitally?
	-----------------------------------------

	At its core, a digital sound wave is just a series of numbers representing volume height (amplitude) over time.
		- Pulse (Square) Wave — Channels 1 & 2
			A pulse wave toggles rapidly between two levels: HIGH (Volume level, e.g., 15) and LOW (0).
			
			High (15)+-----+     +-----+     +-----+
					 |     |     |     |     |     |
			Low  (0) +     +-----+     +-----+     +-----

			-- Pitch (Frequency): Controlled by how fast it flips between High and Low. Faster flips = higher pitch.
			-- Duty Cycle: Controlled by how long it stays High versus Low during one cycle. 
				The APU supports 4 ratios: 12.5%, 25%, 50%, and $75%. Changing the duty cycle 
				changes the "timbre" or tone of the sound (thin/nasal vs. rich/hollow).
		
		- Custom Wave RAM — Channel 3
			Instead of flipping between high and low, Channel 3 reads a table of 32 4-bit numbers (values from 0 to 15) stored at memory locations 0xFF30–0xFF3F.

			15 |      /\
			   |     /  \
			8  |    /    \        /
   			   |   /      \      /
			0  |--/--------\----/---
      		0   16   31  (Sample index)
		
			The APU steps through these 32 numbers in a loop. By placing different numbers in Wave RAM, software can construct triangle waves, sine-like waves, or metallic tones.
		
		- Noise & LFSR — Channel 4
			LFSR stands for Linear Feedback Shift Register. It is just a 15-bit shift register that generates pseudo-random 1s and 0s.
			When generating noise, instead of stepping through a smooth wave, Channel 4 asks the LFSR: "Give me a random 1 or 0."
				-- If 1, output HIGH volume.
				-- If 0, output LOW volume.

			Flipping randomly between High and Low creates static noise.
				-- Shifting fast = crisp hi-hats.
				-- Shifting slow = low rumbling explosions.

	
	4. The Complete Sound Pipeline (From APU to Raylib)
	---------------------------------------------------

		- Step 1: Clock APU Every T-Cycle
				└─ Clock frequency timers for Ch 1, 2, 3, 4
  				└─ Advance Frame Sequencer every 8192 T-Cycles (512 Hz)

		- Step 2: Collect Current Output Amplitudes (0 to 15) for all 4 channels

		- Step 3: Mix Channels & Apply Stereo Panning (0xFF24, 0xFF25)
  				└─ Output = (Ch1 + Ch2 + Ch3 + Ch4) / 4   (Normalized float -1.0 to +1.0)

		- Step 4: Sample Rate Downsampling
  				└─ Every ~95 T-Cycles (4,194,304 / 44,100 ≈ 95.1 T-Cycles):
       				Push mixed sample float into a Ring Buffer / Queue

		- Step 5: Feed Raylib
  				└─ Raylib's audio callback triggers when it needs audio:
       				Pop floats from Queue -> Fill Raylib Stream Buffer -> Play!
*/

import Sys "../system"
import "core:container/queue"
import "core:sync"

// Internal types for APU

TARGET_RATE :: 44100.0 // 44.1Khz out signal
GB_CLOCK_SPEED :: 4194304.0 // 4.19 MHz
CYCLES_PER_SAMPLE :: GB_CLOCK_SPEED / TARGET_RATE // ~95.108934 T-Cycles
ALPHA :: 0.999958 // based on physical hardware or T-Cycles; for now fixed to this
RING_BUFFER_SIZE :: 4096

// used for silencing a channel when the counter hits 0
LengthCounter :: struct {
	counter: u16,
	enabled: bool,
}

// alter volume every 1/64th second (Ch 1, 2, 4)
VolumeEnvelope :: struct {
	volume:      u8, // active volume (0-15)
	initial_vol: u8, // starting volume loaded on trigger
	add_mode:    bool, // true = fade in (+1); false = fade out (-1)
	period:      u8, // pace of volume change (0 = disabled)
	timer:       u8, // countdown timer for envelope tick
}

// automatically bends pitch over time (Ch 1 only)
FrequencySweep :: struct {
	enabled:         bool,
	pace:            u8, // how often pitch changes (0 to 7)
	direction:       bool, // false = addition (pitch drops), true = subtraction (pitch goes up)
	individual_step: u8, // shift bit count (0-7)
	timer:           u8, // countdown timer for sweep tick
	shadow_freq:     u16, // internal frequency calculation 16-bit register
}

Channel1 :: struct {
	enabled:      bool,
	duty_pattern: u8, // 0 = 12.5%, 1 = 25%, 2 = 50%, 3 = 75%
	duty_step:    u8,
	frequency:    u16, // 11-bit frequency value (combined from NR13 + NR14)
	timer:        u16, // active frequency countdown timer
	length:       LengthCounter,
	envelope:     VolumeEnvelope,
	sweep:        FrequencySweep,
}

Channel2 :: struct {
	enabled:      bool,
	duty_pattern: u8, // same as ch1
	duty_step:    u8, // same as ch1
	frequency:    u16,
	timer:        u16,
	length:       LengthCounter,
	envelope:     VolumeEnvelope,
}

Channel3 :: struct {
	enabled:      bool,
	dac_enabled:  bool, // controlled by NR30 Bit 7
	frequency:    u16, // 11-bit frequency value
	timer:        u16,
	sample_index: u8, // acitve position in Wave RAM (0 to 31 nibbles)
	volume_code:  u8, // 0 = Mute, 1 = 100%, 2 = 50%, 3 = 25%
	length:       LengthCounter,
}

Channel4 :: struct {
	enabled:      bool,
	lfsr:         u16, // 15-bit shift register (init to 0x7FFF on trigger)
	timer:        u16, // clock divider countdown timer
	clock_shift:  u8, // frequency shift (NR43 bits 4-7)
	lfsr_width:   bool, // false = 15-bit mode, true = 7 bit mode (NR43 bit 3)
	divisor_code: u8, // base divisor ratio (NR43 bits 0-2)
	length:       LengthCounter,
	envelope:     VolumeEnvelope,
}

Channel :: union {
	Channel1,
	Channel2,
	Channel3,
	Channel4,
}

DivisorCode :: enum {
	Zero,
	One,
	Two,
	Three,
	Four,
	Five,
	Six,
	Seven,
}

ThreadSafeBuffer :: struct {
	b:     queue.Queue(f32),
	mutex: sync.Mutex,
}


// APU
Apu :: struct {
	enabled:            bool, // master flag to disable and enable APU; when disabled, reset all "registers"
	regs:               [0x16]u8, // APU channel/mixer registers; 22 bytes
	wave:               [0x10]u8, // wave form registers; 16 bytes
	buff:               ^ThreadSafeBuffer, // when draining in GB frame loop, lock and release mutex accordingly; use a tmp buffer to drain at once and not block too long
	container:          ^Sys.Container,

	// Master Volume (NR50)
	master_vol_left:    u8, // Bits 4-6 (0 to 7)
	master_vol_right:   u8, // Bits 0-2 (0 to 7)

	// Panning Matrix (NR51)
	panning_left:       u8, // Bits 4-7 (bitmask for Ch1-4)
	panning_right:      u8, // Bits 0-3 (bitmask for Ch1-4)

	// L and R capacitors
	capacitor_l:        f32,
	capacitor_r:        f32,

	// frame sequencer state
	frame_seq_step:     u8, // 0 to 7 (ticks at 512Hz)
	frame_seq_timer:    u32,

	// audio synthesis state
	sample_accumulator: f32, // accumulates T-cycles for downsampling rate for output to sound hardware (44.1KHz)

	// channels
	ch1:                Channel1,
	ch2:                Channel2,
	ch3:                Channel3,
	ch4:                Channel4,

	// Divisor Code Lookup Table
	DivisorCodeMap:     ^map[DivisorCode]u8,
}

init_apu :: proc(cont: ^Sys.Container) -> ^Apu {
	a, err := new(Apu)
	if err != nil {
		panic("apu init failed")
	}

	a.container = cont
	cont.apu = a

	div_map, m_err := new(map[DivisorCode]u8)
	if m_err != nil {
		panic("apu init failed: divisor map init failed")
	}

	div_map[.Zero] = 8
	div_map[.One] = 16
	div_map[.Two] = 32
	div_map[.Three] = 48
	div_map[.Four] = 64
	div_map[.Five] = 80
	div_map[.Six] = 96
	div_map[.Seven] = 112

	a.DivisorCodeMap = div_map

	buff, buff_err := new(ThreadSafeBuffer)
	if buff_err != nil {
		panic("thread safe buffer init failed")
	}

	queue.init(&buff.b, RING_BUFFER_SIZE)
	a.buff = buff

	return a
}

deinit_apu :: proc(a: ^Apu) {
	free(a.DivisorCodeMap)
	queue.destroy(&a.buff.b)
	free(a.buff)
	free(a)
}

/*
	1. Clear All Channels Immediately: ch1.enabled, ch2.enabled, ch3.enabled, and ch4.enabled must all be set to false
	2. Reset Internal Wave RAM Position Pointer: Channel 3's internal sample index resets to 0
	3. Zero Out APU Registers: All bytes in 0xFF10–0xFF25 are cleared to 0x00 internally 
		(though on DMG, length counters maintain their values on power-off, clearing the configuration registers is standard)
	4. Ignore Writes While Powered Off: While a.enabled == false, any CPU write to 0xFF10–0xFF25 must be ignored. Writes to Wave RAM 
		(0xFF30–0xFF3F) are still allowed
*/
reset_apu :: proc(a: ^Apu) {
	// 1
	a.ch1.enabled = false
	a.ch2.enabled = false
	a.ch3.enabled = false
	a.ch4.enabled = false

	// 2
	a.frame_seq_step = 0
	a.ch3.sample_index = 0

	// 3

	// internal apu buffer
	for i in 0 ..< len(a.regs) {
		a.regs[i] = u8(0x00)
	}
}

/*
	Writes to APU registers and wave rom
*/
write_apu :: proc(a: ^Apu, addr: u16, v: u8) {
	if !a.enabled && addr < u16(0xFF_26) do return // when disabled, no writes allowed

	// Store raw written byte for registers 0xFF10..=0xFF25
	if addr >= 0xFF10 && addr <= 0xFF25 {
		a.regs[addr - 0xFF10] = v
	}

	switch addr {
	// ch 1 fields
	case 0xFF_10:
		// NR10 (sw.pace, sw.direction, sw.indiv_step)
		sw := &a.ch1.sweep
		sw.pace = (v >> 4) & u8(0x07)
		sw.direction = ((v >> 3) & u8(0x01)) != 0
		sw.individual_step = v & u8(0x07)


	case 0xFF_11:
		// NR11 (duty_pattern, length.counter)
		a.ch1.duty_pattern = (v >> 6) & u8(0x03)
		length_load := v & u8(0x3F)
		a.ch1.length.counter = u16(64 - length_load)
	case 0xFF_12:
		// NR12 (volume envelope)
		a.ch1.envelope.initial_vol = (v >> 4) & 0x0F
		a.ch1.envelope.add_mode = ((v >> 3) & u8(0x01)) != 0
		a.ch1.envelope.period = v & u8(0x07)
	case 0xFF_13:
		// NR13 frequency lower 8-bits
		a.ch1.frequency = (a.ch1.frequency & 0x07_00) | u16(v)
	case 0xFF_14:
		// NR14 control/high
		a.ch1.length.enabled = ((v >> 6) & u8(0x01)) != 0
		freq_high := u16(v & 0x07) << 8
		a.ch1.frequency = (a.ch1.frequency & 0x00_FF) | freq_high

		triggered := ((v >> 7) & u8(0x01)) != 0
		if triggered {
			restart_ch1(a, triggered)
		}

	// ch2 fields
	case 0xFF_15:
		// NR20 unmapped
		return
	case 0xFF_16:
		// NR21 sound length/duty
		a.ch2.duty_pattern = (v >> 6) & u8(0x03)
		length_load := v & u8(0x3F)
		a.ch2.length.counter = u16(64 - length_load)

	case 0xFF_17:
		// NR22 volume envelope
		a.ch2.envelope.initial_vol = (v >> 4) & 0x0F
		a.ch2.envelope.add_mode = ((v >> 3) & u8(0x01)) != 0
		a.ch2.envelope.period = v & u8(0x07)

	case 0xFF_18:
		// NR23 frenquency lower 8-bits
		a.ch2.frequency = (a.ch2.frequency & 0x07_00) | u16(v)

	case 0xFF_19:
		// NR24 control/high
		a.ch2.length.enabled = ((v >> 6) & u8(0x01)) != 0
		freq_high := u16(v & 0x07) << 8
		a.ch2.frequency = (a.ch2.frequency & 0x00_FF) | freq_high
		triggered := ((v >> 7) & u8(0x01)) != 0

		if triggered {
			restart_ch2(a, triggered)
		}

	// ch3 fields
	case 0xFF_1A:
		// NR30 dac enable; channel cannot be active without DAC power. If the DAC is turned OFF, the channel is instantly disabled
		a.ch3.dac_enabled = ((v >> 7) & u8(0x01)) != 0
		if !a.ch3.dac_enabled {
			a.ch3.enabled = false
		}

	case 0xFF_1B:
		// NR31 sound length
		a.ch3.length.counter = u16(256 - u16(v))
	case 0xFF_1C:
		// NR32 volume output level
		a.ch3.volume_code = (v >> 5) & u8(0x03)
	case 0xFF_1D:
		// NR33 frequency lower 8-bits
		a.ch3.frequency = (a.ch3.frequency & 0x07_00) | u16(v)
	case 0xFF_1E:
		// NR34 control/high
		a.ch3.length.enabled = ((v >> 6) & u8(0x01)) != 0
		freq_high := u16(v & 0x07) << 8
		a.ch3.frequency = (a.ch3.frequency & 0x00_FF) | freq_high
		triggered := ((v >> 7) & u8(0x01)) != 0

		if triggered {
			restart_ch3(a, triggered)
		}

	// ch4 fields
	case 0xFF_1F:
		// NR40 unmapped
		return
	case 0xFF_20:
		// NR41 sound length
		length_load := v & u8(0x3F)
		a.ch4.length.counter = u16(64 - u16(length_load))
	case 0xFF_21:
		// NR42 volume envelope
		a.ch4.envelope.initial_vol = (v >> 4) & 0x0F
		a.ch4.envelope.add_mode = ((v >> 3) & u8(0x01)) != 0
		a.ch4.envelope.period = v & u8(0x07)
	case 0xFF_22:
		// NR43 polynomial control
		a.ch4.clock_shift = v & u8(0xF0)
		a.ch4.lfsr_width = ((v >> 3) & u8(0x01)) != 0
		a.ch4.divisor_code = v & u8(0x07)
	case 0xFF_23:
		// NR44 control/high
		a.ch4.length.enabled = ((v >> 6) & u8(0x01)) != 0
		triggered := ((v >> 7) & u8(0x01)) != 0

		if triggered {
			restart_ch4(a, triggered)
		}

	// global control registers
	case 0xFF_24:
		// NR50 master volume left & right
		a.master_vol_left = (v >> 4) & u8(0x07)
		a.master_vol_right = v & u8(0x07)
	case 0xFF_25:
		// NR51 sound panning left & right
		a.panning_left = (v >> 4) & u8(0x0F)
		a.panning_right = v & u8(0x0F)
	case 0xFF_26:
		// NR52 master power for apu; bits 0-3 for read-only ch1-4 active status flags
		a.enabled = ((v >> 7) & u8(0x01)) != 0
		if !a.enabled {
			reset_apu(a)
		}

	case 0xFF_30 ..= 0xFF_3F:
		// wave RAM write
		a.wave[addr - u16(0xFF_30)] = v

	case:
		panic("apu register address out of range")
	}
}

/*
	Restart Channel 1 on trigger NX14 bit-7
*/
restart_ch1 :: proc(a: ^Apu, triggered: bool) {
	ch := &a.ch1
	if !triggered do return

	ch.enabled = true

	// 1. Disable channel is DAC is disabled
	if (ch.envelope.initial_vol == 0) && !ch.envelope.add_mode {
		ch.enabled = false
	}

	// 2. Reset length counter if 0
	ch.length.counter = 64 if ch.length.counter == 0 else ch.length.counter
	// 3. Reset the channel's frequency counter; do this via the T-Cycle counter instead of directly corrupts the channel's tuned pitch!
	ch.timer = (2048 - ch.frequency) * 4

	// 4. Reload volume with initial_vol
	ch.envelope.volume = ch.envelope.initial_vol
	ch.envelope.timer = 8 if ch.envelope.period == 0 else ch.envelope.period

	// 5. Sweep Shadow Register; since NR13 and NR14 is loaded properly in frequency, no need for masking again
	ch.sweep.shadow_freq = ch.frequency
	// 6. Sweep Timer; pace == period for sweep
	ch.sweep.timer = 8 if ch.sweep.pace == 0 else ch.sweep.pace
	// 7. Sweep Enabled Flag
	ch.sweep.enabled = (ch.sweep.pace > 0) || (ch.sweep.individual_step > 0)

	// 8. Immediate Sweep Overflow Check
	if ch.sweep.individual_step > 0 {
		shift_val := ch.sweep.shadow_freq >> ch.sweep.individual_step
		freq_new :=
			ch.sweep.shadow_freq - shift_val if ch.sweep.direction else ch.sweep.shadow_freq + shift_val
		if freq_new > 2047 {
			// overflow; disable ch
			ch.enabled = false
		}
	}
}


/*
	Restart Channel 2 on trigger NX24 bit-7
*/
restart_ch2 :: proc(a: ^Apu, triggered: bool) {
	ch := &a.ch2
	if !triggered do return

	ch.enabled = true

	// 1
	if (ch.envelope.initial_vol == 0) && !ch.envelope.add_mode {
		ch.enabled = false
	}
	// 2
	ch.length.counter = 64 if ch.length.counter == 0 else ch.length.counter
	// 3
	ch.timer = (2048 - ch.frequency) * 4
	// 4
	ch.envelope.volume = ch.envelope.initial_vol
	ch.envelope.timer = 8 if ch.envelope.period == 0 else ch.envelope.period

}


/*
	Restart Channel 3 on trigger NX34 bit-7
*/
restart_ch3 :: proc(a: ^Apu, triggered: bool) {
	ch := &a.ch3
	if !triggered do return

	ch.enabled = true

	if !ch.dac_enabled {
		ch.enabled = false
	}

	ch.length.counter = 256 if ch.length.counter == 0 else ch.length.counter
	ch.timer = (2048 - ch.frequency) * 2
	ch.sample_index = 0
}


/*
	Restart Channel 2 on trigger NX44 bit-7
*/
restart_ch4 :: proc(a: ^Apu, triggered: bool) {
	ch := &a.ch4
	if !triggered do return

	ch.enabled = true
	if (ch.envelope.initial_vol == 0) && !ch.envelope.add_mode {
		ch.enabled = false
	}

	ch.length.counter = 64 if ch.length.counter == 0 else ch.length.counter
	ch.timer = get_noise_timer_period(a, ch.clock_shift, ch.divisor_code)

	ch.envelope.volume = ch.envelope.initial_vol
	ch.envelope.timer = 8 if ch.envelope.period == 0 else ch.envelope.period

	// Reset 15-bit LFSR to all 1s
	ch.lfsr = 0x7FFF
}


/*
	Reads APU registers and wave rom data
*/

read_apu :: proc(a: ^Apu, addr: u16) -> u8 {
	if !a.enabled && addr < u16(0xFF_26) {
		return u8(0xFF)
	}

	switch addr {

	// ch1
	case 0xFF_10:
		// NR10
		return a.regs[u8(0x00)] | u8(0x80)
	case 0xFF_11:
		// NR11
		return a.regs[u8(0x01)] | u8(0x3F)
	case 0xFF_12:
		// NR12
		return a.regs[u8(0x02)]
	case 0xFF_13:
		// NR13; write-only
		return u8(0xFF)
	case 0xFF_14:
		return a.regs[u8(0x04)] | u8(0xBF)

	// ch2
	case 0xFF_16:
		// NR 21
		return a.regs[u8(0x06)] | u8(0x3F)
	case 0xFF_17:
		// NR 22
		return a.regs[u8(0x07)]
	case 0xFF_18:
		// NR23; write-only
		return u8(0xFF)
	case 0xFF_19:
		// NR24
		return a.regs[u8(0x09)] | u8(0xBF)

	// ch3
	case 0xFF_1A:
		// NR30
		return a.regs[0x0A] | u8(0x7F)
	case 0xFF_1B:
		// NR31; write-only
		return u8(0xFF)
	case 0xFF_1C:
		// NR32
		return a.regs[u8(0x0C)] | u8(0x9F)
	case 0xFF_1D:
		// NR33; write-only
		return u8(0xFF)
	case 0xFF_1E:
		// NR34
		return a.regs[u8(0x0E)] | 0xBF

	// ch4
	case 0xFF_20:
		// NR41; write-only
		return u8(0xFF)
	case 0xFF_21:
		// NR42
		return a.regs[u8(0x11)]
	case 0xFF_22:
		// NR43
		return a.regs[u8(0x12)]
	case 0xFF_23:
		// NR44
		return a.regs[0x13] | u8(0xBF)

	// global
	case 0xFF_24:
		// N450
		return a.regs[u8(0x14)]
	case 0xFF_25:
		// NR51
		return a.regs[u8(0x15)]
	case 0xFF_26:
		// NR52
		res := u8(0x70) // bits 4-6 always high (1)
		if a.enabled do res |= (1 << 7)
		if a.ch4.enabled do res |= (1 << 3)
		if a.ch3.enabled do res |= (1 << 2)
		if a.ch2.enabled do res |= (1 << 1)
		if a.ch1.enabled do res |= (1 << 0)
		return res
	case 0xFF_30 ..= 0xFF_3F:
		return a.wave[addr - u16(0xFF_30)]

	case:
		return u8(0xFF)

	}
}

/*
	Runs on every loop cycle or to complete sync
*/
step_apu :: proc(a: ^Apu, delta_t: u32 = u32(0)) {
	// Step 1 (Clock Hardware)

	// 1.1 Step channel frequencies

	// 1.2 Frame Sequencer Updates
	a.frame_seq_timer += delta_t

	// step the 8-stage sequencer every 8192 T-Cycles
	// it runs the clocking steps at discrete speeds (Hz)
	for a.frame_seq_timer >= 8192 {
		a.frame_seq_timer -= 8192
		a.frame_seq_step = (a.frame_seq_step + 1) & u8(0x07)

		switch a.frame_seq_step {
		case 1, 3, 5:
		// Idle; no steps
		case 0:
			clock_length_counters(a)
		case 2:
			clock_length_counters(a)
			clock_ch1_sweep(a)
		case 4:
			clock_length_counters(a)
		case 6:
			clock_length_counters(a)
			clock_ch1_sweep(a)
		case 7:
			clock_volume_envelopes(a)
		}
	}

	// Step 2 (Sample DACs)
	a_outs: [4]f32 // the 4 analog output bytes per channel [-1.0, +1.0]

	// 2.1 ch1
	ch_enabled := a.ch1.enabled
	dac_enabled := (a.ch1.envelope.initial_vol > 0) || a.ch1.envelope.add_mode
	duty_bit_high := is_duty_bit_high(a.ch1.duty_step, a.ch1.duty_pattern)
	a_outs[0] = sample_dac_pulse_ch(ch_enabled, dac_enabled, duty_bit_high, a.ch1.envelope.volume)

	// 2.2 ch2
	ch_enabled = a.ch2.enabled
	dac_enabled = (a.ch2.envelope.initial_vol > 0) || a.ch2.envelope.add_mode
	duty_bit_high = is_duty_bit_high(a.ch2.duty_step, a.ch2.duty_pattern)
	a_outs[1] = sample_dac_pulse_ch(ch_enabled, dac_enabled, duty_bit_high, a.ch2.envelope.volume)

	// 2.3 ch3
	ch_enabled = a.ch3.enabled
	dac_enabled = a.ch3.dac_enabled
	a_outs[2] = sample_dac_wave_ch(
		ch_enabled,
		dac_enabled,
		&a.wave,
		a.ch3.sample_index,
		a.ch3.volume_code,
	)

	// 2.4 ch4
	ch_enabled = a.ch4.enabled
	dac_enabled = (a.ch4.envelope.initial_vol > 0) || a.ch4.envelope.add_mode
	a_outs[3] = sample_dac_noise_ch(ch_enabled, dac_enabled, a.ch4.lfsr, a.ch4.envelope.volume)


	// Step 3 (Mix & Filter)
	out_l, out_r := stereo_panning_hpf(a, &a_outs)

	// Step 4 (Downsample & Buffer)
	a.sample_accumulator += f32(delta_t)
	if a.sample_accumulator >= CYCLES_PER_SAMPLE {
		a.sample_accumulator -= CYCLES_PER_SAMPLE

		final_l := clamp(out_l, -1.0, 1.0)
		final_r := clamp(out_r, -1.0, 1.0)

		queue.push_back(&a.buff.b, final_l)
		queue.push_back(&a.buff.b, final_r)
	}
}

step_pulse_channel :: proc(ch: ^Channel, delta_t: u32) {
	remaining := delta_t
	timer: u32
	freq: u64
	duty_step: u8

	switch typeid_of(type_of(ch^)) {
	case typeid_of(Channel1):
		timer = u32((cast(^Channel1)ch).timer)
		freq = u64((cast(^Channel1)ch).frequency)
		duty_step = u8((cast(^Channel1)ch).duty_step)

	case typeid_of(Channel2):
		timer = u32((cast(^Channel2)ch).timer)
		freq = u64((cast(^Channel2)ch).frequency)
		duty_step = u8((cast(^Channel2)ch).duty_step)

	case:
		panic("unknown channel type")
	}

	// Guard: Frequency 2048 produces a period of 0 T-cycles.
	// Prevent division-by-zero or zero-length timer infinite loops.
	period := u32(2048 - freq) * 4
	if period == 0 do return

	if timer == 0 {
		timer = period
	}

	for remaining >= timer {
		remaining -= timer
		timer = period
		duty_step = (duty_step + 1) & 7
	}

	// Deduct remaining ticks from timer
	timer -= remaining

	switch typeid_of(type_of(ch^)) {
	case typeid_of(Channel1):
		(cast(^Channel1)ch).timer = u16(timer)
		(cast(^Channel1)ch).duty_step = duty_step

	case typeid_of(Channel2):
		(cast(^Channel2)ch).timer = u16(timer)
		(cast(^Channel2)ch).duty_step = duty_step

	case:
		panic("unknown channel type")
	}

}

step_wave_channel :: proc(ch: ^Channel3, delta_t: u32) {
	remaining := delta_t
	freq := ch.frequency
	period := (2048 - freq) * 2
	if period == 0 do return

	timer := u32(ch.timer) if ch.timer > 0 else u32(period)

	for remaining >= timer {
		remaining -= timer
		timer = u32(period)
		ch.sample_index = (ch.sample_index + 1) & 31 // same as % 32
	}

	timer -= remaining
	ch.timer = u16(timer)

}

step_noise_channel :: proc(a: ^Apu, ch: ^Channel4, delta_t: u32) {
	// If s >= 14, the clock is suppressed and the timer does not tick
	if ch.clock_shift >= 14 do return

	period := a.DivisorCodeMap[DivisorCode(ch.divisor_code)] << ch.clock_shift
	if period == 0 do return

	remaining := delta_t
	timer := u32(ch.timer)
	if timer == 0 do timer = u32(period)

	for remaining >= timer {
		remaining -= timer
		timer = u32(period)

		// step LFSR
		feedback := (ch.lfsr & 1) ~ ((ch.lfsr >> 1) & 1)
		ch.lfsr = ch.lfsr >> 1
		ch.lfsr = (ch.lfsr & ~u16(1 << 14)) | (feedback << 14)
		ch.lfsr = (ch.lfsr & ~(u16(1) << 6)) | (feedback << 6)
	}

	timer -= remaining
	ch.timer = u16(timer)
}

step_channels_frequency :: proc(a: ^Apu, delta_t: u32) {
	if a.ch1.enabled do step_pulse_channel(cast(^Channel)&a.ch1, delta_t)
	if a.ch2.enabled do step_pulse_channel(cast(^Channel)&a.ch2, delta_t)
	if a.ch3.enabled do step_wave_channel(&a.ch3, delta_t)
	if a.ch4.enabled do step_noise_channel(a, &a.ch4, delta_t)
}

clock_length_counters :: proc(a: ^Apu) {
	if a.ch1.length.enabled && a.ch1.length.counter > 0 {
		a.ch1.length.counter -= 1
		if a.ch1.length.counter == 0 {
			a.ch1.enabled = false
		}
	}

	if a.ch2.length.enabled && a.ch2.length.counter > 0 {
		a.ch2.length.counter -= 1
		if a.ch2.length.counter == 0 {
			a.ch2.enabled = false
		}
	}

	if a.ch3.length.enabled && a.ch3.length.counter > 0 {
		a.ch3.length.counter -= 1
		if a.ch3.length.counter == 0 {
			a.ch3.length.enabled = false
		}
	}

	if a.ch4.length.enabled && a.ch4.length.counter > 0 {
		a.ch4.length.counter -= 1
		if a.ch4.length.counter == 0 {
			a.ch4.length.enabled = false
		}
	}
}

clock_ch1_sweep :: proc(a: ^Apu) {
	ch := &a.ch1

	// 1. Decrement sweep timer
	if ch.sweep.timer > 0 {
		ch.sweep.timer -= 1
	}

	// 2. Process expiry
	if ch.sweep.timer == 0 {
		// reload timer
		ch.sweep.timer = 8 if ch.sweep.pace == 0 else ch.sweep.pace

		// 3. Process sweep step
		if ch.sweep.enabled && ch.sweep.pace > 0 {
			freq_new := calc_sweep_frequency(a)

			// check for 1st overflow
			if freq_new > 2047 {
				ch.enabled = false
			} else if ch.sweep.individual_step > 0 {
				ch.sweep.shadow_freq = freq_new
				ch.frequency = freq_new

				// check for 2nd overflow
				if calc_sweep_frequency(a) > 2047 {
					// disable channel
					ch.enabled = false
				}
			}
		}
	}

}

clock_volume_envelopes :: proc(a: ^Apu) {
	// ch1
	ch1_pace := a.ch1.envelope.period
	if ch1_pace == 0 do return // envelope disabled

	if a.ch1.envelope.timer > 0 {
		a.ch1.envelope.timer -= 1
	}

	if a.ch1.envelope.timer == 0 {
		a.ch1.envelope.timer = ch1_pace // reload
		if a.ch1.envelope.add_mode {
			// increase volume
			if a.ch1.envelope.volume < 15 {
				a.ch1.envelope.volume += 1
			}
		} else {
			if a.ch1.envelope.volume > 0 {
				a.ch1.envelope.volume -= 1
			}
		}
	}

	// ch2
	ch2_pace := a.ch1.envelope.period
	if ch2_pace == 0 do return // envelope disabled

	if a.ch2.envelope.timer > 0 {
		a.ch2.envelope.timer -= 1
	}

	if a.ch2.envelope.timer == 0 {
		a.ch2.envelope.timer = ch2_pace // reload
		if a.ch2.envelope.add_mode {
			// increase volume
			if a.ch2.envelope.volume < 15 {
				a.ch2.envelope.volume += 1
			}
		} else {
			if a.ch2.envelope.volume > 0 {
				a.ch2.envelope.volume -= 1
			}
		}
	}

	// ch4
	ch4_pace := a.ch4.envelope.period
	if ch4_pace == 0 do return // envelope disabled

	if a.ch4.envelope.timer > 0 {
		a.ch4.envelope.timer -= 1
	}

	if a.ch4.envelope.timer == 0 {
		a.ch4.envelope.timer = ch4_pace // reload
		if a.ch4.envelope.add_mode {
			// increase volume
			if a.ch4.envelope.volume < 15 {
				a.ch4.envelope.volume += 1
			}
		} else {
			if a.ch4.envelope.volume > 0 {
				a.ch4.envelope.volume -= 1
			}
		}
	}
}

calc_sweep_frequency :: proc(a: ^Apu) -> u16 {
	delta := a.ch1.sweep.shadow_freq >> a.ch1.sweep.individual_step
	if a.ch1.sweep.direction {
		if delta > a.ch1.sweep.shadow_freq do return 0 // Guard against u16 underflow
		return a.ch1.sweep.shadow_freq - delta
	} else {
		return a.ch1.sweep.shadow_freq + delta
	}
}

stereo_panning_hpf :: proc(a: ^Apu, a_outs: ^[4]f32) -> (f32, f32) {
	left := f32(0)
	right := f32(0)

	panning := (a.panning_left << 4) | a.panning_right
	for i in 0 ..= 3 {
		if (panning & (1 << u8(i + 4))) != 0 {
			left += a_outs[i]
		}
		if (panning & (1 << u8(i))) != 0 {
			right += a_outs[i]
		}
	}

	left_mixed := left * ((f32(a.master_vol_left) + 1.0) / f32(8.0))
	right_mixed := right * ((f32(a.master_vol_right) + 1.0) / f32(8.0))

	// HPF (DC Offset Removal)
	out_l := left_mixed - a.capacitor_l
	a.capacitor_l = left_mixed - (out_l * ALPHA)

	out_r := right_mixed - a.capacitor_r
	a.capacitor_r = right_mixed - (out_r * ALPHA)

	if a.enabled {
		out_l = 0
		out_r = 0
	}

	return out_l, out_r
}

sample_dac_pulse_ch :: proc(
	ch_enabled: bool,
	dac_enabled: bool,
	duty_bit_high: bool,
	envelope_volume: u8,
) -> f32 {
	if !ch_enabled || !dac_enabled {
		return f32(0)
	}
	digital_in := f32(envelope_volume) if duty_bit_high else f32(0)
	return (digital_in / 7.5) - 1.0 // [-1.0, 1.0] normalized
}

sample_dac_wave_ch :: proc(
	ch_enabled: bool,
	dac_enabled: bool,
	wav_ram: ^[0x10]u8,
	sample_index: u8,
	volume_code: u8,
) -> f32 {
	if !ch_enabled || !dac_enabled {
		return f32(0)
	}

	// Map 0-31 nibble index to 0-15 byte index
	sample_byte := wav_ram[sample_index >> 1] // index > wave_ram size so halve it
	sample := (sample_byte >> 4) if (sample_index & 1) == 0 else (sample_byte & 0x0F)

	switch volume_code {
	case 0:
		sample = 0 // Mute
	case 1:
	// ignore
	case 2:
		sample = sample >> 1
	case 3:
		sample = sample >> 2
	case:
		sample = 0
	}

	return (f32(sample) / 7.5) - 1.0
}

sample_dac_noise_ch :: proc(
	ch_enabled: bool,
	dac_enabled: bool,
	lsfr: u16,
	envelope_volume: u8,
) -> f32 {
	if !ch_enabled || !dac_enabled {
		return f32(0)
	}

	is_active := (lsfr & 1) == 0 // 0 = High, 1 = Low (inverted)
	digital_in := f32(envelope_volume) if is_active else f32(0)
	return (digital_in / 7.5) - 1.0
}

is_duty_bit_high :: proc(duty_step: u8, duty_pattern: u8) -> bool {
	return (duty_step | duty_pattern) == duty_pattern
}

get_noise_timer_period :: proc(a: ^Apu, clock_shift: u8, divisor_code: u8) -> u16 {
	// 1. Look up base divisor value
	base_divisor := a.DivisorCodeMap[DivisorCode(divisor_code)]

	// 2. Shift left by clock shift s (bits 4-7 of NR43)
	return u16(base_divisor) << clock_shift
}
