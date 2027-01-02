package options

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"

	"github.com/Rhyme-IME/rhyme-webdav/mirror"
)

// Replace 写入一组文件，内容为 nil 时删除。中途失败时恢复原来的内容。
func Replace(directory string, files map[string][]byte) error {
	originals, err := Read(directory, files)
	if err != nil {
		return err
	}
	for name, data := range files {
		if err := write(filepath.Join(directory, name), data); err != nil {
			for name, data := range originals {
				err = errors.Join(err, write(filepath.Join(directory, name), data))
			}
			return err
		}
	}
	return nil
}

// Read 读取 files 中各个文件现在的内容，不存在的为 nil，可以交给 Replace 恢复。
func Read(directory string, files map[string][]byte) (map[string][]byte, error) {
	result := map[string][]byte{}
	for name := range files {
		data, err := os.ReadFile(filepath.Join(directory, name))
		if err != nil && !errors.Is(err, fs.ErrNotExist) {
			return nil, err
		}
		result[name] = data
	}
	return result, nil
}

func write(path string, data []byte) error {
	if data != nil {
		return mirror.WriteFile(path, data, 0o644)
	}
	if err := os.Remove(path); !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	return nil
}
