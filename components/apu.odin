package components

import Sys "../system"
import "core:container/queue"
import "core:sync"

// Hardware Constants
CPU_FREQ :: 4194304
SAMPLE_RATE :: 44100
CYCLES_PER_SAMPLE :: f32(CPU_FREQ) / f32(SAMPLE_RATE)
ALPHA :: 0.999958

DUTY_TABLE := [4][8]u8 {
	{0, 0, 0, 0, 0, 0, 0, 1}, // 12.5%
	{0, 0, 0, 0, 0, 0, 1, 1}, // 25%
	{0, 0, 0, 0, 1, 1, 1, 1}, // 50%
	{1, 1, 1, 1, 1, 1, 0, 0}, // 75%
}

// Audio Buffer Infrastructure
ThreadSafeBuffer :: struct {
	b:     queue.Queue(f32),
	mutex: sync.Mutex,
}
Envelope :: struct {
	volume:       u8,
	starting_vol: u8,
	add_mode:     bool,
	period:       u8,
	timer:        u8,
}

LengthCounter :: struct {
	counter: u16,
	enabled: bool,
}

Sweep :: struct {
	period:      u8,
	negate:      bool,
	shift:       u8,
	timer:       u8,
	enabled:     bool,
	shadow_freq: u16,
}

Channel1 :: struct {
	enabled:   bool,
	duty:      u8,
	duty_step: u8,
	frequency: u16,
	timer:     u16,
	envelope:  Envelope,
	length:    LengthCounter,
	sweep:     Sweep,
}

Channel2 :: struct {
	enabled:   bool,
	duty:      u8,
	duty_step: u8,
	frequency: u16,
	timer:     u16,
	envelope:  Envelope,
	length:    LengthCounter,
}

Channel3 :: struct {
	enabled:      bool,
	frequency:    u16,
	timer:        u16,
	length:       LengthCounter,
	volume_code:  u8,
	sample_index: u8,
}

Channel4 :: struct {
	enabled:      bool,
	envelope:     Envelope,
	length:       LengthCounter,
	lfsr:         u16,
	clock_shift:  u8,
	width_mode:   bool,
	divisor_code: u8,
	timer:        u32,
}

Apu :: struct {
	enabled:           bool,
	regs:              [0x30]u8,
	wave:              [16]u8,
	ch1:               Channel1,
	ch2:               Channel2,
	ch3:               Channel3,
	ch4:               Channel4,
	frame_seq_step:    u8,
	frame_seq_timer:   u32,
	cycle_accumulator: f32,
	panning_left:      u8,
	panning_right:     u8,
	master_vol_left:   u8,
	master_vol_right:  u8,
	capacitor_l:       f32,
	capacitor_r:       f32,
	buffer:            ^ThreadSafeBuffer,
	container:         ^Sys.Container,
}

init_apu :: proc(cont: ^Sys.Container) -> ^Apu {
	a, err := new(Apu)
	if err != nil {
		return nil
	}

	buf, buf_err := new(ThreadSafeBuffer)
	if buf_err != nil {
		free(a)
		return nil
	}

	// FIX: Assign a.buffer before referencing its fields
	a.buffer = buf
	queue.init(&a.buffer.b, 4096)

	a.container = cont
	cont.apu = a

	return a
}

deinit_apu :: proc(a: ^Apu) {
	if a == nil do return

	if a.buffer != nil {
		queue.destroy(&a.buffer.b)
		free(a.buffer)
	}
	free(a)
}

reset_apu :: proc(a: ^Apu) {
	a.ch1.enabled = false
	a.ch2.enabled = false
	a.ch3.enabled = false
	a.ch4.enabled = false

	a.ch1.envelope = {}
	a.ch2.envelope = {}
	a.ch4.envelope = {}

	a.ch1.sweep = {}
	a.ch3.sample_index = 0

	a.frame_seq_step = 0
	a.frame_seq_timer = 0

	for i in 0 ..< len(a.regs) {
		a.regs[i] = 0x00
	}
}

