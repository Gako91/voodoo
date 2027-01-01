module domain

fn test_replies_join_the_thread() {
	id, references := Email{
		message_id:  '<b@x>'
		in_reply_to: '<a@x>'
	}.thread()
	assert id == '<b@x>'
	assert references == ['<a@x>', '<b@x>']

	// An ambiguous previous message is ignored, a lone message starts the thread.
	_, alone := Email{
		message_id:  '<b@x>'
		in_reply_to: '<a@x><c@x>'
	}.thread()
	assert alone == ['<b@x>']
	_, known := Email{
		message_id: '<c@x>'
		references: ['<a@x>', '<b@x>']
	}.thread()
	assert known == ['<a@x>', '<b@x>', '<c@x>']
	none_id, nothing := Email{
		message_id: 'unreadable'
	}.thread()
	assert none_id == '' && nothing.len == 0
}

fn test_message_ids_cannot_carry_headers() {
	assert is_message_id('<a.b+c@x-y.fr>')
	for text in ['', '<>', 'a@x', '<a@x', '<a@x>\r\nBcc: z@x', '<a b@x>', '<a@x><b@x>', '<é@x>',
		'<${'a'.repeat(1000)}>'] {
		assert !is_message_id(text), text
	}
	assert message_ids('Message from Zoé <a@x>\r\n <b@x>, z') == ['<a@x>', '<b@x>']
}
