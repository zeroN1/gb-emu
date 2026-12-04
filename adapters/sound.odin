package adapters

import Comp "../components"
import "core:container/queue"
import "core:fmt"
import "core:sync"
import Rl "vendor:raylib"


SoundAdapterError :: enum {
	StreamNotPlaying,
	StreamNotProcessed,
	NilStream,
}
SoundAdapter :: struct {
	stream: ^Rl.AudioStream,
	apu:    ^Comp.Apu,
}

init_sound_adapter :: proc(apu: ^Comp.Apu) -> ^SoundAdapter {
	sa, err := new(SoundAdapter)
	if err != nil {
		panic(fmt.tprintf("error setting up sound adapter: %v", err))
	}

	sa.apu = apu

	return sa
}

set_sound_stream :: proc(sa: ^SoundAdapter, stream: ^Rl.AudioStream) {
	sa.stream = stream
}

deinit_sound_adapter :: proc(sa: ^SoundAdapter) {
	free(sa)
}

update_stream :: proc(sa: ^SoundAdapter) -> (bool, SoundAdapterError) {
	if sa.stream == nil {
		return false, .NilStream
	}
	if !Rl.IsAudioStreamPlaying(sa.stream^) {
		return false, .StreamNotPlaying
	}

	if Rl.IsAudioStreamProcessed(sa.stream^) {
		buff: [2048]f32
		sample_read := drain_audio(sa.apu, buff[:])
		if sample_read > 0 {
			Rl.UpdateAudioStream(sa.stream^, raw_data(buff[:]), i32(sample_read / 2))
		}

		return true, nil

	} else {
		return false, .StreamNotProcessed
	}
}

drain_audio :: proc(a: ^Comp.Apu, buff: []f32) -> u16 {
	sync.lock(&a.buffer.mutex)
	defer sync.unlock(&a.buffer.mutex)

	values_read := u16(0)
	samples_to_read := min(queue.len(a.buffer.b), len(buff))

	for i in 0 ..< samples_to_read {
		buff[i] = queue.pop_front(&a.buffer.b)
		values_read += 1
	}

	// fmt.printf("Sample: %v\n", buff)

	return values_read
}
