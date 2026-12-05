package components_test

import Comp "../../components"
import Sys "../../system"
import "core:log"
import T "core:testing"

setup_ppu_test :: proc(t: ^T.T) -> (^Sys.Container, ^Comp.Ppu, ^Comp.SignalBus) {
	cont, err := new(Sys.Container)
	if err != nil {
		T.fail_now(t, "container init failed")
	}
	signal := Comp.init_signalbus(cont)
	ppu := Comp.init_ppu(cont)
	return cont, ppu, signal
}

teardown_ppu_test :: proc(cont: ^Sys.Container, ppu: ^Comp.Ppu, signal: ^Comp.SignalBus) {
	Comp.deinit_ppu(ppu)
	Comp.deinit_signalbus(signal)
	free(cont)
}

// --- read / write registers ---

@(test)
test_ppu_write_read_lcdc :: proc(t: ^T.T) {
	log.info("testing LCDC read/write")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	Comp.write_ppu(ppu, 0xFF_40, 0x91)
	T.expect_value(t, Comp.read_ppu(ppu, 0xFF_40), u8(0x91))
}

@(test)
test_ppu_write_read_scy_scx :: proc(t: ^T.T) {
	log.info("testing SCY/SCX read/write")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	Comp.write_ppu(ppu, 0xFF_42, 0x10)
	Comp.write_ppu(ppu, 0xFF_43, 0x20)
	T.expect_value(t, Comp.read_ppu(ppu, 0xFF_42), u8(0x10))
	T.expect_value(t, Comp.read_ppu(ppu, 0xFF_43), u8(0x20))
}

@(test)
test_ppu_write_read_lyc :: proc(t: ^T.T) {
	log.info("testing LYC read/write")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	Comp.write_ppu(ppu, 0xFF_45, 0x60)
	T.expect_value(t, Comp.read_ppu(ppu, 0xFF_45), u8(0x60))
}

@(test)
test_ppu_write_read_bgp_obp :: proc(t: ^T.T) {
	log.info("testing BGP/OBP0/OBP1 read/write")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	Comp.write_ppu(ppu, 0xFF_47, 0xE4)
	Comp.write_ppu(ppu, 0xFF_48, 0xD0)
	Comp.write_ppu(ppu, 0xFF_49, 0xC0)
	T.expect_value(t, Comp.read_ppu(ppu, 0xFF_47), u8(0xE4))
	T.expect_value(t, Comp.read_ppu(ppu, 0xFF_48), u8(0xD0))
	T.expect_value(t, Comp.read_ppu(ppu, 0xFF_49), u8(0xC0))
}

@(test)
test_ppu_write_read_wy_wx :: proc(t: ^T.T) {
	log.info("testing WY/WX read/write")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	Comp.write_ppu(ppu, 0xFF_4A, 0x48)
	Comp.write_ppu(ppu, 0xFF_4B, 0x4F)
	T.expect_value(t, Comp.read_ppu(ppu, 0xFF_4A), u8(0x48))
	T.expect_value(t, Comp.read_ppu(ppu, 0xFF_4B), u8(0x4F))
}

@(test)
test_ppu_ly_write_ignored :: proc(t: ^T.T) {
	log.info("testing LY writes are ignored")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	Comp.write_ppu(ppu, 0xFF_44, 0x55)
	T.expect_value(t, Comp.read_ppu(ppu, 0xFF_44), u8(0))
}

@(test)
test_ppu_stat_write_preserves_lower_3_bits :: proc(t: ^T.T) {
	log.info("testing STAT write preserves lower 3 mode bits")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	// set lower 3 bits directly (as PPU would)
	ppu.r.stat = 0x03
	// CPU writes 0xFF — lower 3 bits preserved from stat (0x03), upper 5 from write (0xF8) → 0xFB
	Comp.write_ppu(ppu, 0xFF_41, 0xFF)
	T.expect_value(t, Comp.read_ppu(ppu, 0xFF_41), u8(0xFB))
	// now with partial upper bits
	ppu.r.stat = 0x02
	Comp.write_ppu(ppu, 0xFF_41, 0x40)
	T.expect_value(t, Comp.read_ppu(ppu, 0xFF_41), u8(0x42))
}

