package opcodes

/*
	* A loader interface and procedures to allow
	* loading and parsing the opcode raw data from
	* a static JSON file on disk.
*/

import "core:encoding/json"
import "core:fmt"
import vmem "core:mem/virtual"
import "core:os"


FlagsEntry :: struct {
	Z: string,
	N: string,
	H: string,
	C: string,
}

OperandEntry :: struct {
	name:      string,
	immediate: bool,
}

OpcodeEntry :: struct {
	mnemonic:  string,
	bytes:     u8,
	cycles:    []u8,
	operands:  []OperandEntry,
	immediate: bool,
	flags:     FlagsEntry,
}

OpcodeFile :: struct {
	unprefixed: map[string]OpcodeEntry,
	cbprefixed: map[string]OpcodeEntry,
}

load_json :: proc(loc: ^string, arena: ^vmem.Arena) -> (^OpcodeFile, bool) {
	if len(loc) < 1 {
		loc^ = "opcode_raw.json"
	}

	alloc := vmem.arena_allocator(arena)
	data, err := os.read_entire_file(loc^, alloc)

	if err != nil {
		fmt.eprintfln("error while reading opcode from disk: %v", err)
		return nil, true
	}

	opcodes := new(OpcodeFile, alloc)
	unmarshall_err := json.unmarshal(data, opcodes, json.DEFAULT_SPECIFICATION, alloc)

	if unmarshall_err != nil {
		fmt.eprintfln("error while parsing json: %v", unmarshall_err)
		return nil, true
	}

	return opcodes, false
}
