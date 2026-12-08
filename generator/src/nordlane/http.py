"""HTTP downloads that verify certificates with the operating system's trust store.

Python's default check builds the certificate chain with OpenSSL from a copy of the
system's root certificates. Windows adds newer roots on demand, which OpenSSL cannot
do, so valid certificates from new authorities can fail with "certificate has expired".
truststore lets the operating system verify the certificate, as browsers and curl do.
"""

import ssl
import urllib.request

import truststore

_CONTEXT = truststore.SSLContext(ssl.PROTOCOL_TLS_CLIENT)


def open_url(url: str, timeout: int = 120):
    return urllib.request.urlopen(url, timeout=timeout, context=_CONTEXT)
