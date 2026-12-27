Copie du module `net.imap` de V (commit a98c06c657, licence MIT ci-jointe).

Exchange et Outlook ne suivent pas la norme sur deux points que `net.imap`
refuse, ce qui bloque toute la réception. Changements, dans `response.v` :

- une espace est admise entre deux adresses (`read_address_list`) ;
- `NIL` est admis pour l'encodage et la valeur d'un paramètre (`read_body_structure`,
  `read_param_list`).

Dans `imap.v`, `uid_search_literals` cherche des mots accentués, que `uid_search`
ne peut pas transmettre.

`decoder_over`, qui ne sert qu'aux tests, est passée de `wire.v` à `exchange_test.v`.

À supprimer si V offre tout cela un jour : il suffira de remplacer
`import protocols.netimap` par `import net.imap as netimap`.
