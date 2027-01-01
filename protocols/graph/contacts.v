module graph

import domain
import i18n
import json2
import net.http

const contact_fields = 'id,givenName,surname,middleName,nickName,displayName,companyName,jobTitle,personalNotes,emailAddresses,mobilePhone,businessPhones,homePhones,businessAddress,homeAddress,otherAddress'

struct Folder {
	id string
}

struct EmailAddress {
	address string
}

struct PostalAddress {
	street      string
	city        string
	state       string
	postal_code string @[json: postalCode]
	country     string @[json: countryOrRegion]
}

struct RemoteContact {
	id               string
	given_name       string @[json: givenName]
	surname          string
	middle_name      string         @[json: middleName]
	nickname         string         @[json: nickName]
	display_name     string         @[json: displayName]
	company          string         @[json: companyName]
	job_title        string         @[json: jobTitle]
	notes            string         @[json: personalNotes]
	emails           []EmailAddress @[json: emailAddresses]
	mobile           string         @[json: mobilePhone]
	business_phones  []string       @[json: businessPhones]
	home_phones      []string       @[json: homePhones]
	business_address PostalAddress  @[json: businessAddress]
	home_address     PostalAddress  @[json: homeAddress]
	other_address    PostalAddress  @[json: otherAddress]
}

// fetch_contacts reads the main folder, then those the user created.
pub fn (c Client) fetch_contacts(account_id string) ![]domain.Contact {
	query := '?$' + 'select=${contact_fields}&$' + 'top=250'
	mut found := c.list[RemoteContact]('/contacts${query}')!
	for folder in c.list[Folder]('/contactFolders?$' + 'select=id&$' + 'top=100')! {
		found << c.list[RemoteContact]('/contactFolders/${segment(folder.id)}/contacts${query}')!
	}
	mut seen := map[string]bool{}
	mut contacts := []domain.Contact{cap: found.len}
	for remote in found {
		if remote.id !in seen {
			seen[remote.id] = true
			contacts << remote.contact(account_id)
		}
	}
	return contacts
}

fn (r RemoteContact) contact(account_id string) domain.Contact {
	mut contact := domain.Contact{
		id:           '${account_id}|${r.id}'
		account_id:   account_id
		first_name:   line(r.given_name)
		last_name:    line(r.surname)
		middle_name:  line(r.middle_name)
		nickname:     line(r.nickname)
		organization: line(r.company)
		job_title:    line(r.job_title)
		notes:        text(r.notes)
	}
	if contact.first_name == '' && contact.last_name == '' && contact.organization == '' {
		contact.first_name = line(r.display_name)
	}
	for email in r.emails {
		if email.address.trim_space() != '' {
			contact.emails << domain.ContactEmail{
				address: line(email.address)
			}
		}
	}
	for label, numbers in {
		domain.phone_mobile: [r.mobile]
		domain.phone_work:   r.business_phones
		domain.phone_home:   r.home_phones
	} {
		for number in numbers {
			if number.trim_space() != '' {
				contact.phone_numbers << domain.PhoneNumber{
					label:  label
					number: line(number)
				}
			}
		}
	}
	for label, address in {
		domain.phone_work:  r.business_address
		domain.phone_home:  r.home_address
		domain.label_other: r.other_address
	} {
		if address != PostalAddress{} {
			contact.addresses << domain.Address{
				label:       label
				street:      text(address.street)
				city:        line(address.city)
				state:       line(address.state)
				postal_code: line(address.postal_code)
				country:     line(address.country)
			}
		}
	}
	return contact
}

// save_contact creates the contact or sends only its changes.
pub fn (c Client) save_contact(before domain.Contact, contact domain.Contact) !domain.Contact {
	fields := contact_changes(before, contact)!
	if fields.len == 0 {
		return contact
	}
	method, path := if before.id == '' {
		http.Method.post, '/contacts'
	} else {
		http.Method.patch, '/contacts/${segment(contact.id)}'
	}
	body := c.request(method, c.base + path, json2.encode(fields))!
	remote := json2.decode[RemoteContact](body) or {
		return error(i18n.tr('response from Outlook not understood'))
	}
	return remote.contact(contact.account_id)
}

pub fn (c Client) delete_contact(contact domain.Contact) ! {
	c.remove('/contacts/${segment(contact.id)}')!
}

fn contact_changes(before domain.Contact, contact domain.Contact) !map[string]json2.Any {
	mut fields := map[string]json2.Any{}
	for name, values in {
		'givenName':     [before.first_name, contact.first_name]
		'surname':       [before.last_name, contact.last_name]
		'companyName':   [before.organization, contact.organization]
		'jobTitle':      [before.job_title, contact.job_title]
		'personalNotes': [before.notes, contact.notes]
	} {
		if values[0] != values[1] {
			fields[name] = json2.Any(values[1])
		}
	}
	if contact.emails.map(it.address) != before.emails.map(it.address) {
		fields['emailAddresses'] = json2.Any(contact.emails.map(json2.Any({
			'address': json2.Any(it.address)
			'name':    json2.Any(contact.full_name())
		})))
	}
	if contact.phone_numbers != before.phone_numbers {
		mut mobile := []string{}
		mut work := []json2.Any{}
		mut home := []json2.Any{}
		for phone in contact.phone_numbers {
			match phone.label {
				domain.phone_work { work << json2.Any(phone.number) }
				domain.phone_home { home << json2.Any(phone.number) }
				else { mobile << phone.number }
			}
		}
		if mobile.len > 1 {
			return error(i18n.tr('Outlook only accepts one mobile number'))
		}
		fields['mobilePhone'] = json2.Any(mobile[0] or { '' })
		fields['businessPhones'] = json2.Any(work)
		fields['homePhones'] = json2.Any(home)
	}
	return fields
}
