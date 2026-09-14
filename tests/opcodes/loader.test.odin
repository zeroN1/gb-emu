package opcodes_test

import O "../../opcodes"
import "core:encoding/json"
import "core:log"
import vmem "core:mem/virtual"
import T "core:testing"

@(test)
test_loader :: proc(t: ^T.T) {
	log.info("Testing opcoder json loader")

	loc := string("/personal/odin-projects/gb-emu/opcodes/opcode_raw.json")
	arena: vmem.Arena
	opcodes, err := O.load_json(&loc, &arena)

	defer vmem.arena_destroy(&arena)

	T.expect_value(t, err, false)
	T.expect_value(t, opcodes != nil, true)
	T.expect_value(t, opcodes.unprefixed != nil, true)
	T.expect_value(t, opcodes.cbprefixed != nil, true)
}
