module app

import domain
import i18n
import os

// attach_files attaches files to the draft; all are refused if one of them is not
// suitable, so that nobody believes it was sent.
pub fn (mut a App) attach_files(paths []string) ! {
	if a.state.is_busy || a.state.current_view != .compose {
		return
	}
	mut list := a.state.draft.attachments.clone()
	for path in paths {
		if list.any(it.local_path == path) {
			continue
		}
		list << domain.Attachment{
			filename:   os.file_name(path)
			local_path: path
		}
	}
	a.state.draft.attachments = check_attachments(list)!
	a.save_draft()!
}

fn (mut a App) detach_file(index int) {
	if !a.state.is_busy && index >= 0 && index < a.state.draft.attachments.len {
		a.state.draft.attachments.delete(index)
	}
}

// check_attachments reads the sizes again: a file may change or disappear between
// the time it is added and the time it is sent.
fn check_attachments(list []domain.Attachment) ![]domain.Attachment {
	mut checked := []domain.Attachment{cap: list.len}
	mut total := i64(0)
	for attachment in list {
		if attachment.is_remote() {
			// Announced size; the real one is checked when sending.
			total += attachment.size_bytes
			checked << attachment
			continue
		}
		path := attachment.local_path
		if !os.is_file(path) || !os.is_readable(path) {
			return error(i18n.tr('File not found or unreadable: {0}', attachment.filename))
		}
		size := i64(os.file_size(path))
		total += size
		checked << domain.Attachment{
			...attachment
			size_bytes: size
		}
	}
	if total > domain.max_attachments_bytes {
		return error(i18n.tr('Attachments exceed 25 MB in total'))
	}
	return checked
}
