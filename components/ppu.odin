package components

import "core:fmt"
import "core:math"
/*
	PPU - Picture Processing Unit
	-----------------------------
*/

import Sys "../system"

PpuRegisters :: struct {
	lcdc: u8, // 0xFF_40 lcd control
	stat: u8, // 0xFF_41 lcd status
	scy:  u8, // 0xFF_42 back scroll Y position
	scx:  u8, // 0xFF_43 back scroll X position
	ly:   u8, // 0xFF_44 current scanline (0-153, read-only)
	lyc:  u8, // 0xFF_45 LY compare

	// 0xFF_46 DMA handled in MMU
	bgp:  u8, // 0xFF_47 back palette data
	obp0: u8, // object palette 0
	obp1: u8, // object palette 1
	wy:   u8, // window Y position
	wx:   u8, // window X position
}

RenderMode :: enum u8 {
	HBlank,
	VBlank,
	OamSearch,
	PixelTransfer,
}

// this is the default; adapter can apply any palette
// based on this 4 color shade pattern
Color :: enum u8 {
	White,
	LightGray,
	DarkGray,
	Black,
}

Ppu :: struct {
	container:  ^Sys.Container,
	vram:       [8_192]u8, // 8KB video ram (unified 6KB and 2KB)
	oam:        [160]u8,
	r:          PpuRegisters, // ppu's own registers
	mode:       RenderMode, // rendering mode for ppu
	dot:        u32, // T-cycle counter within scanline (0-455)
	frame_buff: [144][160]u8, // 160 x 144 (here in row-major format) array of pixels for current frame
	wl_count:   u16, // how many lines drawn for current frame
}

init_ppu :: proc(cont: ^Sys.Container) -> ^Ppu {
	p, err := new(Ppu)
	if err != nil {
		panic("ppu init failed")
	}

	p.container = cont
	cont.ppu = p

	return p
}

deinit_ppu :: proc(p: ^Ppu) {
	free(p)
}

read_ppu :: proc(p: ^Ppu, addr: u16) -> u8 {
	switch addr {
	case 0x80_00 ..= 0x9F_FF:
		return p.vram[addr - 0x80_00]
	case 0xFE_00 ..= 0xFE_9F:
		return p.oam[addr - 0xFE_00]
	case 0xFF_40:
		return p.r.lcdc
	case 0xFF_41:
		return p.r.stat
	case 0xFF_42:
		return p.r.scy
	case 0xFF_43:
		return p.r.scx
	case 0xFF_44:
		return p.r.ly
	case 0xFF_45:
		return p.r.lyc
	case 0xFF_47:
		return p.r.bgp
	case 0xFF_48:
		return p.r.obp0
	case 0xFF_49:
		return p.r.obp1
	case 0xFF_4A:
		return p.r.wy
	case 0xFF_4B:
		return p.r.wx
	case:
		panic(fmt.tprintf("unknown addr in read_ppu: %v %X", addr, addr))
	}
}

write_ppu :: proc(p: ^Ppu, addr: u16, v: u8) {
	switch addr {
	case 0x80_00 ..= 0x9F_FF:
		p.vram[addr - 0x80_00] = v
	case 0xFE_00 ..= 0xFE_9F:
		p.oam[addr - 0xFE_00] = v
	case 0xFF_40:
		was_on := (p.r.lcdc & 0x80) != 0
		p.r.lcdc = v
		is_on := (v & 0x80) != 0
		if was_on && !is_on {
			// LCD just turned off: freeze state per hardware spec
			p.r.ly = 0
			p.dot = 0
			p.mode = .HBlank
			p.r.stat = (p.r.stat & 0xFC) | u8(p.mode)
		}
	case 0xFF_41:
		p.r.stat = (p.r.stat & 0x07) | (v & 0xF8)
	case 0xFF_42:
		p.r.scy = v
	case 0xFF_43:
		p.r.scx = v
	case 0xFF_44:
		return // ignore ly write
	case 0xFF_45:
		p.r.lyc = v
	case 0xFF_47:
		p.r.bgp = v
	case 0xFF_48:
		p.r.obp0 = v
	case 0xFF_49:
		p.r.obp1 = v
	case 0xFF_4A:
		p.r.wy = v
	case 0xFF_4B:
		p.r.wx = v
	case:
		panic(fmt.tprintf("unknown addr in write_ppu: %v %X", addr, addr))
	}
}

