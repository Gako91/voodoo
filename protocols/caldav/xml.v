module caldav

import encoding.xml
import i18n

// local_name removes the namespace prefix, which each server chooses.
fn local_name(node xml.XMLNode) string {
	return node.name.all_after_last(':')
}

fn children(node xml.XMLNode, name string) []xml.XMLNode {
	mut found := []xml.XMLNode{}
	for child in node.children {
		if child is xml.XMLNode {
			if local_name(child) == name {
				found << child
			}
		}
	}
	return found
}

// descend follows a path of tags and returns the first match.
fn descend(node xml.XMLNode, path ...string) ?xml.XMLNode {
	mut current := node
	for name in path {
		current = children(current, name)[0] or { return none }
	}
	return current
}

fn text(node xml.XMLNode) string {
	mut out := ''
	for child in node.children {
		if child is string {
			out += child
		} else if child is xml.XMLCData {
			out += child.text
		}
	}
	return out
}

fn text_at(node xml.XMLNode, path ...string) string {
	found := descend(node, ...path) or { return '' }
	return text(found).trim_space()
}

// Resource is an item of a 207 response, with the properties it was granted.
struct Resource {
	href  string
	props xml.XMLNode
}

fn parse_multistatus(body string) ![]Resource {
	doc := xml.XMLDocument.from_string(body) or {
		return error(i18n.tr('unreadable response from the server'))
	}
	if local_name(doc.root) != 'multistatus' {
		return error(i18n.tr('this address does not belong to a CalDAV or CardDAV server'))
	}
	mut resources := []Resource{}
	for response in children(doc.root, 'response') {
		mut granted := []xml.XMLNodeContents{}
		for propstat in children(response, 'propstat') {
			status := text_at(propstat, 'status')
			if status == '' || status.contains(' 200') {
				if prop := descend(propstat, 'prop') {
					granted << prop.children
				}
			}
		}
		resources << Resource{
			href:  text_at(response, 'href')
			props: xml.XMLNode{
				name:     'prop'
				children: granted
			}
		}
	}
	return resources
}
