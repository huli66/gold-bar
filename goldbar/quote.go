package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"time"
)

const (
	codeCzb = "CZB-JCJ"     // 浙商银行积存金（菜单栏默认显示）
	codeAu  = "SGE-Au99.99" // 黄金9999
	codeXau = "WG-XAUUSD"   // 伦敦金

	apiBase     = "https://ms.jr.jd.com"
	topicPrefix = "/normal/stock/community_h5/"
)

// allCodes 是查询和订阅的全部品种。
var allCodes = []string{codeCzb, codeAu, codeXau}

// Quote 是一个品种的行情快照，查询接口和推送消息的 body 字段名一致，共用这一个结构。
type Quote struct {
	Code  string  `json:"uniqueCode"`
	Last  float64 `json:"lastPrice"`
	Raise float64 `json:"raise"`
	Pct   float64 `json:"raisePercent"`
	High  float64 `json:"highPrice"`
	Low   float64 `json:"lowPrice"`
}

func (q Quote) priceText() string { return fmt.Sprintf("%.2f", q.Last) }
func (q Quote) pctText() string   { return fmt.Sprintf("%+.2f%%", q.Pct*100) }

var httpClient = &http.Client{Timeout: 10 * time.Second}

// postJSON 发送 POST 并把响应 JSON 解析到 out；body 为 nil 时不带请求体。
func postJSON(url string, body, out any) error {
	var rd io.Reader
	if body != nil {
		b, err := json.Marshal(body)
		if err != nil {
			return err
		}
		rd = bytes.NewReader(b)
	}
	req, err := http.NewRequest(http.MethodPost, url, rd)
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json;charset=UTF-8")
	resp, err := httpClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("%s: HTTP %d", url, resp.StatusCode)
	}
	return json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(out)
}

// fetchQuotes 通过查询接口一次取回全部品种的最新行情（手动刷新和断线兜底用）。
func fetchQuotes() ([]Quote, error) {
	var r struct {
		ResultData struct {
			Data struct {
				Data []Quote `json:"data"`
			} `json:"data"`
		} `json:"resultData"`
	}
	err := postJSON(apiBase+"/gw/generic/opdataapi/h5/m/getSimpleQuoteUseUniqueCodes",
		map[string]any{"ticket": "jd-jr-pc", "uniqueCodes": allCodes}, &r)
	if err != nil {
		return nil, err
	}
	if len(r.ResultData.Data.Data) == 0 {
		return nil, fmt.Errorf("查询接口未返回行情")
	}
	return r.ResultData.Data.Data, nil
}