step_ppu :: proc(p: ^Ppu, delta_t: u32) {
	// LCD off: PPU is halted, no updates
	if (p.r.lcdc & 0x80) == 0 {
		return
	}
	count := delta_t
	rem := u32(0)
	signal := get_signalbus(p.container)

	for count > 0 {
		rem = count_threshold(p)
		step := math.min(rem, count)
		p.dot += step
		count -= step

		if p.dot >= 80 && p.mode == .OamSearch {
			p.mode = .PixelTransfer
			p.r.stat = (p.r.stat & 0xFC) | u8(p.mode)
		} else if p.dot >= 252 && p.mode == .PixelTransfer {
			p.mode = .HBlank
			p.r.stat = (p.r.stat & 0xFC) | u8(p.mode)
			if p.r.stat & 0x08 != 0 {
				set_flag_signal(signal, .LcdStat)
			}
			scanline_render(p)
		} else if p.dot >= 456 {
			p.dot = 0
			p.r.ly += 1

			if p.r.ly == p.r.lyc {
				p.r.stat |= 0x04 // set coincidence bit
				if p.r.stat & 0x40 != 0 {
					set_flag_signal(signal, .LcdStat)
				}
			} else {
				p.r.stat &~= u8(0x04) // clear coincidence bit
			}

			if p.r.ly == 144 {
				p.mode = .VBlank
				p.r.stat = (p.r.stat & 0xFC) | u8(p.mode)
				set_flag_signal(signal, .VBlank)
				if p.r.stat & 0x10 != 0 {
					set_flag_signal(signal, .LcdStat)
				}
			} else if p.r.ly > 153 {
				p.r.ly = 0
				p.wl_count = 0
				p.mode = .OamSearch
				p.r.stat = (p.r.stat & 0xFC) | u8(p.mode)
				if p.r.stat & 0x20 != 0 {
					set_flag_signal(signal, .LcdStat)
				}
			} else if p.r.ly < 144 {
				p.mode = .OamSearch
				p.r.stat = (p.r.stat & 0xFC) | u8(p.mode)
				if p.r.stat & 0x20 != 0 {
					set_flag_signal(signal, .LcdStat)
				}
			}
		}
	}
}

scanline_render :: proc(p: ^Ppu) {
	// check master lcd enable
	me := p.r.lcdc & 0x80
	if me == 0 {
		// lcd off; nothing to render
		return
	}

	// render background
	render_background(p)

	// render window
	render_window(p)

	// render sprite
	render_sprite(p)
}

// helpers
render_background :: proc(p: ^Ppu) {
	// check bg enable
	bge := p.r.lcdc & 0x01
	if bge == 0 {
		// white bg
		shade := get_shade(p, Color.White)
		for x in u8(0) ..< 160 {
			p.frame_buff[p.r.ly][x] = shade
		}
		return
	}

	for x in u8(0) ..< 160 {
		map_x := u8(u16(p.r.scx + x) % 256)
		map_y := u8(u16(p.r.scy + p.r.ly) % 256)
		t_c := map_x / 8
		t_r := map_y / 8

		t_index := u16(t_r) * 32 + u16(t_c)
		sel_map := p.r.lcdc & 0x08
		map_base: u16
		if sel_map == 0 {
			// read_ppu(p, 0x98_00 - 0x9B_FF)
			map_base = 0x98_00
		} else {
			// read_ppu(p, 0x9C_00 - 0x9F_FF)
			map_base = 0x9C_00
		}
		tile_id := read_ppu(p, map_base + t_index)

		addr_mode := p.r.lcdc & 0x10
		tile_addr: u16
		if addr_mode != 0 {
			// unsigned
			tile_addr = 0x80_00 + u16(tile_id) * 16
		} else {
			// signed
			tile_addr = u16(i32(0x90_00) + i32(i8(tile_id)) * 16)
		}

		tile_row := u16(map_y % 8)
		b0 := read_ppu(p, tile_addr + tile_row * 2)
		b1 := read_ppu(p, tile_addr + tile_row * 2 + 1)

		bit_pos := u8(7) - (map_x % 8)
		lo := (b0 >> bit_pos) & 0x01
		hi := (b1 >> bit_pos) & 0x01
		color_id := (hi << 1) | lo

		shade := get_shade(p, Color(color_id))
		p.frame_buff[p.r.ly][x] = shade
	}

}

render_window :: proc(p: ^Ppu) {
	bge := p.r.lcdc & 0x01 // bg enable
	we := p.r.lcdc & 0x20 // window enable
	if bge == 0 || we == 0 || p.r.ly < p.r.wy {
		// scanlines must be below wy
		// also, render_background painted white bg so this
		// helper can return early
		return
	}

	for x in u8(0) ..< 160 {
		if x < (p.r.wx - 7) do continue
		win_x := x - (p.r.wx - 7)
		win_y := p.wl_count

		// same as render_background
		t_c := u16(win_x / 8)
		t_r := win_y / 8
		t_index := u16(t_r) * 32 + u16(t_c)

		// uses lcdc bit-6 here
		sel_map := p.r.lcdc & 0x40
		map_base: u16
		if sel_map == 0 {
			// read_ppu(p, 0x98_00 - 0x9B_FF)
			map_base = 0x98_00
		} else {
			// read_ppu(p, 0x9C_00 - 0x9F_FF)
			map_base = 0x9C_00
		}
		tile_id := read_ppu(p, map_base + t_index)

		addr_mode := p.r.lcdc & 0x10
		tile_addr: u16
		if addr_mode != 0 {
			// unsigned
			tile_addr = 0x80_00 + u16(tile_id) * 16
		} else {
			// signed
			tile_addr = u16(i32(0x90_00) + i32(i8(tile_id)) * 16)
		}

		tile_row := u16(win_y % 8)
		b0 := read_ppu(p, tile_addr + tile_row * 2)
		b1 := read_ppu(p, tile_addr + tile_row * 2 + 1)

		bit_pos := u8(7) - (win_x % 8)
		lo := (b0 >> bit_pos) & 0x01
		hi := (b1 >> bit_pos) & 0x01
		color_id := (hi << 1) | lo

		shade := get_shade(p, Color(color_id))
		p.frame_buff[p.r.ly][x] = shade
	}

	p.wl_count += 1
}

