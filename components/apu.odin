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

Apu :: struct {
	enabled:   bool, // master flag to disable and enable APU; when disabled, reset all "registers"
	regs:      [0x16]u8, // APU channel/mixer registers; 22bytes
	wave:      [0x10]u8, // wave form registers; 16bytes
	container: ^Sys.Container,
}

init_apu :: proc(cont: ^Sys.Container) -> ^Apu {
	a, err := new(Apu)
	if err != nil {
		panic("apu init failed")
	}

	a.container = cont
	cont.apu = a

	return a
}

deinit_apu :: proc(a: ^Apu) {
	free(a)
}
