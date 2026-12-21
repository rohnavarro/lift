"""RFC 8032 Ed25519 in pure Python, so the server needs no dependency.
A program on the PC can copy this file to check receipts."""
import hashlib

P = 2**255 - 19
L = 2**252 + 27742317777372353535851937790883648493
D = -121665 * pow(121666, P - 2, P) % P
I = pow(2, (P - 1) // 4, P)


def _h(data):
    return int.from_bytes(hashlib.sha512(data).digest(), "little")


def _add(p, q):
    """Add two points in extended coordinates (X, Y, Z, T)."""
    a, b = (p[1] - p[0]) * (q[1] - q[0]) % P, (p[1] + p[0]) * (q[1] + q[0]) % P
    c, d = 2 * p[3] * q[3] * D % P, 2 * p[2] * q[2] % P
    e, f, g, h = b - a, d - c, d + c, b + a
    return (e * f % P, g * h % P, f * g % P, e * h % P)


def _mul(s, p):
    q = (0, 1, 1, 0)
    while s:
        if s & 1:
            q = _add(q, p)
        p = _add(p, p)
        s >>= 1
    return q


def _equal(p, q):
    return (p[0] * q[2] - q[0] * p[2]) % P == 0 and (p[1] * q[2] - q[1] * p[2]) % P == 0


def _x(y, sign):
    xx = (y * y - 1) * pow(D * y * y + 1, P - 2, P) % P
    x = pow(xx, (P + 3) // 8, P)
    if (x * x - xx) % P:
        x = x * I % P
    if (x * x - xx) % P or (x == 0 and sign):
        return None
    return P - x if x & 1 != sign else x


_BY = 4 * pow(5, P - 2, P) % P
_BX = _x(_BY, 0)
B = (_BX, _BY, 1, _BX * _BY % P)


def _compress(p):
    zi = pow(p[2], P - 2, P)
    x, y = p[0] * zi % P, p[1] * zi % P
    return (y | (x & 1) << 255).to_bytes(32, "little")


def _decompress(s):
    y = int.from_bytes(s, "little")
    sign, y = y >> 255, y & (1 << 255) - 1
    x = _x(y, sign) if y < P else None
    return None if x is None else (x, y, 1, x * y % P)


def _expand(seed):
    digest = hashlib.sha512(seed).digest()
    a = int.from_bytes(digest[:32], "little")
    a &= (1 << 254) - 8
    return a | 1 << 254, digest[32:]


def public_key(seed):
    """32-byte public key from a 32-byte private seed."""
    return _compress(_mul(_expand(seed)[0], B))


# shortcut: not constant time; fine because the server only signs its own receipts, a few a day. Use a vetted library if it ever signs what others send.
def sign(seed, message):
    """64-byte signature of message."""
    a, prefix = _expand(seed)
    pub = _compress(_mul(a, B))
    r = _h(prefix + message) % L
    rs = _compress(_mul(r, B))
    s = (r + _h(rs + pub + message) * a) % L
    return rs + s.to_bytes(32, "little")


def verify(public, message, signature):
    """True if signature is valid for message under public; False on any malformed input."""
    if len(public) != 32 or len(signature) != 64:
        return False
    a, r = _decompress(public), _decompress(signature[:32])
    s = int.from_bytes(signature[32:], "little")
    if a is None or r is None or s >= L:
        return False
    k = _h(signature[:32] + public + message) % L
    return _equal(_mul(s, B), _add(r, _mul(k, a)))
