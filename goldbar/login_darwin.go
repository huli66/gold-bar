package main

/*
#cgo LDFLAGS: -framework AppKit -framework ServiceManagement
int goldbarLoginStatus(void);
void goldbarObserveLoginMenu(void);
*/
import "C"

import "fyne.io/systray"

func addLoginItemMenu() {
	status := C.goldbarLoginStatus()
	if status < 0 {
		return
	}
	systray.AddMenuItemCheckbox("登录时启动", "登录 Mac 时打开 GoldBar", status == 1)
	C.goldbarObserveLoginMenu()
}
