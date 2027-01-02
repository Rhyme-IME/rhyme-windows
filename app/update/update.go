// Package update 下载、校验和切换万象、语法模型以及程序的新版本。不依赖 Windows，试运行由调用方负责。
package update

import (
	"archive/zip"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"time"
)

const (
	versionFile = "version.txt"
	// overlayFile 列出随程序安装、不属于万象的文件，由 scripts/build.ps1 生成。
	overlayFile = "overlay.txt"
	pinFile     = "pinned"
	stagingName = ".new"
)

// Package 是一个可以下载的文件。
type Package struct {
	Version string `json:"version"`
	URL     string `json:"url"`
	SHA256  string `json:"sha256"`
	Size    int64  `json:"size"`
}

// Source 说明从哪个仓库的哪个版本下载哪个文件。
type Source struct{ Repository, Release, Asset string }

// Client 读取 GitHub 的发布信息。
type Client struct {
	// API 默认为 https://api.github.com。
	API  string
	HTTP *http.Client
}

// ErrNoRelease 表示还没有发布过。
var ErrNoRelease = errors.New("还没有发布过版本")

// Latest 返回指定发布中的文件，没有校验值时视为错误。
func (c Client) Latest(ctx context.Context, source Source) (Package, error) {
	base := c.API
	if base == "" {
		base = "https://api.github.com"
	}
	ctx, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	response, err := c.get(ctx, base+"/repos/"+source.Repository+"/releases/"+source.Release)
	if err != nil {
		return Package{}, err
	}
	defer response.Body.Close()
	var release struct {
		Tag    string `json:"tag_name"`
		Assets []struct {
			Name   string `json:"name"`
			URL    string `json:"browser_download_url"`
			Digest string `json:"digest"`
			Size   int64  `json:"size"`
		} `json:"assets"`
	}
	if err := json.NewDecoder(response.Body).Decode(&release); err != nil {
		return Package{}, fmt.Errorf("GitHub 返回的内容无法识别：%w", err)
	}
	for _, asset := range release.Assets {
		if digest, ok := strings.CutPrefix(asset.Digest, "sha256:"); ok && asset.Name == source.Asset {
			return Package{strings.TrimPrefix(release.Tag, "v"), asset.URL, digest, asset.Size}, nil
		}
	}
	return Package{}, fmt.Errorf("新版本里没有 %s", source.Asset)
}

// Download 下载到 path 并核对校验值，不符时不留下文件。
func (c Client) Download(ctx context.Context, item Package, path string, progress func(float64)) (err error) {
	response, err := c.get(ctx, item.URL)
	if err != nil {
		return err
	}
	defer response.Body.Close()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	file, err := os.Create(path)
	if err != nil {
		return err
	}
	defer func() {
		if err = errors.Join(err, file.Close()); err != nil {
			os.Remove(path)
		}
	}()
	hash := sha256.New()
	counter := &counter{total: item.Size, report: progress}
	if _, err := io.Copy(io.MultiWriter(file, hash, counter), response.Body); err != nil {
		return fmt.Errorf("下载中断：%w", err)
	}
	if hex.EncodeToString(hash.Sum(nil)) != item.SHA256 {
		return errors.New("下载的文件校验失败，没有安装")
	}
	return nil
}

func (c Client) get(ctx context.Context, url string) (*http.Response, error) {
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}
	client := c.HTTP
	if client == nil {
		client = http.DefaultClient
	}
	response, err := client.Do(request)
	if err != nil {
		return nil, fmt.Errorf("无法连接 GitHub：%w", err)
	}
	if response.StatusCode == http.StatusOK {
		return response, nil
	}
	response.Body.Close()
	switch response.StatusCode {
	case http.StatusNotFound:
		return nil, ErrNoRelease
	case http.StatusForbidden, http.StatusTooManyRequests:
		return nil, errors.New("GitHub 暂时限制了访问，请稍后再试")
	}
	return nil, fmt.Errorf("GitHub 返回错误 %d", response.StatusCode)
}

// counter 在进度变化 1% 时报告一次。
type counter struct {
	done, total int64
	last        int64
	report      func(float64)
}

func (c *counter) Write(data []byte) (int, error) {
	c.done += int64(len(data))
	if c.report != nil && c.total > 0 {
		if percent := min(c.done*100/c.total, 100); percent != c.last {
			c.last = percent
			c.report(float64(percent) / 100)
		}
	}
	return len(data), nil
}

// Library 是本机的各个万象版本。
type Library struct {
	// Directory 中每个版本一个文件夹。
	Directory string
	// Bundled 是随程序安装的万象。
	Bundled string
}

// Version 返回文件夹中万象的版本，不是万象时为空。
func Version(directory string) string {
	data, _ := os.ReadFile(filepath.Join(directory, versionFile))
	return strings.TrimPrefix(strings.TrimSpace(string(data)), "v")
}

// IsNewer 逐段按数字比较版本。
func IsNewer(a, b string) bool {
	return slices.CompareFunc(strings.Split(a, "."), strings.Split(b, "."), func(x, y string) int {
		m, errM := strconv.Atoi(x)
		n, errN := strconv.Atoi(y)
		if errM != nil || errN != nil {
			return strings.Compare(x, y)
		}
		return m - n
	}) > 0
}

