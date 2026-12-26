Copie du module `net.imap` de V (commit a98c06c657, licence MIT ci-jointe).

Exchange et Outlook ne suivent pas la norme sur deux points que `net.imap`
refuse, ce qui bloque toute la réception. Seuls changements, dans `response.v` :

- une espace est admise entre deux adresses (`read_address_list`) ;
- `NIL` est admis pour l'encodage et la valeur d'un paramètre (`read_body_structure`,
  `read_param_list`).

À supprimer si V les accepte un jour : il suffira de remplacer
`import protocols.netimap` par `import net.imap as netimap`.
