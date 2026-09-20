package main

import "core:fmt"


main :: proc() {
	fmt.println("Starting emulator")
	gb := init_gb()

	defer deinit_gb(gb)
}