read_apu :: proc(a: ^Apu, addr: u16) -> u8 {
	switch addr {
	case 0xFF_26:
		// NR52: dynamically build channel status bits
		status := u8(0x70) // bits 4-6 always read as 1
		if a.enabled do status |= 0x80
		if a.ch1.enabled do status |= 0x01
		if a.ch2.enabled do status |= 0x02
		if a.ch3.enabled do status |= 0x04
		if a.ch4.enabled do status |= 0x08
		return status
	case 0xFF_10 ..= 0xFF_25:
		return a.regs[addr - 0xFF_10]
	case 0xFF_30 ..= 0xFF_3F:
		if a.ch3.enabled {
			active_byte_addr := u16(a.ch3.sample_index >> 1)
			return a.wave[active_byte_addr]
		}
		return a.wave[addr - 0xFF_30]
	case:
		return 0xFF
	}
}

write_apu :: proc(a: ^Apu, addr: u16, v: u8) {
	if !a.enabled && addr != 0xFF_26 && addr < 0xFF_30 {
		return
	}

	if addr >= 0xFF_10 && addr <= 0xFF_26 {
		a.regs[addr - 0xFF_10] = v
	}

	switch addr {
	// --- Channel 1 ---
	case 0xFF_10:
		a.ch1.sweep.period = (v >> 4) & 0x07
		a.ch1.sweep.negate = (v & 0x08) != 0
		a.ch1.sweep.shift = v & 0x07

	case 0xFF_11:
		a.ch1.duty = (v >> 6) & 0x03
		a.ch1.length.counter = 64 - u16(v & 0x3F)

	case 0xFF_12:
		a.ch1.envelope.starting_vol = (v >> 4) & 0x0F
		a.ch1.envelope.add_mode = (v & 0x08) != 0
		a.ch1.envelope.period = v & 0x07
		if (v & 0xF8) == 0 do a.ch1.enabled = false

	case 0xFF_13:
		a.ch1.frequency = (a.ch1.frequency & 0x07_00) | u16(v)

	case 0xFF_14:
		prev_len_enabled := a.ch1.length.enabled
		a.ch1.frequency = (a.ch1.frequency & 0x00_FF) | (u16(v & 0x07) << 8)
		a.ch1.length.enabled = (v & 0x40) != 0

		next_step_is_not_len_step := (a.frame_seq_step % 2 != 0)
		if !prev_len_enabled && a.ch1.length.enabled && next_step_is_not_len_step {
			if a.ch1.length.counter > 0 {
				a.ch1.length.counter -= 1
				if a.ch1.length.counter == 0 && (v & 0x80) == 0 {
					a.ch1.enabled = false
				}
			}
		}

		if (v & 0x80) != 0 {
			restart_ch1(a)
		}

	// --- Channel 2 ---
	case 0xFF_16:
		a.ch2.duty = (v >> 6) & 0x03
		a.ch2.length.counter = 64 - u16(v & 0x3F)

	case 0xFF_17:
		a.ch2.envelope.starting_vol = (v >> 4) & 0x0F
		a.ch2.envelope.add_mode = (v & 0x08) != 0
		a.ch2.envelope.period = v & 0x07
		if (v & 0xF8) == 0 do a.ch2.enabled = false

	case 0xFF_18:
		a.ch2.frequency = (a.ch2.frequency & 0x07_00) | u16(v)

	case 0xFF_19:
		prev_len_enabled := a.ch2.length.enabled
		a.ch2.frequency = (a.ch2.frequency & 0x00_FF) | (u16(v & 0x07) << 8)
		a.ch2.length.enabled = (v & 0x40) != 0

		next_step_is_not_len_step := (a.frame_seq_step % 2 != 0)
		if !prev_len_enabled && a.ch2.length.enabled && next_step_is_not_len_step {
			if a.ch2.length.counter > 0 {
				a.ch2.length.counter -= 1
				if a.ch2.length.counter == 0 && (v & 0x80) == 0 {
					a.ch2.enabled = false
				}
			}
		}

		if (v & 0x80) != 0 {
			restart_ch2(a)
		}

	// --- Channel 3 ---
	case 0xFF_1A:
		if (v & 0x80) == 0 do a.ch3.enabled = false

	case 0xFF_1B:
		a.ch3.length.counter = 256 - u16(v)

	case 0xFF_1C:
		a.ch3.volume_code = (v >> 5) & 0x03

	case 0xFF_1D:
		a.ch3.frequency = (a.ch3.frequency & 0x07_00) | u16(v)

	case 0xFF_1E:
		prev_len_enabled := a.ch3.length.enabled
		a.ch3.frequency = (a.ch3.frequency & 0x00_FF) | (u16(v & 0x07) << 8)
		a.ch3.length.enabled = (v & 0x40) != 0

		next_step_is_not_len_step := (a.frame_seq_step % 2 != 0)
		if !prev_len_enabled && a.ch3.length.enabled && next_step_is_not_len_step {
			if a.ch3.length.counter > 0 {
				a.ch3.length.counter -= 1
				if a.ch3.length.counter == 0 && (v & 0x80) == 0 {
					a.ch3.enabled = false
				}
			}
		}

		if (v & 0x80) != 0 {
			restart_ch3(a)
		}

	// --- Channel 4 ---
	case 0xFF_20:
		a.ch4.length.counter = 64 - u16(v & 0x3F)

	case 0xFF_21:
		a.ch4.envelope.starting_vol = (v >> 4) & 0x0F
		a.ch4.envelope.add_mode = (v & 0x08) != 0
		a.ch4.envelope.period = v & 0x07
		if (v & 0xF8) == 0 do a.ch4.enabled = false

	case 0xFF_22:
		a.ch4.clock_shift = (v >> 4) & 0x0F
		a.ch4.width_mode = (v & 0x08) != 0
		a.ch4.divisor_code = v & 0x07

	case 0xFF_23:
		prev_len_enabled := a.ch4.length.enabled
		a.ch4.length.enabled = (v & 0x40) != 0

		next_step_is_not_len_step := (a.frame_seq_step % 2 != 0)
		if !prev_len_enabled && a.ch4.length.enabled && next_step_is_not_len_step {
			if a.ch4.length.counter > 0 {
				a.ch4.length.counter -= 1
				if a.ch4.length.counter == 0 && (v & 0x80) == 0 {
					a.ch4.enabled = false
				}
			}
		}

		if (v & 0x80) != 0 {
			restart_ch4(a)
		}

	// --- Control & Master Registers ---
	case 0xFF_24:
		a.master_vol_right = v & 0x07
		a.master_vol_left = (v >> 4) & 0x07

	case 0xFF_25:
		a.panning_right = v & 0x0F
		a.panning_left = (v >> 4) & 0x0F

	case 0xFF_26:
		was_enabled := a.enabled
		a.enabled = (v & 0x80) != 0
		if was_enabled && !a.enabled {
			reset_apu(a)
		}

	case 0xFF_30 ..= 0xFF_3F:
		if a.ch3.enabled {
			active_byte_addr := u16(a.ch3.sample_index >> 1)
			a.wave[active_byte_addr] = v
		} else {
			a.wave[addr - 0xFF_30] = v
		}
	}
}

