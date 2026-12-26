module app

import domain
import os

// attach_files joint des fichiers au brouillon ; tout est refusé si l'un d'eux
// ne convient pas, pour ne pas laisser croire qu'il est parti.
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

// check_attachments relit les tailles : un fichier peut changer ou disparaître
// entre son ajout et l'envoi.
fn check_attachments(list []domain.Attachment) ![]domain.Attachment {
	mut checked := []domain.Attachment{cap: list.len}
	mut total := i64(0)
	for attachment in list {
		if attachment.is_remote() {
			// Taille annoncée ; la vraie est vérifiée à l'envoi.
			total += attachment.size_bytes
			checked << attachment
			continue
		}
		path := attachment.local_path
		if !os.is_file(path) || !os.is_readable(path) {
			return error('Fichier introuvable ou illisible : ${attachment.filename}')
		}
		size := i64(os.file_size(path))
		total += size
		checked << domain.Attachment{
			...attachment
			size_bytes: size
		}
	}
	if total > domain.max_attachments_bytes {
		return error('Les pièces jointes dépassent 25 Mo au total')
	}
	return checked
}
