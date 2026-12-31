module ical

// Property est une ligne iCalendar : `NOM;PARAM=x:valeur`.
struct Property {
	name   string
	params map[string]string
	value  string
}

struct Component {
mut:
	name       string
	properties []Property
	children   []Component
}

// parse lit les composants d'un fichier iCalendar (RFC 5545). Les lignes
// illisibles sont ignorées.
fn parse(source string) Component {
	unfolded := source.replace('\r\n', '\n').replace('\n ', '').replace('\n\t', '')
	mut stack := [Component{}]
	for line in unfolded.split('\n') {
		property := parse_line(line) or { continue }
		if property.name == 'BEGIN' {
			stack << Component{
				name: property.value.trim_space().to_upper()
			}
		} else if property.name == 'END' {
			if stack.len > 1 {
				done := stack.pop()
				stack[stack.len - 1].children << done
			}
		} else {
			stack[stack.len - 1].properties << property
		}
	}
	// Un fichier tronqué garde ce qui a été lu.
	for stack.len > 1 {
		done := stack.pop()
		stack[stack.len - 1].children << done
	}
	return stack[0]
}

// split_line sépare le nom et les paramètres, encore bruts, de la valeur.
fn split_line(line string) ?([]string, string) {
	mut quoted := false
	mut cuts := []int{}
	mut end := -1
	for i, c in line {
		if c == `"` {
			quoted = !quoted
		} else if c == `;` && !quoted {
			cuts << i
		} else if c == `:` && !quoted {
			end = i
			break
		}
	}
	if end <= 0 {
		return none
	}
	cuts << end
	mut head := []string{cap: cuts.len}
	mut start := 0
	for cut in cuts {
		head << line[start..cut]
		start = cut + 1
	}
	return head, line[end + 1..]
}

fn parse_line(line string) ?Property {
	head, value := split_line(line)?
	mut params := map[string]string{}
	for field in head[1..] {
		key := field.all_before('=').to_upper()
		text := field.all_after('=').trim('"')
		// « TYPE=work;TYPE=cell » équivaut à « TYPE=work,cell ».
		params[key] = if key in params { params[key] + ',' + text } else { text }
	}
	return Property{
		name:   head[0].to_upper()
		params: params
		value:  value
	}
}

fn (c Component) get(name string) ?Property {
	for p in c.properties {
		if p.name == name {
			return p
		}
	}
	return none
}

fn (c Component) text(name string) string {
	p := c.get(name) or { return '' }
	return unescape(p.value).trim_space()
}

fn unescape(value string) string {
	mut out := []u8{cap: value.len}
	for i := 0; i < value.len; i++ {
		if value[i] == `\\` && i + 1 < value.len {
			i++
			out << if value[i] in [`n`, `N`] { `\n` } else { value[i] }
		} else {
			out << value[i]
		}
	}
	return out.bytestr()
}
