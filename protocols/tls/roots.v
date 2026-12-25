module tls

import net.mbedtls

// system_ca_bundle renvoie les autorités de certification du système (PEM).
// SSL_CERT_FILE et SSL_CERT_DIR permettent de les remplacer.
pub fn system_ca_bundle() !string {
	store := mbedtls.probe_system_ca_store()
	if store.state != .available {
		return error('certificats racine du système indisponibles (${store.state}) ${store.path}')
	}
	return store.pem
}