// --- VRAM read / write ---

@(test)
test_ppu_vram_read_write :: proc(t: ^T.T) {
	log.info("testing VRAM read/write at 0x8000")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	Comp.write_ppu(ppu, 0x80_00, 0xAB)
	T.expect_value(t, Comp.read_ppu(ppu, 0x80_00), u8(0xAB))
}

@(test)
test_ppu_vram_boundary :: proc(t: ^T.T) {
	log.info("testing VRAM read/write at boundary 0x9FFF")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	Comp.write_ppu(ppu, 0x9F_FF, 0xCD)
	T.expect_value(t, Comp.read_ppu(ppu, 0x9F_FF), u8(0xCD))
}

@(test)
test_ppu_vram_does_not_alias :: proc(t: ^T.T) {
	log.info("testing VRAM addresses do not alias each other")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	Comp.write_ppu(ppu, 0x80_00, 0x11)
	Comp.write_ppu(ppu, 0x80_01, 0x22)
	T.expect_value(t, Comp.read_ppu(ppu, 0x80_00), u8(0x11))
	T.expect_value(t, Comp.read_ppu(ppu, 0x80_01), u8(0x22))
}

// --- OAM read / write ---

@(test)
test_ppu_oam_read_write :: proc(t: ^T.T) {
	log.info("testing OAM read/write at 0xFE00")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	Comp.write_ppu(ppu, 0xFE_00, 0x50)
	T.expect_value(t, Comp.read_ppu(ppu, 0xFE_00), u8(0x50))
}

@(test)
test_ppu_oam_boundary :: proc(t: ^T.T) {
	log.info("testing OAM read/write at boundary 0xFE9F")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	Comp.write_ppu(ppu, 0xFE_9F, 0x7F)
	T.expect_value(t, Comp.read_ppu(ppu, 0xFE_9F), u8(0x7F))
}

// --- step_ppu: mode transitions ---

@(test)
test_ppu_oam_to_pixel_transfer_at_80 :: proc(t: ^T.T) {
	log.info("testing mode transitions OamSearch -> PixelTransfer at 80 dots")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	ppu.r.lcdc = 0x80 // LCD on
	ppu.mode = .OamSearch
	Comp.step_ppu(ppu, 80)
	T.expect_value(t, ppu.mode, Comp.RenderMode.PixelTransfer)
	// STAT bits 0-1 must reflect mode 3
	T.expect_value(t, ppu.r.stat & 0x03, u8(3))
}

@(test)
test_ppu_pixel_transfer_to_hblank_at_252 :: proc(t: ^T.T) {
	log.info("testing mode transitions PixelTransfer -> HBlank at 252 dots")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	ppu.r.lcdc = 0x80 // LCD on
	ppu.mode = .OamSearch
	Comp.step_ppu(ppu, 252)
	T.expect_value(t, ppu.mode, Comp.RenderMode.HBlank)
	T.expect_value(t, ppu.r.stat & 0x03, u8(0))
}

@(test)
test_ppu_hblank_increments_ly_at_456 :: proc(t: ^T.T) {
	log.info("testing LY increments and mode resets to OamSearch after 456 dots")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	ppu.r.lcdc = 0x80 // LCD on
	ppu.mode = .OamSearch
	Comp.step_ppu(ppu, 456)
	T.expect_value(t, ppu.r.ly, u8(1))
	T.expect_value(t, ppu.dot, u32(0))
}

