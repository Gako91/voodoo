module domain

// search_words découpe une recherche ; un signe isolé n'est pas un mot.
pub fn search_words(text string) []string {
	mut words := []string{}
	for word in text.bytes().map(if it < 32 || it == 127 { u8(` `) } else { it }).bytestr().fields() {
		if word.bytes().any(it.is_alnum() || it >= 128) && word !in words {
			words << word
		}
	}
	return words
}

// FoundMailbox est ce qu'une recherche sur le serveur apprend sur un dossier.
pub struct FoundMailbox {
pub:
	folder       Folder
	uid_validity u32
	checked      []u32 // messages déjà trouvés ainsi, dont l'état a été relu
	flags        []MessageFlags
	emails       []Email // trouvés, encore inconnus
	matches      []u32   // tous ceux que le serveur a trouvés, présents dans Voodoo
	has_more     bool    // d'autres résultats restent à lire
}

pub struct FoundMail {
pub:
	account_id string
	source     ServerConfig
	mailboxes  []FoundMailbox
	has_more   bool
	failures   []string
}