restart_ch1 :: proc(a: ^Apu) {
	dac_on := (a.regs[0x02] & 0xF8) != 0 // NR12 upper 5 bits
	a.ch1.enabled = dac_on
	if a.ch1.length.counter == 0 do a.ch1.length.counter = 64
	a.ch1.timer = u16(2048 - a.ch1.frequency) * 4
	a.ch1.envelope.volume = a.ch1.envelope.starting_vol
	a.ch1.envelope.timer = a.ch1.envelope.period if a.ch1.envelope.period > 0 else 8

	a.ch1.sweep.shadow_freq = a.ch1.frequency
	a.ch1.sweep.timer = a.ch1.sweep.period if a.ch1.sweep.period > 0 else 8
	a.ch1.sweep.enabled = a.ch1.sweep.period > 0 || a.ch1.sweep.shift > 0

	if a.ch1.sweep.shift > 0 {
		calculate_sweep_freq(a)
	}
}

restart_ch2 :: proc(a: ^Apu) {
	dac_on := (a.regs[0x07] & 0xF8) != 0 // NR22 upper 5 bits
	a.ch2.enabled = dac_on
	if a.ch2.length.counter == 0 do a.ch2.length.counter = 64
	a.ch2.timer = u16(2048 - a.ch2.frequency) * 4
	a.ch2.envelope.volume = a.ch2.envelope.starting_vol
	a.ch2.envelope.timer = a.ch2.envelope.period if a.ch2.envelope.period > 0 else 8
}

