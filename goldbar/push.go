package main

import (
	"context"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/coder/websocket"
)

const (
	mqttURL     = "wss://np-wss-mqtt.jd.com:443/mqtt"
	mqttAppCode = "GWFV3DsmQr"
	imBase      = apiBase + "/gw2/generic/ImServer/h5/m"

	keepAlive   = 15 * time.Second // 与官方一致
	pingEvery   = 10 * time.Second
	readTimeout = 40 * time.Second // 超过这么久连 PINGRESP 都没有，视为断线
)

// fetchToken 免登录换取 MQTT 密码；aesKey 随请求一并交给服务端，后续消息都用它加解密。
func fetchToken(aesKey string) (string, error) {
	var pk struct {
		ResultData struct {
			Data string `json:"data"`
		} `json:"resultData"`
	}
	if err := postJSON(imBase+"/getSMPublicKeyByAlias", nil, &pk); err != nil {
		return "", err
	}
	plain, _ := json.Marshal(map[string]any{
		"timestamp": time.Now().UnixMilli(), "appCode": mqttAppCode, "aesKey": aesKey,
		"appAuthKey": "", "userId": "", "deviceType": "h5", "url": nil,
		"extInfo": map[string]string{"scene": ""},
	})
	param, err := summerEncrypt(pk.ResultData.Data, plain)
	if err != nil {
		return "", err
	}
	var tk struct {
		Data       string `json:"data"`
		ResultData struct {
			Data string `json:"data"`
		} `json:"resultData"`
	}
	if err := postJSON(imBase+"/getPCToken", map[string]string{"encryptParam": param}, &tk); err != nil {
		return "", err
	}
	if tk.Data != "" {
		return tk.Data, nil
	}
	if tk.ResultData.Data == "" {
		return "", errors.New("getPCToken 未返回 token")
	}
	return tk.ResultData.Data, nil
}

// ---- 极简 MQTT 3.1.1 编码 ----

func mqttStr(s string) []byte {
	b := make([]byte, 2+len(s))
	binary.BigEndian.PutUint16(b, uint16(len(s)))
	copy(b[2:], s)
	return b
}

func mqttPacket(header byte, body []byte) []byte {
	out := []byte{header}
	n := len(body)
	for {
		d := byte(n % 128)
		n /= 128
		if n > 0 {
			d |= 0x80
		}
		out = append(out, d)
		if n == 0 {
			break
		}
	}
	return append(out, body...)
}

// nextPacket 从缓冲区取出一个完整报文；数据不够时 ok=false。
func nextPacket(buf []byte) (typ byte, body, rest []byte, ok bool) {
	if len(buf) < 2 {
		return
	}
	n, mul, i := 0, 1, 1
	for {
		if i >= len(buf) || i > 4 {
			return
		}
		b := buf[i]
		i++
		n += int(b&0x7f) * mul
		mul *= 128
		if b&0x80 == 0 {
			break
		}
	}
	if len(buf) < i+n {
		return
	}
	return buf[0] >> 4, buf[i : i+n], buf[i+n:], true
}

