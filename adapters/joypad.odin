package adapters

import Comp "../components"
import "core:fmt"
import Rl "vendor:raylib"

JoypadAdapter :: struct {
	jpad:        ^Comp.Joypad,
	btn_map:     map[Comp.JoypadInput]Rl.KeyboardKey,
	inv_btn_map: map[Rl.KeyboardKey]Comp.JoypadInput,
}

init_joypad_adapter :: proc(jpad: ^Comp.Joypad) -> ^JoypadAdapter {
	ja, err := new(JoypadAdapter)
	if err != nil {
		panic(fmt.tprintf("error setting up joypad adapter: %v", err))
	}

	ja.jpad = jpad
	setup_btn_map(ja)

	return ja
}

deinit_joypad_adapter :: proc(ja: ^JoypadAdapter) {
	delete(ja.btn_map)
	delete(ja.inv_btn_map)
	free(ja)
}

check_key_interaction :: proc(ja: ^JoypadAdapter) {
	// check if any key is pressed and if that key is mapped
	// if so, handle it

	next_key := Rl.GetKeyPressed()
	for next_key != .KEY_NULL {
		if next_key in ja.inv_btn_map {
			Comp.button_pressed_joypad(ja.jpad, ja.inv_btn_map[next_key])
		}

		next_key = Rl.GetKeyPressed()
	}

	for key, jpad_key in ja.inv_btn_map {
		if Rl.IsKeyReleased(key) {
			Comp.button_released_joypad(ja.jpad, jpad_key)
		}
	}

}

// helpers
setup_btn_map :: proc(ja: ^JoypadAdapter) {
	ja.btn_map = make(map[Comp.JoypadInput]Rl.KeyboardKey)
	ja.inv_btn_map = make(map[Rl.KeyboardKey]Comp.JoypadInput)

	// up
	ja.btn_map[.Up] = Rl.KeyboardKey.UP
	ja.inv_btn_map[Rl.KeyboardKey.UP] = .Up

	// left
	ja.btn_map[.Left] = Rl.KeyboardKey.LEFT
	ja.inv_btn_map[Rl.KeyboardKey.LEFT] = .Left

	// down
	ja.btn_map[.Down] = Rl.KeyboardKey.DOWN
	ja.inv_btn_map[Rl.KeyboardKey.DOWN] = .Down

	// right
	ja.btn_map[.Right] = Rl.KeyboardKey.RIGHT
	ja.inv_btn_map[Rl.KeyboardKey.RIGHT] = .Right

	// a
	ja.btn_map[.A] = Rl.KeyboardKey.Z
	ja.inv_btn_map[Rl.KeyboardKey.Z] = .A

	// b
	ja.btn_map[.B] = Rl.KeyboardKey.X
	ja.inv_btn_map[Rl.KeyboardKey.X] = .B

	// select
	ja.btn_map[.Select] = Rl.KeyboardKey.RIGHT_SHIFT
	ja.inv_btn_map[Rl.KeyboardKey.RIGHT_SHIFT] = .Select

	// start
	ja.btn_map[.Start] = Rl.KeyboardKey.ENTER
	ja.inv_btn_map[Rl.KeyboardKey.ENTER] = .Start
}