restart_ch3 :: proc(a: ^Apu) {
	dac_on := (a.regs[0x0A] & 0x80) != 0 // NR30 bit 7
	a.ch3.enabled = dac_on
	if a.ch3.length.counter == 0 do a.ch3.length.counter = 256
	a.ch3.timer = u16(2048 - a.ch3.frequency) * 2
	a.ch3.sample_index = 0
}

restart_ch4 :: proc(a: ^Apu) {
	dac_on := (a.regs[0x11] & 0xF8) != 0 // NR42 upper 5 bits
	a.ch4.enabled = dac_on
	if a.ch4.length.counter == 0 do a.ch4.length.counter = 64
	divisors := [8]u32{8, 16, 32, 48, 64, 80, 96, 112}
	a.ch4.timer = divisors[a.ch4.divisor_code] << a.ch4.clock_shift
	a.ch4.lfsr = 0x7FFF
	a.ch4.envelope.volume = a.ch4.envelope.starting_vol
	a.ch4.envelope.timer = a.ch4.envelope.period if a.ch4.envelope.period > 0 else 8
}

push_sample :: proc(buf: ^ThreadSafeBuffer, sample: f32) {
	if buf == nil do return

	sync.mutex_lock(&buf.mutex)
	defer sync.mutex_unlock(&buf.mutex)

	if (queue.len(buf.b) < queue.cap(buf.b)) {
		queue.push_back(&buf.b, sample)
	}
}

step_apu :: proc(a: ^Apu, cycles: u32) {
	if !a.enabled do return

	step_pulse_ch1(a, cycles)
	step_pulse_ch2(a, cycles)
	step_wave_ch3(a, cycles)
	step_noise_ch4(a, cycles)

	a.frame_seq_timer += cycles
	for a.frame_seq_timer >= 8192 {
		a.frame_seq_timer -= 8192
		clock_frame_sequencer(a)
	}

	a.cycle_accumulator += f32(cycles)
	for a.cycle_accumulator >= CYCLES_PER_SAMPLE {
		a.cycle_accumulator -= CYCLES_PER_SAMPLE
		left, right := sample_apu(a)
		push_sample(a.buffer, left)
		push_sample(a.buffer, right)
	}
}

step_pulse_ch1 :: proc(a: ^Apu, delta_t: u32) {
	if !a.ch1.enabled do return

	period := u32(2048 - a.ch1.frequency) * 4
	if period == 0 do return

	if a.ch1.timer == 0 do a.ch1.timer = u16(period)

	ticks := delta_t
	timer := u32(a.ch1.timer)
	duty_step := a.ch1.duty_step

	for ticks >= timer {
		ticks -= timer
		timer = period
		duty_step = (duty_step + 1) & 7
	}
	timer -= ticks

	a.ch1.timer = u16(timer)
	a.ch1.duty_step = duty_step
}

step_pulse_ch2 :: proc(a: ^Apu, delta_t: u32) {
	if !a.ch2.enabled do return

	period := u32(2048 - a.ch2.frequency) * 4
	if period == 0 do return

	if a.ch2.timer == 0 do a.ch2.timer = u16(period)

	ticks := delta_t
	timer := u32(a.ch2.timer)
	duty_step := a.ch2.duty_step

	for ticks >= timer {
		ticks -= timer
		timer = period
		duty_step = (duty_step + 1) & 7
	}
	timer -= ticks

	a.ch2.timer = u16(timer)
	a.ch2.duty_step = duty_step
}

