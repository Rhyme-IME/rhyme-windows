package options

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
)

// Replace 写入一组文件，中途失败时恢复原来的内容。
func Replace(directory string, files map[string][]byte) error {
	originals := map[string][]byte{}
	for name := range files {
		data, err := os.ReadFile(filepath.Join(directory, name))
		if err != nil && !errors.Is(err, fs.ErrNotExist) {
			return err
		}
		originals[name] = data
	}
	restore := func() error {
		var failures error
		for name, data := range originals {
			path := filepath.Join(directory, name)
			if data != nil {
				failures = errors.Join(failures, write(path, data))
			} else if err := os.Remove(path); !errors.Is(err, fs.ErrNotExist) {
				failures = errors.Join(failures, err)
			}
		}
		return failures
	}
	for name, data := range files {
		if err := write(filepath.Join(directory, name), data); err != nil {
			return errors.Join(err, restore())
		}
	}
	return nil
}

// write 先写临时文件再改名，中断时不会留下半份配置。
func write(path string, data []byte) error {
	file, err := os.CreateTemp(filepath.Dir(path), ".settings-*")
	if err != nil {
		return err
	}
	defer os.Remove(file.Name())
	_, err = file.Write(data)
	if err := errors.Join(err, file.Chmod(0o644), file.Close()); err != nil {
		return err
	}
	return os.Rename(file.Name(), path)
}
