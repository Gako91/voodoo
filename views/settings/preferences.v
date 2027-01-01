module settings

import app
import i18n

const shortcuts = [
	['N', i18n.mark('New message')],
	[i18n.mark('1 to 4'), i18n.mark('Switch section')],
	['/', i18n.mark('Filter the list, then Enter to search everywhere')],
	['↑ ↓', i18n.mark('Browse the list')],
	['R', i18n.mark('Reply')],
	['A', i18n.mark('Reply all')],
	['F', i18n.mark('Forward')],
	[i18n.mark('Del'), i18n.mark('Delete the message')],
	['F5', i18n.mark('Refresh mail')],
	[i18n.mark('Ctrl Enter'), i18n.mark('Send or save')],
	[i18n.mark('Esc'), i18n.mark('Close the message or the form')],
]

pub fn render_preferences(state app.AppState) string {
	mut out := '<section><header><h2>${i18n.tr('Appearance')}</h2></header><div class="segments" role="group" aria-label="${i18n.tr('Theme')}">'
	for value, label in {
		'system': i18n.tr('System')
		'light':  i18n.tr('Light')
		'dark':   i18n.tr('Dark')
	} {
		out += '<button id="theme_${value}" data-event="theme_${value}" aria-pressed="${value == state.theme.str()}">${label}</button>'
	}
	out += '</div></section><section><header><h2>${i18n.tr('Language')}</h2></header><div class="segments" role="group" aria-label="${i18n.tr('Language')}">'
	out += '<button id="language_system" data-event="language_system" aria-pressed="${state.language == ''}">${i18n.tr('System')}</button>'
	for language in i18n.languages {
		out += '<button id="language_${language.code}" data-event="language_${language.code}" aria-pressed="${state.language == language.code}">${language.name}</button>'
	}
	out += '</div></section><section><header><h2>${i18n.tr('Notifications')}</h2></header><div class="stack"><p class="muted">${i18n.tr('Announce each new message, with its sender and subject.')}</p><div class="segments" role="group" aria-label="${i18n.tr('Notifications')}">'
	for value, label in {
		'on':  i18n.tr('On')
		'off': i18n.tr('Off')
	} {
		out += '<button id="notify_${value}" data-event="notify_${value}" aria-pressed="${(value == 'on') == state.notifies}">${label}</button>'
	}
	out += '</div></div></section><section><header><h2>${i18n.tr('Keyboard shortcuts')}</h2></header><dl class="keys">'
	for shortcut in shortcuts {
		out += '<div><dt><kbd>${i18n.tr(shortcut[0])}</kbd></dt><dd>${i18n.tr(shortcut[1])}</dd></div>'
	}
	return out +
		'</dl></section><section><header><h2>${i18n.tr('Guided tour')}</h2><button class="btn" id="btn_tour" data-event="btn_tour">${i18n.tr('Launch')}</button></header><p class="muted">${i18n.tr('The main features, shown on fictional messages.')}</p></section>'
}