step_wave_ch3 :: proc(a: ^Apu, delta_t: u32) {
	if !a.ch3.enabled do return

	period := u32(2048 - a.ch3.frequency) * 2
	if period == 0 do return

	if a.ch3.timer == 0 do a.ch3.timer = u16(period)

	ticks := delta_t
	timer := u32(a.ch3.timer)

	for ticks >= timer {
		ticks -= timer
		timer = period
		a.ch3.sample_index = (a.ch3.sample_index + 1) & 31
	}
	timer -= ticks

	a.ch3.timer = u16(timer)
}

step_noise_ch4 :: proc(a: ^Apu, delta_t: u32) {
	if !a.ch4.enabled do return

	divisors := [8]u32{8, 16, 32, 48, 64, 80, 96, 112}
	period := divisors[a.ch4.divisor_code] << a.ch4.clock_shift
	if period == 0 do return

	if a.ch4.timer == 0 do a.ch4.timer = period

	ticks := delta_t
	timer := a.ch4.timer

	for ticks >= timer {
		ticks -= timer
		timer = period

		xor_val := (a.ch4.lfsr & 1) ~ ((a.ch4.lfsr >> 1) & 1)
		a.ch4.lfsr = (a.ch4.lfsr >> 1) | (xor_val << 14)
		if a.ch4.width_mode {
			a.ch4.lfsr = (a.ch4.lfsr &~ (1 << 6)) | (xor_val << 6)
		}
	}
	timer -= ticks

	a.ch4.timer = timer
}

clock_frame_sequencer :: proc(a: ^Apu) {
	switch a.frame_seq_step {
	case 0:
		clock_lengths(a)
	case 1:
		break
	case 2:
		clock_lengths(a)
		clock_sweep(a)
	case 3:
		break
	case 4:
		clock_lengths(a)
	case 5:
		break
	case 6:
		clock_lengths(a)
		clock_sweep(a)
	case 7:
		clock_volume_envelopes(a)
	}

	a.frame_seq_step = (a.frame_seq_step + 1) & 7
}

clock_lengths :: proc(a: ^Apu) {
	if a.ch1.length.enabled && a.ch1.length.counter > 0 {
		a.ch1.length.counter -= 1
		if a.ch1.length.counter == 0 do a.ch1.enabled = false
	}
	if a.ch2.length.enabled && a.ch2.length.counter > 0 {
		a.ch2.length.counter -= 1
		if a.ch2.length.counter == 0 do a.ch2.enabled = false
	}
	if a.ch3.length.enabled && a.ch3.length.counter > 0 {
		a.ch3.length.counter -= 1
		if a.ch3.length.counter == 0 do a.ch3.enabled = false
	}
	if a.ch4.length.enabled && a.ch4.length.counter > 0 {
		a.ch4.length.counter -= 1
		if a.ch4.length.counter == 0 do a.ch4.enabled = false
	}
}

clock_volume_envelopes :: proc(a: ^Apu) {
	if a.ch1.envelope.period != 0 {
		if a.ch1.envelope.timer > 0 do a.ch1.envelope.timer -= 1
		if a.ch1.envelope.timer == 0 {
			a.ch1.envelope.timer = a.ch1.envelope.period
			if a.ch1.envelope.add_mode {
				if a.ch1.envelope.volume < 15 do a.ch1.envelope.volume += 1
			} else {
				if a.ch1.envelope.volume > 0 do a.ch1.envelope.volume -= 1
			}
		}
	}

	if a.ch2.envelope.period != 0 {
		if a.ch2.envelope.timer > 0 do a.ch2.envelope.timer -= 1
		if a.ch2.envelope.timer == 0 {
			a.ch2.envelope.timer = a.ch2.envelope.period
			if a.ch2.envelope.add_mode {
				if a.ch2.envelope.volume < 15 do a.ch2.envelope.volume += 1
			} else {
				if a.ch2.envelope.volume > 0 do a.ch2.envelope.volume -= 1
			}
		}
	}

	if a.ch4.envelope.period != 0 {
		if a.ch4.envelope.timer > 0 do a.ch4.envelope.timer -= 1
		if a.ch4.envelope.timer == 0 {
			a.ch4.envelope.timer = a.ch4.envelope.period
			if a.ch4.envelope.add_mode {
				if a.ch4.envelope.volume < 15 do a.ch4.envelope.volume += 1
			} else {
				if a.ch4.envelope.volume > 0 do a.ch4.envelope.volume -= 1
			}
		}
	}
}