render_sprite :: proc(p: ^Ppu) {
	spe := p.r.lcdc & 0x02
	if spe == 0 {
		return
	}

	// 8x8 when lcdc bit 2 = 0; else 8x16
	sp_sz := u8(8) if p.r.lcdc & 0x04 == 0 else u8(16)

	// collect up to 10 sprites visible on this scanline
	candidates: [10]u8
	count := 0
	for i in 0 ..< 40 {
		sp_y := u16(p.oam[i * 4])
		top := sp_y - 16 // u16 arithmetic; underflow wraps to large value → comparison fails safely
		if u16(p.r.ly) >= top && u16(p.r.ly) < top + u16(sp_sz) {
			candidates[count] = u8(i)
			count += 1
			if count == 10 do break
		}
	}

	// sort by X descending so lower X is drawn last (on top)
	// ties preserve OAM order (lower index drawn last = on top)
	for i in 1 ..< count {
		j := i
		for j > 0 && p.oam[int(candidates[j - 1]) * 4 + 1] < p.oam[int(candidates[j]) * 4 + 1] {
			candidates[j - 1], candidates[j] = candidates[j], candidates[j - 1]
			j -= 1
		}
	}

	for ci in 0 ..< count {
		idx := int(candidates[ci])
		sp_y := u16(p.oam[idx * 4])
		sp_x := p.oam[idx * 4 + 1]
		tile_id := p.oam[idx * 4 + 2]
		attrs := p.oam[idx * 4 + 3]

		row := u16(p.r.ly) - (sp_y - 16)

		// y-flip: attrs bit 6
		if attrs & 0x40 != 0 {
			row = u16(sp_sz - 1) - row
		}

		// tile address: sprites always use 0x8000 base (unsigned only)
		effective_tile: u8
		tile_row: u16
		if sp_sz == 16 {
			// 8x16: ignore tile_id bit 0; top/bottom half select even/odd tile
			if row < 8 {
				effective_tile = tile_id & 0xFE
				tile_row = row
			} else {
				effective_tile = (tile_id & 0xFE) | 0x01
				tile_row = row - 8
			}
		} else {
			effective_tile = tile_id
			tile_row = row
		}
		tile_addr := u16(0x80_00) + u16(effective_tile) * 16

		b0 := read_ppu(p, tile_addr + tile_row * 2)
		b1 := read_ppu(p, tile_addr + tile_row * 2 + 1)

		// palette: attrs bit 4 selects OBP0 or OBP1
		palette := p.r.obp0 if attrs & 0x10 == 0 else p.r.obp1

		for col in u8(0) ..< 8 {
			screen_x := i16(sp_x) - 8 + i16(col)
			if screen_x < 0 || screen_x >= 160 do continue

			// x-flip: attrs bit 5
			bit_col := col if attrs & 0x20 == 0 else (7 - col)
			bit_pos := u8(7) - bit_col
			lo := (b0 >> bit_pos) & 0x01
			hi := (b1 >> bit_pos) & 0x01
			color_id := (hi << 1) | lo

			// color 0 is transparent
			if color_id == 0 do continue

			// priority: attrs bit 7; if set, only draw over bg color 0
			sx := u8(screen_x)
			if attrs & 0x80 != 0 && p.frame_buff[p.r.ly][sx] != 0 do continue

			p.frame_buff[p.r.ly][sx] = (palette >> (color_id * 2)) & 0x03
		}
	}
}

count_threshold :: proc(p: ^Ppu) -> u32 {
	switch p.mode {
	case .OamSearch:
		return 80 - p.dot
	case .PixelTransfer:
		return 252 - p.dot
	case .HBlank:
		return 456 - p.dot
	case .VBlank:
		return 456 - p.dot
	}

	unreachable()
}

/*
	get the shade for a color ID. BGP byte
	is 2 bits per color:
	Bits 1-0 -> shade for color ID 0
	Bits 3-2 -> color ID 1
	Bits 5-4 -> color ID 2
	Bits 7-6 -> color ID 3
*/
get_shade :: proc(p: ^Ppu, color: Color) -> u8 {
	shade := (p.r.bgp >> (2 * u8(color))) & 0x03
	return shade
}
