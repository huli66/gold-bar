package main

/*
#cgo LDFLAGS: -framework ServiceManagement -framework Foundation
#include <stdlib.h>
enum { loginUnavailable = -1, loginOff, loginOn, loginNeedsApproval, loginNotFound };
int goldbarLoginStatus(void);
char *goldbarSetLogin(int enabled);
void goldbarOpenLoginSettings(void);
*/
import "C"

import (
	"unsafe"

	"fyne.io/systray"
)

func addLoginItemMenu() {
	status := C.goldbarLoginStatus()
	if status == C.loginUnavailable {
		return
	}
	const label = "登录时启动"
	toggle := systray.AddMenuItemCheckbox(label, "登录 Mac 时打开 GoldBar", status == C.loginOn)
	settings := systray.AddMenuItem("前往系统设置批准登录项…", "")
	message := systray.AddMenuItem("", "")
	message.Disable()
	message.Hide()

	refresh := func() {
		current := C.goldbarLoginStatus()
		if current == C.loginOn {
			toggle.Check()
		} else {
			toggle.Uncheck()
		}
		if current == C.loginNeedsApproval {
			toggle.SetTitle(label + "（待批准，点击取消）")
			settings.Show()
		} else {
			toggle.SetTitle(label)
			settings.Hide()
		}
	}
	refresh()
	go func() {
		for {
			select {
			case <-systray.TrayOpenedCh:
				refresh()
			case <-settings.ClickedCh:
				C.goldbarOpenLoginSettings()
			case <-toggle.ClickedCh:
				current := C.goldbarLoginStatus()
				enable := C.int(1)
				if current == C.loginOn || current == C.loginNeedsApproval {
					enable = 0
				}
				if failure := C.goldbarSetLogin(enable); failure != nil {
					message.SetTitle("登录项设置失败：" + C.GoString(failure))
					C.free(unsafe.Pointer(failure))
					message.Show()
				} else {
					message.Hide()
				}
				refresh()
			}
		}
	}()
}
