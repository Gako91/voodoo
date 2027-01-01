module storage

import i18n
import os
import rand

const max_filename_bytes = 200

// Download writes a received file: it only appears under its name once complete,
// and never replaces an existing file.
pub struct Download {
	dir       string
	part_path string
mut:
	file    os.File
	written u64
}

pub fn new_download(dir string) !&Download {
	os.mkdir_all(dir)!
	part_path := os.join_path(dir, '.voodoo-${rand.uuid_v4()}.part')
	return &Download{
		dir:       dir
		part_path: part_path
		file:      os.open_file(part_path, 'wx')!
	}
}

pub fn (mut d Download) write(data []u8) ! {
	if data.len > 0 {
		unsafe { d.file.write_full_buffer(data.data, uint(data.len))! }
		d.written += u64(data.len)
	}
}

// commit gives the file its name and returns its path.
pub fn (mut d Download) commit(filename string) !string {
	d.file.flush()
	d.file.close()
	// A full disk may only show up here.
	if os.file_size(d.part_path) != d.written {
		return error(i18n.tr('incomplete write, check the space left on the disk'))
	}
	name := safe_filename(filename)
	ext := os.file_ext(name)
	base := name[..name.len - ext.len]
	for i in 1 .. 1000 {
		path := os.join_path(d.dir, if i == 1 { name } else { '${base} (${i})${ext}' })
		// Exclusive creation reserves the name, even against another program.
		mut reserved := os.open_file(path, 'wx') or {
			if os.exists(path) || os.is_link(path) {
				continue
			}
			return err
		}
		reserved.close()
		os.rename(d.part_path, path) or {
			os.rm(path) or {}
			return err
		}
		return path
	}
	return error(i18n.tr('too many files are already named {0}', name))
}

pub fn (mut d Download) discard() {
	d.file.close()
	os.rm(d.part_path) or {}
}

// safe_filename reduces a name chosen by the sender to a plain file name, visible
// and without misleading characters.
pub fn safe_filename(raw string) string {
	mut runes := []rune{}
	for r in raw.runes() {
		// Invisible marks that reverse the display: "exe.pdf" for "fdp.exe".
		if r in [rune(0x200b), 0x200e, 0x200f, 0xfeff] || (r >= 0x202a && r <= 0x202e)
			|| (r >= 0x2066 && r <= 0x2069) {
			continue
		}
		if r < 32 || (r >= 127 && r < 160) || r in [`/`, `\\`, `:`, `*`, `?`, `"`, `<`, `>`, `|`] {
			runes << `_`
		} else {
			runes << r
		}
	}
	name := runes.string().trim(' .')
	if name == '' {
		return i18n.tr('attachment')
	}
	mut ext := os.file_ext(name)
	if ext.len > 20 {
		ext = ''
	}
	mut base := name[..name.len - ext.len].runes()
	for base.string().len + ext.len > max_filename_bytes {
		base.delete_last()
	}
	return base.string() + ext
}

// downloads_dir returns the user's Downloads folder.
pub fn downloads_dir() string {
	home := os.home_dir()
	config := os.getenv_opt('XDG_CONFIG_HOME') or { os.join_path(home, '.config') }
	for line in os.read_lines(os.join_path(config, 'user-dirs.dirs')) or { []string{} } {
		if line.trim_space().starts_with('XDG_DOWNLOAD_DIR=') {
			path := line.all_after('=').trim_space().trim('"').replace('\$HOME', home)
			if os.is_abs_path(path) {
				return path
			}
		}
	}
	return os.join_path(home, 'Downloads')
}
