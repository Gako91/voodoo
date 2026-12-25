module storage

import os
import rand

const max_filename_bytes = 200

// Download écrit un fichier reçu : il n'apparaît sous son nom qu'une fois
// complet, et ne remplace jamais un fichier existant.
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

// commit donne son nom au fichier et renvoie son chemin.
pub fn (mut d Download) commit(filename string) !string {
	d.file.flush()
	d.file.close()
	// Un disque plein peut ne se voir qu'ici.
	if os.file_size(d.part_path) != d.written {
		return error('écriture incomplète, vérifiez la place sur le disque')
	}
	name := safe_filename(filename)
	ext := os.file_ext(name)
	base := name[..name.len - ext.len]
	for i in 1 .. 1000 {
		path := os.join_path(d.dir, if i == 1 { name } else { '${base} (${i})${ext}' })
		// La création exclusive réserve le nom, même face à un autre programme.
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
	return error('trop de fichiers portent déjà le nom ${name}')
}

pub fn (mut d Download) discard() {
	d.file.close()
	os.rm(d.part_path) or {}
}

// safe_filename réduit un nom choisi par l'expéditeur à un simple nom de
// fichier, visible et sans caractère trompeur.
pub fn safe_filename(raw string) string {
	mut runes := []rune{}
	for r in raw.runes() {
		// Marques invisibles qui inversent l'affichage : « exe.pdf » pour « fdp.exe ».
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
		return 'piece-jointe'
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

// downloads_dir renvoie le dossier Téléchargements de l'utilisateur.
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
