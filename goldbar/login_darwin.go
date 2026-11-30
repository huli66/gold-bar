package main

/*
#cgo LDFLAGS: -framework AppKit -framework ServiceManagement
void goldbarAddLoginBeforeQuit(void);
*/
import "C"

func addLoginItemMenu() {
	C.goldbarAddLoginBeforeQuit()
}
