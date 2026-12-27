module caldav

import encoding.xml

// local_name retire le préfixe d'espace de noms, que chaque serveur choisit.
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

// descend suit un chemin de balises et renvoie la première qui convient.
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

// Resource est un élément d'une réponse 207, avec ses propriétés accordées.
struct Resource {
	href  string
	props xml.XMLNode
}

fn parse_multistatus(body string) ![]Resource {
	doc := xml.XMLDocument.from_string(body) or {
		return error('réponse illisible du serveur')
	}
	if local_name(doc.root) != 'multistatus' {
		return error("cette adresse n'est pas celle d'un serveur CalDAV ou CardDAV")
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
