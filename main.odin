package main

import Comp "./components"
import "core:fmt"


main :: proc() {
	fmt.println("Starting emulator")
	gb := init_gb()
	defer deinit_gb(gb)

	Comp.load_boot_rom(gb.cartridge)
	Comp.load_game_rom_from_disk(gb.cartridge)
	fmt.printfln("boot rom and game rom loaded")
}
