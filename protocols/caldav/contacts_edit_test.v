module caldav

import domain
import net
import time

// CardStore plays a server that keeps a single card and checks the conditions.
struct CardStore {
mut:
	text     string
	etag     string
	version  int
	lost     bool // the next answer to a write gets lost
	requests []string
}

fn (mut s CardStore) reply(method string, fields map[string]string, body string) (string, string) {
	if method == 'REPORT' {
		assert body.contains('<V:addressbook-multiget') && fields['depth'] == '0'
		mut props := ''
		if s.text != '' {
			props = '<d:propstat><d:prop><d:getetag>${s.etag}</d:getetag><c:address-data>${escape(s.text)}</c:address-data></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>'
		}
		return '207 Multi-Status', '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:carddav"><d:response><d:href>/x</d:href>${props}</d:response></d:multistatus>'
	}
	expected := fields['if-match']
	assert expected != '' || fields['if-none-match'] == '*', 'never without a condition'
	if (expected != '' && expected != s.etag) || (expected == '' && s.text != '') {
		return '412 Precondition Failed', ''
	}
	if method == 'PUT' {
		assert fields['content-type'].starts_with('text/vcard')
	}
	s.version++
	s.etag = '"v${s.version}"'
	s.text = if method == 'DELETE' { '' } else { body }
	if s.lost {
		s.lost = false
		return '500 Lost', ''
	}
	return '204 No Content', ''
}

fn (mut s CardStore) listen(mut listener net.TcpListener) {
	for {
		mut conn := listener.accept() or { return }
		conn.set_read_timeout(5 * time.second)
		request := conn.read_line().trim_space().split(' ')
		mut fields := map[string]string{}
		for {
			line := conn.read_line().trim_space()
			if line == '' {
				break
			}
			fields[line.all_before(':').to_lower()] = line.all_after(':').trim_space()
		}
		mut body := []u8{len: fields['content-length'].int()}
		mut got := 0
		for got < body.len {
			got += conn.read(mut body[got..]) or { break }
		}
		s.requests << '${request[0]} ${request[1]}'
		status, content := s.reply(request[0], fields, body.bytestr())
		header := if request[0] == 'PUT' { 'ETag: ${s.etag}\r\n' } else { '' }
		conn.write_string('HTTP/1.1 ${status}\r\n${header}Content-Length: ${content.len}\r\nConnection: close\r\n\r\n${content}') or {}
		conn.close() or {}
	}
}

fn test_card_life() {
	mut store := &CardStore{
		lost: true
	}
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	spawn store.listen(mut listener)
	book := 'http://127.0.0.1:${port}/friends/'
	client := new_carddav_client(book, 'me', 'secret')
	model := domain.Contact{
		account_id: 'acc'
		book_id:    'acc|${book}'
		vcard_uid:  'u1'
		first_name: 'Zoé'
	}
	// The answer gets lost: the second attempt does not create a duplicate.
	if _ := client.save_contact(domain.Contact{}, model) {
		assert false
	}
	created := client.save_contact(domain.Contact{}, model)!
	assert store.requests == ['PUT /friends/u1.vcf', 'PUT /friends/u1.vcf', 'REPORT /friends/',
		'PUT /friends/u1.vcf']
	assert created.id == 'acc|${book}u1.vcf' && created.etag == '"v2"'
	assert created.first_name == 'Zoé' && created.book_id == model.book_id

	store.requests.clear()
	saved := client.save_contact(created, domain.Contact{ ...created, last_name: 'Martin' })!
	assert saved.etag == '"v3"' && store.text.contains('FN:Zoé Martin')
	assert store.requests == ['REPORT /friends/', 'PUT /friends/u1.vcf']
	client.save_contact(saved, saved)!
	assert store.version == 3, 'nothing to write'

	// The old version can no longer be used.
	if _ := client.save_contact(created, domain.Contact{ ...created, last_name: 'Lost' }) {
		assert false
	} else {
		assert err.msg().contains('changed elsewhere')
	}
	mut refused := false
	client.delete_contact(created) or { refused = true }
	assert refused && store.version == 3

	client.delete_contact(saved)!
	assert store.text == '' && store.requests.last() == 'DELETE /friends/u1.vcf'
	client.delete_contact(saved)!
	if _ := client.save_contact(saved, domain.Contact{ ...saved, last_name: 'Late' }) {
		assert false
	} else {
		assert err.msg().contains('this contact no longer exists')
	}
}
