//go:build !windows

package main

import "fyne.io/systray"

func platformInit() {}

// setBarText 把价格直接显示为菜单栏文字。
func setBarText(s string) { systray.SetTitle(s) }
