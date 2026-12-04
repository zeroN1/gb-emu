package adapters

import Comp "../components"
import "core:fmt"
import Rl "vendor:raylib"

Shades :: enum u8 {
	Lightest,
	Light,
	Dark,
	Darkest,
}

GraphicsAdapterError :: enum {
	FramesNotReady,
}

GraphicsAdapter :: struct {
	ppu:     ^Comp.Ppu,
	palette: map[Shades][4]u8,
	texture: Rl.Texture2D, // reuse for drawing on each frame
	scale:   f32,
}

init_graphics_adapter :: proc(ppu: ^Comp.Ppu) -> ^GraphicsAdapter {
	ga, err := new(GraphicsAdapter)
	if err != nil {
		panic(fmt.tprintf("error setting up graphics adapter: %v", err))
	}

	ga.ppu = ppu
	ga.scale = 3.0
	setup_palette(ga)
	img := Rl.GenImageColor(160, 144, Rl.BLACK)
	ga.texture = Rl.LoadTextureFromImage(img)
	defer Rl.UnloadImage(img)

	return ga
}

deinit_graphics_adapter :: proc(ga: ^GraphicsAdapter) {
	Rl.UnloadTexture(ga.texture)
	delete(ga.palette)
	free(ga)
}

present_frame :: proc(ga: ^GraphicsAdapter) -> (bool, Maybe(GraphicsAdapterError)) {
	// take frame buffer and draw
	if ga.ppu.r.lcdc & 0x80 == 0 {
		return false, .FramesNotReady
	}

	buff: [144][160]Rl.Color
	for y in 0 ..< len(ga.ppu.frame_buff) {
		for x in 0 ..< len(ga.ppu.frame_buff[0]) {
			shade := ga.ppu.frame_buff[y][x]
			p := ga.palette[Shades(shade)]
			r := p[0]
			g := p[1]
			b := p[2]
			a := p[3]
			buff[y][x] = Rl.Color{r, g, b, a}
		}

	}

	Rl.UpdateTexture(ga.texture, raw_data(&buff))
	Rl.DrawTextureEx(ga.texture, {0, 0}, 0, ga.scale, Rl.WHITE)

	return true, nil
}

// helpers
setup_palette :: proc(ga: ^GraphicsAdapter) {
	ga.palette = make(map[Shades][4]u8)
	ga.palette[.Lightest] = {0xE0, 0xF8, 0xD0, 0xFF}
	ga.palette[.Light] = {0x88, 0xC0, 0x70, 0xFF}
	ga.palette[.Dark] = {0x34, 0x68, 0x56, 0xFF}
	ga.palette[.Darkest] = {0x08, 0x18, 0x20, 0xFF}
}