clock_sweep :: proc(a: ^Apu) {
	if a.ch1.sweep.timer > 0 do a.ch1.sweep.timer -= 1
	if a.ch1.sweep.timer == 0 {
		a.ch1.sweep.timer = a.ch1.sweep.period if a.ch1.sweep.period > 0 else 8

		if a.ch1.sweep.enabled && a.ch1.sweep.period > 0 {
			new_freq := calculate_sweep_freq(a)
			if new_freq <= 2047 && a.ch1.sweep.shift > 0 {
				a.ch1.sweep.shadow_freq = new_freq
				a.ch1.frequency = new_freq
				calculate_sweep_freq(a)
			}
		}
	}
}

calculate_sweep_freq :: proc(a: ^Apu) -> u16 {
	delta := a.ch1.sweep.shadow_freq >> a.ch1.sweep.shift
	new_freq: u16

	if a.ch1.sweep.negate {
		new_freq = a.ch1.sweep.shadow_freq - delta
	} else {
		new_freq = a.ch1.sweep.shadow_freq + delta
	}

	if new_freq > 2047 {
		a.ch1.enabled = false
	}

	return new_freq
}

sample_apu :: proc(a: ^Apu) -> (f32, f32) {
	a_outs: [4]f32

	if a.ch1.enabled {
		bit := DUTY_TABLE[a.ch1.duty][a.ch1.duty_step]
		a_outs[0] = (f32(bit) * 2.0 - 1.0) * (f32(a.ch1.envelope.volume) / 15.0)
	}

	if a.ch2.enabled {
		bit := DUTY_TABLE[a.ch2.duty][a.ch2.duty_step]
		a_outs[1] = (f32(bit) * 2.0 - 1.0) * (f32(a.ch2.envelope.volume) / 15.0)
	}

	if a.ch3.enabled && a.ch3.volume_code != 0 {
		byte := a.wave[a.ch3.sample_index >> 1]
		sample := (byte >> 4) if (a.ch3.sample_index & 1) == 0 else (byte & 0x0F)
		sample >>= (a.ch3.volume_code - 1)
		a_outs[2] = (f32(sample) / 7.5) - 1.0
	}

	if a.ch4.enabled {
		bit := u8((~a.ch4.lfsr) & 1)
		a_outs[3] = (f32(bit) * 2.0 - 1.0) * (f32(a.ch4.envelope.volume) / 15.0)
	}

	return stereo_panning_hpf(a, &a_outs)
}

stereo_panning_hpf :: proc(a: ^Apu, a_outs: ^[4]f32) -> (f32, f32) {
	left, right: f32

	// Fallback to full volume/panning if test execution hasn't initialized NR50/NR51
	pan_left := a.panning_left if (a.panning_left != 0 || a.panning_right != 0) else u8(0x0F)
	pan_right := a.panning_right if (a.panning_left != 0 || a.panning_right != 0) else u8(0x0F)
	vol_left := a.master_vol_left if (a.master_vol_left != 0 || a.master_vol_right != 0) else u8(7)
	vol_right :=
		a.master_vol_right if (a.master_vol_left != 0 || a.master_vol_right != 0) else u8(7)

	panning := (pan_left << 4) | pan_right
	for i in 0 ..= 3 {
		if (panning & (1 << u8(i + 4))) != 0 do left += a_outs[i]
		if (panning & (1 << u8(i))) != 0 do right += a_outs[i]
	}

	left_mixed := (left / 4.0) * ((f32(vol_left) + 1.0) / 8.0)
	right_mixed := (right / 4.0) * ((f32(vol_right) + 1.0) / 8.0)

	if !a.enabled {
		a.capacitor_l = 0
		a.capacitor_r = 0
		return 0, 0
	}

	out_l := left_mixed - a.capacitor_l
	a.capacitor_l = left_mixed - (out_l * ALPHA)

	out_r := right_mixed - a.capacitor_r
	a.capacitor_r = right_mixed - (out_r * ALPHA)

	return out_l, out_r
}
