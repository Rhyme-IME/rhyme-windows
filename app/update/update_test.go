package update

import (
	"archive/zip"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func put(t *testing.T, path, text string) {
	t.Helper()
	if err := errors.Join(os.MkdirAll(filepath.Dir(path), 0o755), os.WriteFile(path, []byte(text), 0o644)); err != nil {
		t.Fatal(err)
	}
}

func archive(t *testing.T, files map[string]string) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "a.zip")
	file, err := os.Create(path)
	if err != nil {
		t.Fatal(err)
	}
	writer := zip.NewWriter(file)
	for name, text := range files {
		entry, err := writer.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		fmt.Fprint(entry, text)
	}
	if err := errors.Join(writer.Close(), file.Close()); err != nil {
		t.Fatal(err)
	}
	return path
}

func library(t *testing.T) Library {
	root := t.TempDir()
	l := Library{filepath.Join(root, "wanxiang"), filepath.Join(root, "data")}
	put(t, filepath.Join(l.Bundled, "version.txt"), "v18.4.3\n")
	put(t, filepath.Join(l.Bundled, "overlay.txt"), "weasel.yaml\r\nlua/plugin.lua\r\n")
	put(t, filepath.Join(l.Bundled, "weasel.yaml"), "ours")
	put(t, filepath.Join(l.Bundled, "lua/plugin.lua"), "plugin")
	return l
}

func TestIsNewer(t *testing.T) {
	for _, c := range []struct {
		a, b string
		want bool
	}{{"18.4.10", "18.4.9", true}, {"18.4.9", "18.4.10", false}, {"18.4.3", "18.4.3", false}, {"18.5", "18.4.3", true}, {"18.4.3.1", "18.4.3", true}} {
		if got := IsNewer(c.a, c.b); got != c.want {
			t.Errorf("IsNewer(%s, %s) = %v", c.a, c.b, got)
		}
	}
}

func TestUpdateAndRevert(t *testing.T) {
	l := library(t)
	staging, err := l.Unpack(archive(t, map[string]string{"version.txt": "v18.5.0", "weasel.yaml": "theirs", "lua/a.lua": "a"}))
	if err != nil {
		t.Fatal(err)
	}
	next, err := l.Accept(staging)
	if err != nil {
		t.Fatal(err)
	}
	if data, _ := os.ReadFile(filepath.Join(next, "weasel.yaml")); string(data) != "ours" {
		t.Errorf("样式没有替换：%s", data)
	}
	if data, _ := os.ReadFile(filepath.Join(next, "lua/plugin.lua")); string(data) != "plugin" {
		t.Error("没有复制插件")
	}
	put(t, filepath.Join(l.Directory, "18.0.0/version.txt"), "18.0.0")
	if err := l.Commit(next, l.Bundled, false); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(l.Directory, "18.0.0")); !errors.Is(err, os.ErrNotExist) {
		t.Error("没有清理更早的版本")
	}
	if l.Preferred(next) != next || l.Previous(next) != l.Bundled {
		t.Error("版本选择不正确")
	}
	// 退回后不自动换回新版本。
	if err := l.Commit(l.Bundled, next, true); err != nil {
		t.Fatal(err)
	}
	if !l.IsPinned() || l.Previous(l.Bundled) != next {
		t.Error("退回后的状态不正确")
	}
	// 程序自带的版本更新时改用自带的，固定版本时不变。
	put(t, filepath.Join(l.Bundled, "version.txt"), "19.0")
	if l.Preferred(next) != next {
		t.Error("固定版本时不应更换")
	}
	if err := l.Commit(next, "", false); err != nil {
		t.Fatal(err)
	}
	if l.Preferred(next) != l.Bundled {
		t.Error("应当改用程序自带的新版本")
	}
}

func TestUnpackRejects(t *testing.T) {
	l := library(t)
	outside := filepath.Join(l.Directory, "..", "escaped.txt")
	for name, files := range map[string]map[string]string{
		"路径越界":   {"version.txt": "1.0", "../../escaped.txt": "x"},
		"没有版本":   {"a.txt": "x"},
		"版本含有路径": {"version.txt": "../1.0"},
	} {
		if _, err := l.Unpack(archive(t, files)); err == nil {
			t.Errorf("%s：没有拒绝", name)
		}
		if _, err := os.Stat(filepath.Join(l.Directory, stagingName)); err == nil {
			t.Errorf("%s：留下了临时文件夹", name)
		}
	}
	if _, err := os.Stat(outside); err == nil {
		t.Error("写到了目录以外")
	}
}

func TestUnpackBackslashes(t *testing.T) {
	l := library(t)
	put(t, filepath.Join(l.Bundled, "overlay.txt"), "weasel.yaml\r\nlua\\plugin.lua\r\n")
	staging, err := l.Unpack(archive(t, map[string]string{"version.txt": "v18.5.0", `lua\`: "", `dicts\a.yaml`: "a"}))
	if err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"lua/plugin.lua", "dicts/a.yaml"} {
		if _, err := os.Stat(filepath.Join(staging, name)); err != nil {
			t.Error(err)
		}
	}
	if _, err := l.Unpack(archive(t, map[string]string{"version.txt": "1.0", `..\..\escaped.txt`: "x"})); err == nil {
		t.Error("没有拒绝反斜杠写法的越界路径")
	}
}

func TestDownload(t *testing.T) {
	const body = "content"
	sum := sha256.Sum256([]byte(body))
	digest := hex.EncodeToString(sum[:])
	var server *httptest.Server
	server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/repos/a/b/releases/latest":
			fmt.Fprintf(w, `{"tag_name":"v1.2.3","assets":[{"name":"x.zip","browser_download_url":"%s/x","digest":"sha256:%s","size":%d}]}`, server.URL, digest, len(body))
		case "/x":
			fmt.Fprint(w, body)
		default:
			http.NotFound(w, r)
		}
	}))
	defer server.Close()
	client := Client{API: server.URL}
	item, err := client.Latest(context.Background(), Source{"a/b", "latest", "x.zip"})
	if err != nil || item.Version != "1.2.3" {
		t.Fatal(item, err)
	}
	if _, err := client.Latest(context.Background(), Source{"a/none", "latest", "x.zip"}); !errors.Is(err, ErrNoRelease) {
		t.Error("没有发布时的错误不正确", err)
	}
	path := filepath.Join(t.TempDir(), "x.zip")
	var last float64
	if err := client.Download(context.Background(), item, path, func(value float64) { last = value }); err != nil || last != 1 {
		t.Fatal(err, last)
	}
	item.SHA256 = "00"
	if err := client.Download(context.Background(), item, path, nil); err == nil {
		t.Error("校验值不符时没有报错")
	}
	if _, err := os.Stat(path); err == nil {
		t.Error("校验失败后留下了文件")
	}
}