@(test)
test_ppu_vblank_entered_at_ly_144 :: proc(t: ^T.T) {
	log.info("testing VBlank entered and VBlank IF set when LY reaches 144")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	ppu.r.lcdc = 0x80 // LCD on
	ppu.r.ly = 143
	ppu.mode = .OamSearch
	Comp.step_ppu(ppu, 456)
	T.expect_value(t, ppu.r.ly, u8(144))
	T.expect_value(t, ppu.mode, Comp.RenderMode.VBlank)
	T.expect_value(t, ppu.r.stat & 0x03, u8(1))
	T.expect(t, Comp.is_flag_set_signal(signal, .VBlank), "expected VBlank IF set")
}

@(test)
test_ppu_ly_resets_after_153 :: proc(t: ^T.T) {
	log.info("testing LY resets to 0 and mode returns to OamSearch after line 153")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	ppu.r.lcdc = 0x80 // LCD on
	ppu.r.ly = 153
	ppu.mode = .VBlank
	ppu.wl_count = 10
	Comp.step_ppu(ppu, 456)
	T.expect_value(t, ppu.r.ly, u8(0))
	T.expect_value(t, ppu.mode, Comp.RenderMode.OamSearch)
	T.expect_value(t, ppu.wl_count, u16(0))
	T.expect_value(t, ppu.r.stat & 0x03, u8(2))
}

// --- LY == LYC coincidence ---

@(test)
test_ppu_lyc_coincidence_bit_set :: proc(t: ^T.T) {
	log.info("testing STAT coincidence bit set when LY == LYC")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	ppu.r.lcdc = 0x80 // LCD on
	ppu.r.lyc = 1
	ppu.mode = .OamSearch
	Comp.step_ppu(ppu, 456)
	T.expect_value(t, ppu.r.ly, u8(1))
	T.expect_value(t, ppu.r.stat & 0x04, u8(0x04))
}

@(test)
test_ppu_lyc_coincidence_bit_cleared :: proc(t: ^T.T) {
	log.info("testing STAT coincidence bit cleared when LY != LYC")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	ppu.r.lcdc = 0x80 // LCD on
	ppu.r.lyc = 5
	ppu.r.stat = 0x04 // coincidence bit pre-set
	ppu.mode = .OamSearch
	Comp.step_ppu(ppu, 456) // LY becomes 1, != LYC 5
	T.expect_value(t, ppu.r.stat & 0x04, u8(0))
}

@(test)
test_ppu_lyc_stat_interrupt_fires :: proc(t: ^T.T) {
	log.info("testing LcdStat interrupt fires when LY == LYC and STAT bit 6 set")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	ppu.r.lcdc = 0x80 // LCD on
	ppu.r.lyc = 1
	ppu.r.stat = 0x40 // enable LYC=LY STAT interrupt
	ppu.mode = .OamSearch
	Comp.step_ppu(ppu, 456)
	T.expect(t, Comp.is_flag_set_signal(signal, .LcdStat), "expected LcdStat IF set")
}

@(test)
test_ppu_lyc_stat_interrupt_not_fired_when_bit6_clear :: proc(t: ^T.T) {
	log.info("testing LcdStat interrupt not fired when STAT bit 6 is clear")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	ppu.r.lyc = 1
	ppu.r.stat = 0x00
	ppu.mode = .OamSearch
	Comp.step_ppu(ppu, 456)
	T.expect(t, !Comp.is_flag_set_signal(signal, .LcdStat), "expected LcdStat IF not set")
}

// --- STAT mode interrupts ---

@(test)
test_ppu_stat_hblank_interrupt :: proc(t: ^T.T) {
	log.info("testing LcdStat interrupt fires on HBlank when STAT bit 3 set")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	ppu.r.lcdc = 0x80 // LCD on, BG off (bit 0=0) so scanline_render fills white
	ppu.r.stat = 0x08 // HBlank STAT interrupt enable
	ppu.mode = .OamSearch
	Comp.step_ppu(ppu, 252)
	T.expect_value(t, ppu.mode, Comp.RenderMode.HBlank)
	T.expect(t, Comp.is_flag_set_signal(signal, .LcdStat), "expected LcdStat IF set on HBlank")
}

