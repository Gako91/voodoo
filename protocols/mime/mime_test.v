module mime

import time

fn test_headers() {
	for raw, expected in {
		'Bonjour':                                   'Bonjour'
		'=?UTF-8?B?w4l0w6k=?=':                      'Été'
		'=?iso-8859-1?Q?R=E9union_du_5?=':           'Réunion du 5'
		'Re: =?utf-8?q?caf=C3=A9?= demain':          'Re: café demain'
		'=?utf-8?B?w4k=?= =?utf-8?B?dMOp?=':         'Été'
		// « é » coupé entre deux mots
		'=?utf-8?B?w4l0ww==?=\r\n =?utf-8?B?qQ==?=': 'Été'
		'=?windows-1252?Q?10_=80?=':                 '10 €'
		'=?inconnu?Q?abc?=':                         'abc'
		'prix =? bizarre':                           'prix =? bizarre'
		'=?utf-8?B?SmVhbg==?= Dupont':               'Jean Dupont'
	} {
		assert decode_header(raw) == expected
	}
}

fn test_text_parts() {
	assert decode_text('caf=C3=A9 =\r\nnoir=2E\r\n', 'QUOTED-PRINTABLE', 'utf-8') == 'café noir.\n'
	assert decode_text('Y2Fm\r\n6Q==', 'base64', 'iso-8859-1') == 'café'
	assert decode_text('Qm9uam91', 'base64', '') == 'Bonjou'
	assert decode_text('Qm9uam9', 'base64', '') == 'Bonjo'
	assert decode_text('caf\xe9', '8bit', 'utf-8') == 'café', 'jeu annoncé mensonger'
	assert decode_text('a=ZZb=', 'quoted-printable', '') == 'a=ZZb'
	assert decode_text('', 'base64', '') == ''
}

fn test_html_to_text() {
	source := '<html><head><title>x</title><style>p{color:red}</style></head><body>
<!-- caché --><p>Bonjour&nbsp;<b>Zo&eacute;</b>,</p><script>alert("</p>")</script>
<div>Voir <a class="b" href="https://example.com/?a=1&amp;b=2">le site</a> ou <a href="https://example.com/?a=1&amp;b=2">ici</a><br>1 < 2</div>
<ul><li>un</li><li>deux</li></ul><a href="javascript:alert(1)">piège</a><img alt="a > b" src="https://espion.example/x.gif"></body></html>'
	assert html_to_text(source) == 'Bonjour Zoé,

Voir le site [1] ou ici [1]
1 < 2

- un

- deux

piège

Liens :
[1] https://example.com/?a=1&b=2'
}

fn test_broken_html_never_fails() {
	for source in ['', '<', '<a', '<a href', '<a href=', '<a href="x', '<!--', '<script>', '</',
		'<p', '&', '<style>a</styl', 'a<'] {
		html_to_text(source)
	}
}

fn test_large_html_stays_fast() {
	source := '<b>a</b>'.repeat(32 * 1024) // 256 Ko
	start := time.now()
	assert html_to_text(source).len == 32 * 1024
	// Quelques dizaines de ms attendues ; plus de 3 s quand le coût était quadratique.
	assert time.since(start) < time.second
}

fn test_parameters() {
	assert parameter({
		'NAME*0*': "UTF-8''%C3%A9t"
		'name*1*': '%C3%A9'
		'name*2':  '.pdf'
	}, 'name') == 'été.pdf'
	assert parameter({
		'name': '=?UTF-8?Q?=C3=A9t=C3=A9?='
	}, 'name') == 'été'
	assert filename('Content-Type: application/pdf; name="b.pdf"\r\nContent-Disposition: attachment; filename="a; \\"1\\".pdf"\r\n') == 'a; "1".pdf'
	assert filename('Content-Type: text/plain') == ''
}

fn test_stream_decoder() {
	for size in [1, 2, 3, 5, 100] {
		for encoding, sample in {
			'BASE64':           ['Qm9u\r\nam91cg==', 'Bonjour']
			'quoted-printable': ['=C3=A9t=C3=A9=\r\n long\r\n', 'été long\r\n']
			'8bit':             ['brut=41', 'brut=41']
		} {
			mut d := new_stream_decoder(encoding)
			mut out := []u8{}
			for i := 0; i < sample[0].len; i += size {
				out << d.write(sample[0]#[i..i + size])
			}
			out << d.finish()
			assert out.bytestr() == sample[1], '${encoding} par ${size}'
		}
	}
}

fn test_encode_header() {
	assert encode_header('note.txt') == 'note.txt'
	name := 'Compte rendu détaillé de la réunion très animée du comité d’été 🎉.pdf'
	encoded := encode_header(name)
	assert encoded.is_ascii()
	assert encoded.split(' ').all(it.len <= 75)
	assert decode_header(encoded) == name
}
