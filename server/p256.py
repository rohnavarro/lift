"""ECDSA P-256 with SHA-256 (FIPS 186-4) in pure Python, so the server needs no dependency.
It only verifies: the private key never leaves the iPhone, so nothing secret goes through here."""
import hashlib

P = 2**256 - 2**224 + 2**192 + 2**96 - 1
N = 0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551  # the order of G
B = 0x5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b  # y² = x³ - 3x + B
G = (0x6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296,
     0x4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5, 1)
ZERO = (1, 1, 0)  # the point at infinity, in Jacobian coordinates (x = X/Z², y = Y/Z³)


def _double(p):
    x, y, z = p
    delta, gamma = z * z % P, y * y % P
    beta, alpha = x * gamma % P, 3 * (x - delta) * (x + delta) % P
    x3 = (alpha * alpha - 8 * beta) % P
    return x3, (alpha * (4 * beta - x3) - 8 * gamma * gamma) % P, ((y + z) * (y + z) - gamma - delta) % P


def _add(p, q):
    if not p[2]:
        return q
    if not q[2]:
        return p
    z1, z2 = p[2] * p[2] % P, q[2] * q[2] % P
    u1, s1 = p[0] * z2 % P, p[1] * q[2] * z2 % P
    h, r = (q[0] * z1 - u1) % P, (q[1] * p[2] * z1 - s1) % P
    if not h:
        return _double(p) if not r else ZERO
    hh = h * h % P
    hhh, v = h * hh % P, u1 * hh % P
    x3 = (r * r - hhh - 2 * v) % P
    return x3, (r * (v - x3) - s1 * hhh) % P, p[2] * q[2] * h % P


def _sum(a, p, b, q):
    """a·p + b·q, doubling once for both (Shamir's trick)."""
    table = (None, p, q, _add(p, q))
    total = ZERO
    for i in range(max(a.bit_length(), b.bit_length()) - 1, -1, -1):
        total = _double(total)
        if bits := (a >> i & 1) | (b >> i & 1) << 1:
            total = _add(total, table[bits])
    return total


def _affine(p):
    zi = pow(p[2], -1, P)
    return p[0] * zi * zi % P, p[1] * zi * zi * zi % P


def _point(public):
    """The point of an uncompressed x9.63 key (04 ‖ x ‖ y), or None when it isn't one on the curve."""
    if len(public) != 65 or public[0] != 4:
        return None
    x, y = int.from_bytes(public[1:33], "big"), int.from_bytes(public[33:], "big")
    if x >= P or y >= P or (y * y - x * x * x + 3 * x - B) % P:
        return None
    return x, y, 1


def is_public_key(public):
    return _point(public) is not None


def verify(public, message, signature):
    """True if signature (r ‖ s, 32 bytes each) is valid for message under public; False on any malformed input."""
    q = _point(public)
    if q is None or len(signature) != 64:
        return False
    r, s = int.from_bytes(signature[:32], "big"), int.from_bytes(signature[32:], "big")
    if not (0 < r < N and 0 < s < N):
        return False
    w = pow(s, -1, N)
    total = _sum(int.from_bytes(hashlib.sha256(message).digest(), "big") * w % N, G, r * w % N, q)
    return bool(total[2]) and _affine(total)[0] % N == r
