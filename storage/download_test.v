module storage

import os

fn test_safe_filename() {
	for raw, expected in {
		'report été.pdf':       'report été.pdf'
		'../../.bashrc':        '_.._.bashrc'
		'/etc/passwd':          '_etc_passwd'
		'C:\\x\\a.txt':         'C__x_a.txt'
		'.profile':             'profile'
		'..':                   'attachment'
		'':                     'attachment'
		'invoice\u202efdp.exe': 'invoicefdp.exe'
		'a\nb\0c.txt':          'a_b_c.txt'
	} {
		assert safe_filename(raw) == expected, raw
	}
	long := safe_filename('é'.repeat(300) + '.pdf')
	assert long.len <= max_filename_bytes && long.ends_with('é.pdf')
}

fn test_download_never_overwrites() {
	dir := os.join_path(os.vtmp_dir(), 'voodoo_dl_${os.getpid()}')
	defer {
		os.rmdir_all(dir) or {}
	}
	os.mkdir_all(dir)!
	os.write_file(os.join_path(dir, 'a.txt'), 'old')!
	os.symlink(os.join_path(dir, 'target'), os.join_path(dir, 'a (2).txt'))!

	mut d := new_download(dir)!
	d.write('ne'.bytes())!
	d.write('w'.bytes())!
	path := d.commit('a.txt')!
	assert os.file_name(path) == 'a (3).txt'
	assert os.read_file(path)! == 'new'
	assert os.read_file(os.join_path(dir, 'a.txt'))! == 'old'
	assert !os.exists(os.join_path(dir, 'target'))

	mut failed := new_download(dir)!
	failed.write('x'.bytes())!
	failed.discard()
	assert os.ls(dir)!.len == 3
}
