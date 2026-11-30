// goldbar：极简金价盯盘，常驻 macOS 菜单栏。
// 菜单栏显示浙商积存金，下拉显示黄金9999、伦敦金与最高/最低，数据来自京东金融的查询接口和 MQTT 推送。
package main

import (
	"context"
	"flag"
	"fmt"
	"os"
	"runtime/debug"
	"sync"
	"time"

	"fyne.io/systray"
)

var verbose bool

func logf(format string, a ...any) {
	if verbose {
		fmt.Fprintf(os.Stderr, time.Now().Format("15:04:05 ")+format+"\n", a...)
	}
}

func main() {
	cli := flag.Bool("cli", false, "不启动菜单栏，只把行情打印到终端（调试用）")
	flag.BoolVar(&verbose, "v", false, "输出调试日志到 stderr")
	flag.Parse()

	debug.SetGCPercent(20) // 数据量极小，更积极地回收以压低常驻内存

	if *cli {
		verbose = true
		runCLI()
		return
	}
	systray.Run(onReady, nil)
}

// runCLI 先查询一次，再持续打印推送。
func runCLI() {
	show := func(src string, q Quote) {
		fmt.Printf("%s [%s] %-12s %9s %+8.2f %s  高 %.2f 低 %.2f\n",
			time.Now().Format("15:04:05"), src, q.Code, q.priceText(), q.Raise, q.pctText(), q.High, q.Low)
	}
	refresh := func() {
		qs, err := fetchQuotes()
		if err != nil {
			logf("查询失败: %v", err)
			return
		}
		for _, q := range qs {
			show("查询", q)
		}
	}
	refresh()
	runPush(context.Background(),
		func(q Quote) { show("推送", q) },
		func(ok bool) { logf("推送连接状态: %v", ok) },
		refresh)
}

func onReady() {
	platformInit()
	setBarText("--")
	mCzb := systray.AddMenuItem("浙商积存金  --", "")
	mCzbHL := systray.AddMenuItem("  高 --  低 --", "")
	systray.AddSeparator()
	mAu := systray.AddMenuItem("黄金9999  --", "")
	mAuHL := systray.AddMenuItem("  高 --  低 --", "")
	systray.AddSeparator()
	mXau := systray.AddMenuItem("伦敦金  --", "")
	mXauHL := systray.AddMenuItem("  高 --  低 --", "")
	systray.AddSeparator()
	mState := systray.AddMenuItem("推送：连接中…", "")
	mRefresh := systray.AddMenuItem("手动刷新", "")
	addLoginItemMenu()
	mQuit := systray.AddMenuItem("退出", "")
	for _, m := range []*systray.MenuItem{mCzb, mCzbHL, mAu, mAuHL, mXau, mXauHL, mState} {
		m.Disable()
	}

	var mu sync.Mutex
	last := map[string]Quote{}
	apply := func(q Quote) {
		mu.Lock()
		defer mu.Unlock()
		if last[q.Code] == q {
			return // 内容没变就不触发界面重绘
		}
		last[q.Code] = q
		line := fmt.Sprintf("%s  %+.2f  %s", q.priceText(), q.Raise, q.pctText())
		hl := "  高 --  低 --" // 休市时接口不返回最高/最低
		if q.High > 0 && q.Low > 0 {
			hl = fmt.Sprintf("  高 %.2f  低 %.2f", q.High, q.Low)
		}
		switch q.Code {
		case codeCzb:
			setBarText(q.priceText() + " " + q.pctText())
			mCzb.SetTitle("浙商积存金  " + line)
			mCzbHL.SetTitle(hl)
		case codeAu:
			mAu.SetTitle("黄金9999  " + line)
			mAuHL.SetTitle(hl)
		case codeXau:
			mXau.SetTitle("伦敦金  " + line)
			mXauHL.SetTitle(hl)
		}
	}
	refresh := func() {
		qs, err := fetchQuotes()
		if err != nil {
			logf("查询失败: %v", err)
			return
		}
		for _, q := range qs {
			apply(q)
		}
	}
	setState := func(ok bool) {
		if ok {
			mState.SetTitle("推送：已连接")
		} else {
			mState.SetTitle("推送：重连中…")
		}
	}

	go refresh()
	go runPush(context.Background(), apply, setState, refresh)
	go func() {
		for {
			select {
			case <-mRefresh.ClickedCh:
				go refresh()
			case <-mQuit.ClickedCh:
				systray.Quit()
				return
			}
		}
	}()
}
