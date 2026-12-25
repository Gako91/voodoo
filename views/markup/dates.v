module markup

import time

pub const months = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août',
	'septembre', 'octobre', 'novembre', 'décembre']
const short_months = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.',
	'oct.', 'nov.', 'déc.']
const week_days = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche']

// short_date donne l'heure pour aujourd'hui, sinon le jour.
pub fn short_date(t time.Time) string {
	if t.month == 0 {
		return 'date inconnue'
	}
	now := time.now()
	if t.ymmdd() == now.ymmdd() {
		return t.hhmm()
	}
	day := '${t.day} ${short_months[t.month - 1]}'
	return if t.year == now.year { day } else { '${day} ${t.year}' }
}

pub fn long_date(t time.Time) string {
	if t.month == 0 {
		return 'date inconnue'
	}
	return '${week_days[t.day_of_week() - 1]} ${t.day} ${months[t.month - 1]} ${t.year}'
}
