module app

import i18n
import os

fn test_language_is_kept() {
	path := os.join_path(os.vtmp_dir(), 'voodoo_language_${os.getpid()}.db')
	defer {
		i18n.use('en')
		os.rm(path) or {}
	}
	mut a := new_application(path)!
	assert a.state.language == ''
	a.handle('language_fr')
	assert i18n.code() == 'fr'
	a.close()

	mut again := new_application(path)!
	assert again.state.language == 'fr'
	again.handle('language_system')
	assert again.state.language == ''
	again.close()
}
