"""Narrow HTTP URL equivalence for effect validation, never authorization."""
from urllib.parse import urlsplit, urlunsplit


def canonical_http(value):
    try:
        if any(ord(char) <= 32 or ord(char) == 127 for char in value):
            return None
        parts = urlsplit(value)
        scheme = parts.scheme.lower()
        host = parts.hostname
        if scheme not in ('http', 'https') or not host or parts.username or parts.password:
            return None
        port = parts.port
        host = host.lower()
        if ':' in host:
            host = '[' + host + ']'
        if port is not None and port != (443 if scheme == 'https' else 80):
            host += ':' + str(port)
        return urlunsplit((scheme, host, parts.path or '/', parts.query, parts.fragment))
    except ValueError:
        return None
