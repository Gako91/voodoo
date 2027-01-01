Copy of V's `net.imap` module (commit a98c06c657, MIT license attached).

Exchange and Outlook depart from the standard on two points that `net.imap`
refuses, which blocks all syncing. Changes, in `response.v`:

- a space is allowed between two addresses (`read_address_list`);
- `NIL` is allowed for the encoding and for a parameter's value (`read_body_structure`,
  `read_param_list`).

In `imap.v`, `uid_search_literals` searches for accented words, which `uid_search`
cannot send.

`decoder_over`, only used by the tests, moved from `wire.v` to `exchange_test.v`.

To be removed if V offers all this one day: just replace
`import protocols.netimap` with `import net.imap as netimap`.
