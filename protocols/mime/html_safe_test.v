module mime

fn clean(source string) string {
	return sanitize_html(source, false).html
}

fn test_layout_is_kept() {
	source := '<table width="600" bgcolor=#fff><tr><td style="color:red" align=center><b>Été</b> &amp; 1 &lt; 2<br></td></tr></table>'
	assert clean(source) == '<table width="600" bgcolor="#fff"><tr><td style="color:red" align="center"><b>Été</b> &amp; 1 &lt; 2<br></td></tr></table>'
	assert clean('<head><title>x</title><style><!-- p > a {color:red} --></style></head><body bgcolor="red"><p>a</p></body></html>') == '<style> p > a {color:red} </style><body bgcolor="red"><p>a</p>'
	assert clean('3 < 4 > 2') == '3 &lt; 4 &gt; 2'
}

fn test_nothing_active_survives() {
	for source, expected in {
		'<script>alert(1)</script>a':                        'a'
		'<SCRIPT src=x>b':                                   ''
		'<img src=x onerror=alert(1)>':                      '<img>'
		'<img/onerror="alert(1)"/alt=x>':                    '<img alt="x">'
		'<p title="a&quot; onclick=&quot;b">c</p>':          '<p title="a&quot; onclick=&quot;b">c</p>'
		'<svg><style><img src=x onerror=alert(1)></svg>a':   'a'
		'<svg>a':                                            'a'
		'<style></style ><img src=x onerror=1></style>a':    '<style></style><img></style>a'.replace('</style>a', 'a')
		'<iframe srcdoc="<script>1</script>"></iframe>a':    'a'
		'<form action=x><input name=y><button>b</button>':   'b'
		'<base href="//x"><meta http-equiv=refresh><link>a': 'a'
		'<!--><img onerror=1>-->a':                          'a'
		'<!doctype html><?php ?>a':                          'a'
		'<p data-event="btn_delete_mail">a</p>':             '<p>a</p>'
		'<p a=1':                                            '<p>'
	} {
		assert clean(source) == expected, source
	}
}

fn test_links() {
	for url in ['javascript:alert(1)', ' java\nscript:alert(1)', '&#106;avascript:alert(1)',
		'data:text/html,x', 'vbscript:x', 'file:///etc/passwd', 'vulpi://app/index.html', '#top',
		'relative', '\x01javascript:x'] {
		assert clean('<a href="${url}">a</a>') == '<a>a</a>', url
	}
	assert clean('<a href="https://x.fr/?a=1&amp;b=2">a</a>') == '<a href="https://x.fr/?a=1&amp;b=2" target="_blank" rel="noreferrer" title="https://x.fr/?a=1&amp;b=2">a</a>'
	assert clean('<a title="t" href="MAILTO:a@b.fr">a</a>').contains('href="MAILTO:a@b.fr"')
}

fn test_remote_images_are_shown_only_on_demand() {
	source := '<img src="http://x.fr/a.png" width=100><img src="//x.fr/b.png"><img src="https://x.fr/tracker.gif" width="1" height="1"><td background="https://x.fr/c.png"><p style="background:url( \'https://x.fr/d.png\')"><style>a{background:URL(//x.fr/e)}</style><img src="data:image/png;base64,AAAA"><img src="data:image/svg+xml;base64,AAAA"><img src="cid:missing">'
	hidden := sanitize_html(source, false)
	assert hidden.blocked == 5
	assert !hidden.html.contains('x.fr')
	assert hidden.html.contains('src="data:image/png;base64,AAAA"')
	assert !hidden.html.contains('svg') && !hidden.html.contains('cid:')
	shown := sanitize_html(source, true)
	assert shown.blocked == 0
	assert shown.html.contains('src="https://x.fr/a.png"') && shown.html.contains('src="https://x.fr/b.png"')
	assert shown.html.contains('background="https://x.fr/c.png"')
	assert !shown.html.contains('tracker.gif'), 'a spy pixel serves no other purpose'
	assert !shown.html.contains('http://')
}

fn test_large_or_broken_messages_stay_fast() {
	for source in ['<svg>', '<', '<!--', '<a href=', '<style>', '</', '<p "', "<p a='", 'url(',
		'<title>', '&', '<img src="data:image/png;base64,'] {
		sanitize_html(source.repeat(1024 * 1024 / source.len), false)
	}
}
