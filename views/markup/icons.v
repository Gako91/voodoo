module markup

// Tracés 24×24, au trait : ils suivent la couleur et la taille du texte.
const icon_paths = {
	'mail':      '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m3 8 9 6 9-6"/>'
	'unread':    '<path d="M13 5H5a2 2 0 0 0-2 2v10a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-6M3 8l9 6 4-2.500"/><circle cx="19" cy="6" r="3" fill="currentColor"/>'
	'calendar':  '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/>'
	'contacts':  '<circle cx="12" cy="8" r="4"/><path d="M4 21c0-4 3.6-6 8-6s8 2 8 6"/>'
	'settings':  '<path d="M4 7h9M19 7h1M4 17h1M11 17h9"/><circle cx="16" cy="7" r="3"/><circle cx="8" cy="17" r="3"/>'
	'edit':      '<path d="M4 20h4L19 9l-4-4L4 16zM13 7l4 4"/>'
	'inbox':     '<path d="M3 13 6 5h12l3 8v6H3zM3 13h5l1.500 3h5L16 13h5"/>'
	'sent':      '<path d="M21 3 10 14M21 3l-7 18-4-7-7-4z"/>'
	'drafts':    '<path d="M6 3h8l5 5v13H6zM14 3v5h5M9 13h6M9 17h4"/>'
	'archive':   '<path d="M3 5h18v4H3zM5 9v11h14V9M10 13h4"/>'
	'trash':     '<path d="M4 7h16M9 7V4h6v3M6 7l1 14h10l1-14M10 11v6M14 11v6"/>'
	'spam':      '<path d="M8 3h8l5 5v8l-5 5H8l-5-5V8zM12 8v5M12 16v.500"/>'
	'custom':    '<path d="M3 6h6l2 2h10v11H3z"/>'
	'refresh':   '<path d="M20 11a8 8 0 0 0-14.500-4L3 10M3 4v6h6M4 13a8 8 0 0 0 14.500 4l2.500-3M21 20v-6h-6"/>'
	'download':  '<path d="M12 4v11M7 11l5 5 5-5M4 20h16"/>'
	'attach':    '<path d="m20 11-8.500 8.500a5 5 0 0 1-7-7L13 4a3.300 3.300 0 0 1 4.700 4.700l-8.500 8.500a1.700 1.700 0 0 1-2.400-2.400L14.500 7"/>'
	'search':    '<circle cx="11" cy="11" r="6"/><path d="m16 16 5 5"/>'
	'plus':      '<path d="M12 5v14M5 12h14"/>'
	'down':      '<path d="m6 9 6 6 6-6"/>'
	'close':     '<path d="M6 6l12 12M18 6 6 18"/>'
	'left':      '<path d="m15 5-7 7 7 7"/>'
	'right':     '<path d="m9 5 7 7-7 7"/>'
	'reply':     '<path d="M10 5 4 11l6 6M4 11h9c4 0 7 2 7 7"/>'
	'reply-all': '<path d="M8 5 2 11l6 6M13 5l-6 6 6 6M7 11h7c4 0 7 2 7 7"/>'
	'forward':   '<path d="m14 5 6 6-6 6M20 11h-9c-4 0-7 2-7 7"/>'
	'phone':     '<path d="M5 3h4l2 5-2.500 2a12 12 0 0 0 5.500 5.500l2-2.500 5 2v4c0 1-1 2-2 2C10.500 21 3 13.500 3 5c0-1 1-2 2-2z"/>'
	'place':     '<path d="M12 21s7-6.500 7-11.500a7 7 0 0 0-14 0C5 14.500 12 21 12 21z"/><circle cx="12" cy="9.500" r="2.500"/>'
}

// icon renvoie une icône décorative : le bouton doit porter son propre libellé.
pub fn icon(name string) string {
	return '<svg class="icon" viewBox="0 0 24 24" aria-hidden="true">${icon_paths[name]}</svg>'
}