// pushSession 建立一次推送连接并持续接收，直到出错或 ctx 结束。
// onState(true) 在订阅成功后调用；每条行情通过 onQuote 回调。
func pushSession(ctx context.Context, onQuote func(Quote), onState func(bool)) error {
	aesKey := randString(16)
	token, err := fetchToken(aesKey)
	if err != nil {
		return fmt.Errorf("换 token: %w", err)
	}

	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	dctx, dcancel := context.WithTimeout(ctx, 15*time.Second)
	ws, _, err := websocket.Dial(dctx, mqttURL, &websocket.DialOptions{Subprotocols: []string{"mqtt"}})
	dcancel()
	if err != nil {
		return fmt.Errorf("连接: %w", err)
	}
	defer ws.CloseNow()
	ws.SetReadLimit(1 << 20)

	write := func(p []byte) error {
		wctx, c := context.WithTimeout(ctx, 10*time.Second)
		defer c()
		return ws.Write(wctx, websocket.MessageBinary, p)
	}

	// CONNECT：协议级别 4，flags=用户名+密码+cleanSession
	var conn []byte
	conn = append(conn, mqttStr("MQTT")...)
	conn = append(conn, 4, 0xC2, 0, byte(keepAlive/time.Second))
	conn = append(conn, mqttStr(hex.EncodeToString(aesSeal(aesKey, []byte(randString(32)))))...)
	conn = append(conn, mqttStr(mqttAppCode)...)
	conn = append(conn, mqttStr(token)...)
	if err := write(mqttPacket(0x10, conn)); err != nil {
		return err
	}

	// 心跳
	go func() {
		t := time.NewTicker(pingEvery)
		defer t.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-t.C:
				if write([]byte{0xC0, 0}) != nil {
					cancel()
					return
				}
			}
		}
	}()

	var buf []byte
	for {
		rctx, c := context.WithTimeout(ctx, readTimeout)
		_, data, err := ws.Read(rctx)
		c()
		if err != nil {
			return err
		}
		buf = append(buf, data...)
		for {
			typ, body, rest, ok := nextPacket(buf)
			if !ok {
				break
			}
			switch typ {
			case 2: // CONNACK
				if len(body) < 2 || body[1] != 0 {
					return fmt.Errorf("CONNACK 被拒绝: %v", body)
				}
				sub := []byte{0, 1}
				for _, code := range allCodes {
					sub = append(sub, mqttStr(hex.EncodeToString(aesSeal(aesKey, []byte(topicPrefix+code))))...)
					sub = append(sub, 0) // QoS 0
				}
				if err := write(mqttPacket(0x82, sub)); err != nil {
					return err
				}
			case 9: // SUBACK
				for _, rc := range body[min(2, len(body)):] {
					if rc == 0x80 {
						return errors.New("订阅被拒绝")
					}
				}
				onState(true)
			case 3: // PUBLISH (QoS 0)
				if q, kick, err := decodePublish(aesKey, body); err != nil {
					logf("解析推送失败: %v", err)
				} else if kick {
					return errors.New("被服务端踢下线")
				} else if q != nil {
					onQuote(*q)
				}
			}
			buf = rest
		}
		// 把剩余的半包挪到新切片，避免底层数组无限增长
		buf = append([]byte(nil), buf...)
	}
}

// decodePublish 解密一条 PUBLISH，返回行情；非行情 topic 返回 nil。
func decodePublish(aesKey string, body []byte) (q *Quote, kick bool, err error) {
	if len(body) < 2 {
		return nil, false, errors.New("报文过短")
	}
	tl := int(binary.BigEndian.Uint16(body))
	if len(body) < 2+tl {
		return nil, false, errors.New("topic 长度错误")
	}
	rawTopic, err := hex.DecodeString(string(body[2 : 2+tl]))
	if err != nil {
		return nil, false, err
	}
	topic, err := aesOpen(aesKey, rawTopic)
	if err != nil {
		return nil, false, err
	}
	if string(topic) == "$kickout" {
		return nil, true, nil
	}
	if !strings.HasPrefix(string(topic), topicPrefix) {
		return nil, false, nil
	}
	payload, err := aesOpen(aesKey, body[2+tl:])
	if err != nil {
		return nil, false, err
	}
	text, err := inflate(payload)
	if err != nil {
		return nil, false, err
	}
	var msg struct {
		Body Quote `json:"body"`
	}
	if err := json.Unmarshal(text, &msg); err != nil {
		return nil, false, err
	}
	if msg.Body.Code == "" {
		msg.Body.Code = strings.TrimPrefix(string(topic), topicPrefix)
	}
	return &msg.Body, false, nil
}

// runPush 常驻运行推送，断线后先用查询接口兜底刷新一次，再退避重连（3s 起，最长 30s）。
func runPush(ctx context.Context, onQuote func(Quote), onState func(bool), refresh func()) {
	wait := 3 * time.Second
	for ctx.Err() == nil {
		start := time.Now()
		err := pushSession(ctx, onQuote, onState)
		onState(false)
		if ctx.Err() != nil {
			return
		}
		logf("推送断开: %v", err)
		if time.Since(start) > time.Minute {
			wait = 3 * time.Second // 连接曾稳定过，重置退避
		}
		refresh()
		select {
		case <-ctx.Done():
			return
		case <-time.After(wait):
		}
		wait = min(wait*2, 30*time.Second)
	}
}
