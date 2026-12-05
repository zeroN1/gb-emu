package adapters

import Comp "../components"
import "core:fmt"
import Rl "vendor:raylib"

GraphicsAdapter :: struct {
	ppu:     ^Comp.Ppu,
	palette: [4][4]u8,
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
	free(ga)
}

present_frame :: proc(ga: ^GraphicsAdapter) {
	buff: [144][160]Rl.Color
	for y in 0 ..< len(ga.ppu.frame_buff) {
		for x in 0 ..< len(ga.ppu.frame_buff[0]) {
			shade := ga.ppu.frame_buff[y][x]
			p := ga.palette[shade & 0x03]
			buff[y][x] = Rl.Color{p[0], p[1], p[2], p[3]}
		}
	}

	Rl.UpdateTexture(ga.texture, raw_data(&buff))
	Rl.DrawTextureEx(ga.texture, {0, 0}, 0, ga.scale, Rl.WHITE)
}

// helpers
setup_palette :: proc(ga: ^GraphicsAdapter) {
	ga.palette[0] = {0xE0, 0xF8, 0xD0, 0xFF} // Lightest
	ga.palette[1] = {0x88, 0xC0, 0x70, 0xFF} // Light
	ga.palette[2] = {0x34, 0x68, 0x56, 0xFF} // Dark
	ga.palette[3] = {0x08, 0x18, 0x20, 0xFF} // Darkest
}
