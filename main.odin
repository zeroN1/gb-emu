package main

import Comp "./components"
import "core:fmt"


main :: proc() {
	fmt.println("Starting emulator")
	gb := init_gb()
	defer deinit_gb(gb)

	Comp.load_boot_rom(gb.cartridge)
	assert(len(gb.mmu.boot_rom) == 256, "expected boot rom to be loaded")
	Comp.load_game_rom(gb.cartridge)
	fmt.printfln("boot rom and game rom loaded")
}
