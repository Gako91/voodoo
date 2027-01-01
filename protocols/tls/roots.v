module tls

import i18n
import net.mbedtls

// system_ca_bundle returns the system's certificate authorities (PEM).
// SSL_CERT_FILE and SSL_CERT_DIR can replace them.
pub fn system_ca_bundle() !string {
	store := mbedtls.probe_system_ca_store()
	if store.state != .available {
		return error(i18n.tr('system root certificates unavailable ({0}) {1}', store.state.str(), store.path))
	}
	return store.pem
}
