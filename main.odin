package main

import Ad "./adapters"
import Comp "./components"
import "core:flags"
import "core:fmt"
import "core:log"
import "core:os"
import rl "vendor:raylib"

CliOpts :: struct {
	rom_path: string `args:"pos=0,required" usage:"path to game ROM file"`,
}

main :: proc() {
	context.logger = log.create_console_logger()
	defer log.destroy_console_logger(context.logger)

	fmt.println("Starting GB DMG Emulator")
	fmt.println("------------------------\n")
	opts: CliOpts
	flags.parse_or_exit(&opts, os.args)

	// init window first so OpenGL context exists for texture creation
	rl.InitWindow(480, 432, "GB Emu")
	defer rl.CloseWindow()

	// init gb and rl
	gb := init_gb()
	defer deinit_gb(gb)

	log.debug("loading boot rom")
	load_ok := Comp.load_boot_rom(gb.cartridge)
	if !load_ok {
		log.error("failed to load boot rom. exiting")
		os.exit(1)
	}

	load_ok = Comp.load_game_rom_from_disk(gb.cartridge, opts.rom_path)
	if !load_ok {
		log.errorf("failed to load game rom from path %s", opts.rom_path)
		os.exit(1)
	}

	rl.InitAudioDevice()
	defer rl.CloseAudioDevice()

	rl.SetAudioStreamBufferSizeDefault(2048)
	stream := rl.LoadAudioStream(44_100, 32, 2)
	defer rl.UnloadAudioStream(stream)

	rl.PlayAudioStream(stream)
	rl.SetTargetFPS(60)

	// pass sound stream to adapter
	Ad.set_sound_stream(gb.sa, &stream)

	for !rl.WindowShouldClose() {
		// main loop
		cycles := u32(0)
		should_exit := false
		for cycles < 70_224 {
			steps, gb_err := step_gb(gb)
			if gb_err != nil {
				log.errorf("error while running: %v", gb_err)
				should_exit = true
				break
			}

			cycles += steps
		}

		if should_exit {
			log.debug("quitting because of an error")
			break
		}

		rl.BeginDrawing()
		rl.ClearBackground(rl.BLACK)
		Ad.present_frame(gb.ga)
		rl.EndDrawing()

		Ad.update_stream(gb.sa)

		Ad.check_key_interaction(gb.ja)
	}

	log.debug("closing emulator")
}
