package main

import (
	"bytes"
	"encoding/binary"

	"fyne.io/systray"
)

// Windows 托盘不支持文字标题：用一个金色圆点图标占位，价格放在鼠标悬停提示里。

func platformInit() { systray.SetIcon(goldIcon()) }

func setBarText(s string) { systray.SetTooltip("浙商积存金 " + s) }

// goldIcon 运行时生成一个 32x32、32 位色的 ICO（BMP 格式），省得随包携带图标文件。
func goldIcon() []byte {
	const n = 32
	var b bytes.Buffer
	le := func(v any) { binary.Write(&b, binary.LittleEndian, v) }
	pixels := n * n * 4
	mask := n * 4 // AND 掩码：每行 32 位
	// ICONDIR + ICONDIRENTRY
	le([]uint16{0, 1, 1})
	b.Write([]byte{n, n, 0, 0})
	le([]uint16{1, 32})
	le([]uint32{uint32(40 + pixels + mask), 22})
	// BITMAPINFOHEADER（高度按惯例写成两倍）
	le([]uint32{40, n, n * 2})
	le([]uint16{1, 32})
	le([]uint32{0, uint32(pixels + mask), 0, 0, 0, 0})
	// 像素：BGRA，自下而上；圆内为金色，圆外透明
	for y := 0; y < n; y++ {
		for x := 0; x < n; x++ {
			dx, dy := 2*x-(n-1), 2*y-(n-1)
			if dx*dx+dy*dy <= (n-4)*(n-4) {
				b.Write([]byte{0x20, 0xB4, 0xF5, 0xFF})
			} else {
				b.Write([]byte{0, 0, 0, 0})
			}
		}
	}
	b.Write(make([]byte, mask))
	return b.Bytes()
}
