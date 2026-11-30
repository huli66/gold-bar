package main

import (
	"bytes"
	"compress/gzip"
	"compress/zlib"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"fmt"
	"io"

	"github.com/emmansun/gmsm/sm2"
	"github.com/emmansun/gmsm/sm4"
)

// 官方前端生成随机串用的字符集
const randChars = "ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678"

func randString(n int) string {
	b := make([]byte, n)
	rand.Read(b)
	for i := range b {
		b[i] = randChars[int(b[i])%len(randChars)]
	}
	return string(b)
}

func pkcs7Pad(b []byte, size int) []byte {
	n := size - len(b)%size
	return append(append([]byte{}, b...), bytes.Repeat([]byte{byte(n)}, n)...)
}

func pkcs7Unpad(b []byte) ([]byte, error) {
	if len(b) == 0 {
		return nil, errors.New("空密文")
	}
	n := int(b[len(b)-1])
	if n == 0 || n > len(b) || n > aes.BlockSize {
		return nil, errors.New("填充错误")
	}
	return b[:len(b)-n], nil
}

// aesSeal 输出 [0x10] ‖ IV(16字符) ‖ AES-128-CBC/PKCS7(data)，clientId 与 topic 都用它加密。
func aesSeal(key string, data []byte) []byte {
	iv := randString(16)
	blk, _ := aes.NewCipher([]byte(key))
	p := pkcs7Pad(data, aes.BlockSize)
	out := make([]byte, 17+len(p))
	out[0] = 16
	copy(out[1:], iv)
	cipher.NewCBCEncrypter(blk, []byte(iv)).CryptBlocks(out[17:], p)
	return out
}

// aesOpen 是 aesSeal 的逆操作。
func aesOpen(key string, data []byte) ([]byte, error) {
	if len(data) < 2 {
		return nil, errors.New("密文过短")
	}
	n := int(data[0])
	if n != aes.BlockSize || len(data) < 1+n+aes.BlockSize || (len(data)-1-n)%aes.BlockSize != 0 {
		return nil, errors.New("密文格式错误")
	}
	blk, err := aes.NewCipher([]byte(key))
	if err != nil {
		return nil, err
	}
	out := make([]byte, len(data)-1-n)
	cipher.NewCBCDecrypter(blk, data[1:1+n]).CryptBlocks(out, data[1+n:])
	return pkcs7Unpad(out)
}

// inflate 解压消息体，自动识别 gzip / zlib。
func inflate(b []byte) ([]byte, error) {
	var r io.ReadCloser
	var err error
	if len(b) > 2 && b[0] == 0x1f && b[1] == 0x8b {
		r, err = gzip.NewReader(bytes.NewReader(b))
	} else {
		r, err = zlib.NewReader(bytes.NewReader(b))
	}
	if err != nil {
		return nil, err
	}
	defer r.Close()
	return io.ReadAll(io.LimitReader(r, 1<<20))
}

// summerEncrypt 复现官方 SummerCryptico.encryptData 的信封格式：
// base64( header ‖ SM2(sm4Key)[C1C3C2, 无04前缀] ‖ iv ‖ SM4-CBC(plain) )
// pubB64 是 getSMPublicKeyByAlias 返回的公钥，末尾 65 字节为 SM2 公钥，其余为 header。
func summerEncrypt(pubB64 string, plain []byte) (string, error) {
	raw, err := base64.StdEncoding.DecodeString(pubB64)
	if err != nil {
		return "", err
	}
	if len(raw) <= 65 {
		return "", errors.New("公钥长度异常")
	}
	header, keyBytes := raw[:len(raw)-65], raw[len(raw)-65:]
	pub, err := sm2.NewPublicKey(keyBytes)
	if err != nil {
		return "", err
	}

	// sm4Key：8 个随机字节(1~127)的十六进制串，其 16 个 ASCII 字节即 SM4 密钥
	rb := make([]byte, 8)
	rand.Read(rb)
	for i := range rb {
		rb[i] = rb[i]%127 + 1
	}
	sm4Key := []byte(fmt.Sprintf("%x", rb))
	iv := make([]byte, 16)
	rand.Read(iv)

	c1, err := sm2.Encrypt(rand.Reader, pub, sm4Key, nil) // 默认 04‖C1‖C3‖C2
	if err != nil {
		return "", err
	}
	if len(c1) != 1+64+32+len(sm4Key) || c1[0] != 4 {
		return "", errors.New("SM2 密文格式异常")
	}

	blk, err := sm4.NewCipher(sm4Key)
	if err != nil {
		return "", err
	}
	p := pkcs7Pad(plain, blk.BlockSize())
	c2 := make([]byte, len(p))
	cipher.NewCBCEncrypter(blk, iv).CryptBlocks(c2, p)

	out := append([]byte{}, header...)
	out = append(out, c1[1:]...)
	out = append(out, iv...)
	out = append(out, c2...)
	return base64.StdEncoding.EncodeToString(out), nil
}
