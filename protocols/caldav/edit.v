module caldav

import domain
import protocols.ical

// RemoteFile est un événement ou une fiche tels que le serveur les garde.
struct RemoteFile {
	url  string
	etag string
	text string
}

// save_event crée l'événement, ou envoie ses seuls changements. Rien n'est
// envoyé si son fichier a changé depuis la dernière lecture.
pub fn (c CalDavClient) save_event(before domain.Event, event domain.Event) !domain.Event {
	if before.id == '' {
		return c.create_event(event)!
	}
	file := c.read_event(before)!
	etag := c.put(file.url, ical.edit_file(file.text, before, event)!, file.condition())!
	return domain.Event{
		...event
		etag: etag
	}
}

fn (c CalDavClient) create_event(event domain.Event) !domain.Event {
	collection := domain.remote_id(event.calendar_id).trim_right('/') + '/'
	created := domain.Event{
		...event
		id:   '${event.calendar_id}|${event.uid}#'
		href: resolve(collection, '${event.uid}.ics')!
	}
	return domain.Event{
		...created
		etag: c.create_file(collection, created.href, ical.new_file(event))!
	}
}

// create_file dépose un nouveau fichier et renvoie sa version.
fn (c CalDavClient) create_file(collection string, url string, content string) !string {
	return c.put(url, content, {
		'If-None-Match': '*'
	}) or {
		if err is HttpError && err.status == 412 {
			// Déjà créé par un essai dont la réponse s'est perdue.
			return c.put(url, content, c.read_file(collection, url, '')!.condition())!
		}
		return err
	}
}

// delete_event supprime l'événement, ou une seule date s'il est périodique.
pub fn (c CalDavClient) delete_event(event domain.Event) !domain.Event {
	file := c.read_event(event) or {
		if err is HttpError && err.status == 404 {
			return event // déjà supprimé ailleurs
		}
		return err
	}
	rest := ical.remove_date(file.text, event)!
	mut etag := ''
	if rest == '' {
		c.delete_file(file)!
	} else {
		etag = c.put(file.url, rest, file.condition())!
	}
	return domain.Event{
		...event
		etag: etag
	}
}

fn (c CalDavClient) delete_file(file RemoteFile) ! {
	_, response := c.request(.delete, file.url, file.condition(), '')!
	if response.status_code !in [200, 202, 204, 404, 410] {
		return c.edit_failure(response.status_code)
	}
}

// read_event relit le fichier d'un événement avant de le modifier.
fn (c CalDavClient) read_event(event domain.Event) !RemoteFile {
	if event.href == '' {
		return error('l’agenda doit d’abord être relu, réessayez dans un instant')
	}
	return c.read_file(domain.remote_id(event.calendar_id), event.href, event.etag)!
}

// read_file relit un fichier avant de le modifier, et refuse une autre version
// que `known`.
fn (c CalDavClient) read_file(collection string, href string, known string) !RemoteFile {
	service := c.service
	url := resolve(collection, href)!
	answer := c.query(.report, collection, service.depth, '<${service.multiget} ${namespaces}><D:prop><D:getetag/><${service.data}/></D:prop><D:href>${escape(path_of(href))}</D:href></${service.multiget}>')!
	for resource in answer.resources {
		data := descend(resource.props, service.data.all_after(':')) or { continue }
		etag := text_at(resource.props, 'getetag')
		if known != '' && etag != '' && known.trim_string_left('W/') != etag.trim_string_left('W/') {
			return c.edit_failure(412)
		}
		return RemoteFile{
			url:  url
			etag: etag
			text: text(data)
		}
	}
	return c.edit_failure(404)
}

// condition protège une modification faite ailleurs depuis cette lecture.
fn (f RemoteFile) condition() map[string]string {
	return {
		'If-Match': if f.etag == '' { '*' } else { f.etag.trim_string_left('W/') }
	}
}

// put renvoie la nouvelle version, vide si le serveur ne l'annonce pas.
fn (c CalDavClient) put(url string, content string, condition map[string]string) !string {
	mut fields := condition.clone()
	fields['Content-Type'] = '${c.service.mime}; charset=utf-8'
	_, response := c.request(.put, url, fields, content)!
	if response.status_code !in [200, 201, 204] {
		return c.edit_failure(response.status_code)
	}
	return response.header.get(.etag) or { '' }
}

fn (c CalDavClient) edit_failure(status int) IError {
	message := match status {
		401 { return c.refusal(status) }
		403 { c.service.forbidden }
		404, 410 { c.service.gone }
		412 { c.service.changed }
		else { return unexpected(status) }
	}

	return HttpError{
		status: status
		text:   message
	}
}

// path_of retire le nom du serveur : certains n'acceptent qu'un chemin dans une
// demande de fichiers.
fn path_of(href string) string {
	return if href.contains('://') {
		'/' + href.all_after('://').all_after_first('/')
	} else {
		href
	}
}

fn escape(value string) string {
	return value.replace_each(['&', '&amp;', '<', '&lt;', '>', '&gt;'])
}
