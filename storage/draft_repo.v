module storage

import domain
import json2

const draft_key = 'draft'

// save_draft garde l'unique brouillon ; un brouillon vide efface le précédent.
pub fn (mut d Database) save_draft(draft domain.Draft) ! {
	d.set_setting(draft_key, if draft.is_empty() { '' } else { json2.encode(draft) })!
}

pub fn (mut d Database) load_draft() !domain.Draft {
	raw := d.get_setting(draft_key)!
	return if raw == '' { domain.Draft{} } else { json2.decode[domain.Draft](raw)! }
}