@(test)
test_ppu_stat_vblank_interrupt :: proc(t: ^T.T) {
	log.info("testing LcdStat interrupt fires on VBlank when STAT bit 4 set")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	ppu.r.lcdc = 0x80 // LCD on
	ppu.r.ly = 143
	ppu.r.stat = 0x10 // VBlank STAT interrupt enable
	ppu.mode = .OamSearch
	Comp.step_ppu(ppu, 456)
	T.expect(t, Comp.is_flag_set_signal(signal, .LcdStat), "expected LcdStat IF set on VBlank")
}

@(test)
test_ppu_stat_oam_interrupt :: proc(t: ^T.T) {
	log.info("testing LcdStat interrupt fires on OamSearch when STAT bit 5 set")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	ppu.r.lcdc = 0x80 // LCD on
	ppu.r.ly = 153
	ppu.r.stat = 0x20 // OAM STAT interrupt enable
	ppu.mode = .VBlank
	Comp.step_ppu(ppu, 456)
	T.expect_value(t, ppu.mode, Comp.RenderMode.OamSearch)
	T.expect(t, Comp.is_flag_set_signal(signal, .LcdStat), "expected LcdStat IF set on OamSearch")
}

// --- rendering: background ---

@(test)
test_ppu_bg_disabled_fills_white :: proc(t: ^T.T) {
	log.info("testing background disabled fills scanline with shade 0 (white)")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	ppu.r.lcdc = 0x80 // master on, BG off (bit 0 = 0)
	ppu.r.bgp = 0xE4  // standard palette; shade for color 0 = 0
	ppu.r.ly = 0

	// drive to HBlank to trigger scanline_render
	ppu.mode = .OamSearch
	Comp.step_ppu(ppu, 252)

	for x in 0 ..< 160 {
		T.expect_value(t, ppu.frame_buff[0][x], u8(0))
	}
}

@(test)
test_ppu_bg_tile_renders_to_framebuff :: proc(t: ^T.T) {
	log.info("testing background tile data renders correctly to frame buffer")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	// LCDC: master on, BG on, tile data 0x8000 (bit 4=1), tile map 0x9800 (bit 3=0)
	ppu.r.lcdc = 0x91 // 1001_0001
	ppu.r.bgp = 0xE4  // color 0=shade 0, 1=shade 1, 2=shade 2, 3=shade 3
	ppu.r.scy = 0
	ppu.r.scx = 0
	ppu.r.ly = 0

	// write tile index 0x01 at tile map position 0 (0x9800)
	Comp.write_ppu(ppu, 0x98_00, 0x01)

	// write tile data for tile 1 at 0x8010 (tile 1 * 16 = 0x10 offset)
	// row 0: b0=0xFF b1=0x00 → hi bits all 0, lo bits all 1 → color_id = 1 for all 8 pixels
	Comp.write_ppu(ppu, 0x80_10, 0xFF)
	Comp.write_ppu(ppu, 0x80_11, 0x00)

	ppu.mode = .OamSearch
	Comp.step_ppu(ppu, 252)

	// first 8 pixels on ly=0 should all be shade 1 (BGP maps color 1 → bits 3-2 = 0x01)
	expected_shade := u8((0xE4 >> 2) & 0x03) // = 1
	for x in 0 ..< 8 {
		T.expect_value(t, ppu.frame_buff[0][x], expected_shade)
	}
}

// --- VRAM/OAM isolation ---

@(test)
test_ppu_vram_oam_independent :: proc(t: ^T.T) {
	log.info("testing VRAM and OAM do not overlap")
	cont, ppu, signal := setup_ppu_test(t)
	defer teardown_ppu_test(cont, ppu, signal)

	Comp.write_ppu(ppu, 0x80_00, 0xAA)
	Comp.write_ppu(ppu, 0xFE_00, 0xBB)
	T.expect_value(t, Comp.read_ppu(ppu, 0x80_00), u8(0xAA))
	T.expect_value(t, Comp.read_ppu(ppu, 0xFE_00), u8(0xBB))
}
