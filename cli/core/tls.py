"""Encrypted connections, with a check of the server's certificate."""
import ssl

import certifi
import urllib3


def ssl_context() -> ssl.SSLContext:
    """Trusts the certificates of the system and those that come with certifi.

    The system alone is not enough: small containers have no certificates, and the packaged binary looks for them
    where they were on the computer that built it. SSL_CERT_FILE adds a certificate of your own.
    """
    context = ssl.create_default_context()
    context.load_verify_locations(certifi.where())
    return context


def https_pool() -> urllib3.PoolManager:
    return urllib3.PoolManager(ssl_context=ssl_context(), cert_reqs="CERT_REQUIRED")


def certificate_problem(url: str, error: Exception) -> str:
    """What to tell the user when the certificate of the server at url is not accepted."""
    return (
        f"No secure connection to {url}: {error}\n"
        "If the server uses a certificate of its own, set SSL_CERT_FILE to a file with that certificate."
    )
