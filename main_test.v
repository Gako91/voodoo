module main

fn test_empty_error_is_not_a_success() {
	assert reason(error('')) == 'connection interrupted'
	assert reason(error('failure')) == 'failure'
}
