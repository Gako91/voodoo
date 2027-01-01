module markup

import i18n
import time

pub const months = [
	i18n.mark('January'),
	i18n.mark('February'),
	i18n.mark('March'),
	i18n.mark('April'),
	i18n.mark('May'),
	i18n.mark('June'),
	i18n.mark('July'),
	i18n.mark('August'),
	i18n.mark('September'),
	i18n.mark('October'),
	i18n.mark('November'),
	i18n.mark('December'),
]
const short_months = [
	i18n.mark('Jan'),
	i18n.mark('Feb'),
	i18n.mark('Mar'),
	i18n.mark('Apr'),
	i18n.mark('May'),
	i18n.mark('Jun'),
	i18n.mark('Jul'),
	i18n.mark('Aug'),
	i18n.mark('Sep'),
	i18n.mark('Oct'),
	i18n.mark('Nov'),
	i18n.mark('Dec'),
]
const week_days = [
	i18n.mark('Monday'),
	i18n.mark('Tuesday'),
	i18n.mark('Wednesday'),
	i18n.mark('Thursday'),
	i18n.mark('Friday'),
	i18n.mark('Saturday'),
	i18n.mark('Sunday'),
]

// short_date gives the time for today, otherwise the day.
pub fn short_date(t time.Time) string {
	if t.month == 0 {
		return i18n.tr('unknown date')
	}
	now := time.now()
	if t.ymmdd() == now.ymmdd() {
		return t.hhmm()
	}
	day := '${t.day} ${i18n.tr(short_months[t.month - 1])}'
	return if t.year == now.year { day } else { '${day} ${t.year}' }
}

pub fn long_date(t time.Time) string {
	if t.month == 0 {
		return i18n.tr('unknown date')
	}
	return '${i18n.tr(week_days[t.day_of_week() - 1])} ${t.day} ${i18n.tr(months[t.month - 1])} ${t.year}'
}
