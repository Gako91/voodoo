module mail

import protocols.mime

// Default styles: many messages assume a white background.
const message_css = 'html{color-scheme:light;background:#fff;color:#15181e;font:14px/1.5 system-ui,sans-serif;overflow-wrap:anywhere}body{margin:0;padding:12px;height:auto!important}img{max-width:100%;object-fit:contain}pre{white-space:pre-wrap}blockquote{margin:0 0 0 8px;padding-left:12px;border-left:2px solid #c3cad6}'

// MessageDocument is the complete page to write into the isolated frame.
pub struct MessageDocument {
pub:
	html    string
	blocked int // remote images not shown
}

// render_message_document protects in three ways: the message is rewritten without
// anything active, its policy allows neither scripts nor requests, and the frame that
// receives it forbids scripts.
pub fn render_message_document(source string, remote_images bool) MessageDocument {
	safe := mime.sanitize_html(source, remote_images)
	images := if remote_images { 'data: https:' } else { 'data:' }
	return MessageDocument{
		html:    '<!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src \'none\'; style-src \'unsafe-inline\'; img-src ${images}"><meta name="referrer" content="no-referrer"><style>${message_css}</style></head><body>${safe.html}</body></html>'
		blocked: safe.blocked
	}
}