// IsPinned 表示用户退回过旧版本，不再自动更新。
func (l Library) IsPinned() bool {
	_, err := os.Stat(filepath.Join(l.Directory, pinFile))
	return err == nil
}

// Preferred 返回应当使用的文件夹：随程序安装的更新时改用它，用户退回过旧版本时除外。
func (l Library) Preferred(current string) string {
	version := Version(current)
	if version == "" || !l.IsPinned() && IsNewer(Version(l.Bundled), version) {
		return l.Bundled
	}
	return current
}

// Previous 返回可以退回的文件夹，没有时为空。
func (l Library) Previous(current string) string {
	entries, _ := os.ReadDir(l.Directory)
	candidates := []string{l.Bundled}
	for _, entry := range entries {
		if entry.IsDir() && !strings.HasPrefix(entry.Name(), ".") {
			candidates = append(candidates, filepath.Join(l.Directory, entry.Name()))
		}
	}
	result := ""
	for _, candidate := range candidates {
		version := Version(candidate)
		if version != "" && version != Version(current) && (result == "" || IsNewer(version, Version(result))) {
			result = candidate
		}
	}
	return result
}

// Unpack 解压到临时文件夹并加入随程序安装的文件，返回这个文件夹。试运行通过后再调用 Accept。
func (l Library) Unpack(archive string) (string, error) {
	staging := filepath.Join(l.Directory, stagingName)
	if err := os.RemoveAll(staging); err != nil {
		return "", err
	}
	err := unzip(archive, staging)
	if err == nil {
		if version := Version(staging); version == "" || !filepath.IsLocal(version) || strings.ContainsAny(version, `/\:`) || strings.HasPrefix(version, ".") {
			err = errors.New("其中没有万象的版本信息")
		}
	}
	if err == nil {
		_, err = l.Overlay(staging)
	}
	if err != nil {
		os.RemoveAll(staging)
		return "", fmt.Errorf("下载的文件无法使用，没有安装：%w", err)
	}
	return staging, nil
}

// Overlay 把候选窗样式和插件复制到万象的文件夹，返回是否有变化。程序更新后也要重新执行。
func (l Library) Overlay(target string) (isChanged bool, err error) {
	list, err := os.ReadFile(filepath.Join(l.Bundled, overlayFile))
	if err != nil {
		return false, err
	}
	for name := range strings.Lines(string(list) + "\n" + overlayFile) {
		name = filepath.FromSlash(strings.ReplaceAll(strings.TrimSpace(name), `\`, "/"))
		if name == "" {
			continue
		}
		if !filepath.IsLocal(name) {
			return isChanged, fmt.Errorf("文件名无效：%s", name)
		}
		data, err := os.ReadFile(filepath.Join(l.Bundled, name))
		if err != nil {
			return isChanged, err
		}
		path := filepath.Join(target, name)
		if old, err := os.ReadFile(path); err == nil && string(old) == string(data) {
			continue
		}
		isChanged = true
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			return isChanged, err
		}
		if err := os.WriteFile(path, data, 0o644); err != nil {
			return isChanged, err
		}
	}
	return isChanged, nil
}

// Accept 把试运行通过的临时文件夹改为正式名称。
func (l Library) Accept(staging string) (string, error) {
	target := filepath.Join(l.Directory, Version(staging))
	if err := os.RemoveAll(target); err != nil {
		return "", err
	}
	return target, os.Rename(staging, target)
}

// Commit 在切换成功后记录是否固定版本，只保留正在使用的和上一个版本。
func (l Library) Commit(current, previous string, isPinned bool) error {
	if err := os.MkdirAll(l.Directory, 0o755); err != nil {
		return err
	}
	pin := filepath.Join(l.Directory, pinFile)
	if isPinned {
		if err := os.WriteFile(pin, nil, 0o644); err != nil {
			return err
		}
	} else if err := os.Remove(pin); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	entries, err := os.ReadDir(l.Directory)
	if err != nil {
		return err
	}
	for _, entry := range entries {
		path := filepath.Join(l.Directory, entry.Name())
		if entry.IsDir() && path != filepath.Clean(current) && path != filepath.Clean(previous) {
			err = errors.Join(err, os.RemoveAll(path))
		}
	}
	return err
}

func unzip(archive, directory string) error {
	reader, err := zip.OpenReader(archive)
	if err != nil {
		return err
	}
	defer reader.Close()
	for _, item := range reader.File {
		// Windows 上的一些打包工具用反斜杠分隔，文件夹也以反斜杠结尾。
		slashed := strings.ReplaceAll(item.Name, `\`, "/")
		name := filepath.FromSlash(slashed)
		if !filepath.IsLocal(name) {
			return fmt.Errorf("文件名无效：%s", item.Name)
		}
		path := filepath.Join(directory, name)
		if strings.HasSuffix(slashed, "/") {
			if err := os.MkdirAll(path, 0o755); err != nil {
				return err
			}
			continue
		}
		if !item.Mode().IsRegular() {
			return fmt.Errorf("不支持的文件类型：%s", item.Name)
		}
		if err := extract(item, path); err != nil {
			return err
		}
	}
	return nil
}

func extract(item *zip.File, path string) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	source, err := item.Open()
	if err != nil {
		return err
	}
	defer source.Close()
	file, err := os.Create(path)
	if err != nil {
		return err
	}
	_, err = io.Copy(file, source)
	return errors.Join(err, file.Close())
}
