module caldav

import net
import time

// Books joue un serveur CardDAV ; `count` fiches sont annoncées.
struct Books {
	count int
mut:
	silent bool // annonce les fiches sans les donner
	seen   []string
	sizes  []int // nombre de fiches demandées à chaque fois
}

fn envelope(responses string) string {
	return '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:card="urn:ietf:params:xml:ns:carddav">${responses}</d:multistatus>'
}

fn entry(href string, props string) string {
	return '<d:response><d:href>${href}</d:href><d:propstat><d:prop>${props}</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
}

fn (mut b Books) reply(what string, body string) string {
	match what {
		'PROPFIND /.well-known/carddav' {
			return entry('/', '<d:current-user-principal><d:href>/moi/</d:href></d:current-user-principal>')
		}
		'PROPFIND /moi/' {
			assert body.contains('<V:addressbook-home-set/>')
			return entry('/moi/', '<card:addressbook-home-set><d:href>/carnets/</d:href></card:addressbook-home-set>')
		}
		'PROPFIND /carnets/' {
			return entry('/carnets/', '<d:resourcetype><d:collection/></d:resourcetype>') +
				entry('/carnets/amis/', '<d:resourcetype><d:collection/><card:addressbook/></d:resourcetype><d:displayname>Amis &amp; co</d:displayname><d:sync-token>s1</d:sync-token>') +
				entry('/carnets/agenda/', '<d:resourcetype><d:collection/><card:calendar/></d:resourcetype>')
		}
		'PROPFIND /carnets/amis/' {
			mut out := entry('/carnets/amis/', '<d:resourcetype><d:collection/><card:addressbook/></d:resourcetype><d:getetag>"x"</d:getetag>')
			for i in 0 .. b.count {
				out += entry('http://autre.example.com/carnets/amis/${i}&amp;.vcf', '<d:resourcetype/><d:getetag>"${i}"</d:getetag>')
			}
			return out
		}
		else {
			assert what == 'REPORT /carnets/amis/'
			b.sizes << body.count('<D:href>')
			mut out := ''
			for part in body.split('<D:href>')[1..] {
				href := part.all_before('</D:href>')
				assert href.starts_with('/carnets/amis/'), 'un chemin, sans nom de serveur'
				kind := if href.contains('/0&amp;') { 'KIND:group&#13;\n' } else { '' }
				data := if b.silent {
					''
				} else {
					'<card:address-data>BEGIN:VCARD&#13;\nFN:Zoé &lt;b&gt;&#13;\n${kind}END:VCARD</card:address-data>'
				}
				out += entry(href, data)
			}
			return out
		}
	}
}

fn (mut b Books) listen(mut listener net.TcpListener) {
	for {
		mut conn := listener.accept() or { return }
		conn.set_read_timeout(5 * time.second)
		what := conn.read_line().trim_space().all_before_last(' ')
		mut length := 0
		for {
			line := conn.read_line().trim_space().to_lower()
			if line == '' {
				break
			}
			if line.starts_with('content-length:') {
				length = line.all_after(':').trim_space().int()
			}
		}
		mut body := []u8{len: length}
		mut got := 0
		for got < length {
			got += conn.read(mut body[got..]) or { break }
		}
		b.seen << what
		text := envelope(b.reply(what, body.bytestr()))
		conn.write_string('HTTP/1.1 207 Multi-Status\r\nContent-Length: ${text.len}\r\nConnection: close\r\n\r\n${text}') or {}
		conn.close() or {}
	}
}

fn test_books_and_cards_are_read_by_parts() {
	mut server := &Books{
		count: 120
	}
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	spawn server.listen(mut listener)
	client := new_carddav_client('http://127.0.0.1:${port}', 'moi', 'secret')
	books := client.fetch_address_books('acc')!
	assert server.seen == ['PROPFIND /.well-known/carddav', 'PROPFIND /moi/', 'PROPFIND /carnets/']
	assert books.map(it.name) == ['Amis & co']
	assert books[0].version == 's1'
	assert books[0].id == 'acc|http://127.0.0.1:${port}/carnets/amis/'

	contacts := client.fetch_contacts(books[0])!
	assert server.sizes == [50, 50, 20]
	assert contacts.len == 119, 'le groupe est ignoré'
	assert contacts[0].last_name == 'Zoé <b>'
	assert contacts[0].id == 'acc|http://127.0.0.1:${port}/carnets/amis/1&.vcf'
	assert contacts.all(it.account_id == 'acc' && it.book_id == books[0].id)

	server.silent = true
	if _ := client.fetch_contacts(books[0]) {
		assert false, 'la copie locale serait vidée'
	} else {
		assert err.msg().contains('aucune fiche')
	}
}
