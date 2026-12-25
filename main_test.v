module main

fn test_empty_error_is_not_a_success() {
	assert reason(error('')) == 'connexion interrompue'
	assert reason(error('panne')) == 'panne'
}
