import unittest

import p256

# RFC 6979 appendix A.2.5 (P-256, SHA-256): the key, then (message, r, s).
PUBLIC = bytes.fromhex(
    "04"
    "60fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29fb6"
    "7903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299")
VECTORS = [
    (b"sample", "efd48b2aacb6a8fd1140dd9cd45e81d69d2c877b56aaf991c34d0ea84eaf3716"
                "f7cb1c942d657c41d436c7a1b6e29f65f3e900dbb9aff4064dc4ab2f843acda8"),
    (b"test", "f1abb023518351cd71d881567b1ea663ed3efcf6c5132b354f28d3b0b7d38367"
              "019f4113742a2b14bd25926b49c649155f267e60d3814b4c0cc84250e46f0083"),
]


class P256Test(unittest.TestCase):
    def test_vectors(self):
        for message, signature in VECTORS:
            self.assertTrue(p256.verify(PUBLIC, message, bytes.fromhex(signature)), message)

    def test_refuses_what_was_tampered_with(self):
        message, signature = VECTORS[0][0], bytes.fromhex(VECTORS[0][1])
        r, s = signature[:32], signature[32:]
        zero, order = bytes(32), p256.N.to_bytes(32, "big")
        for bad in (bytes([r[0] ^ 1]) + r[1:] + s, r + s[:-1] + bytes([s[-1] ^ 1]), s + r, zero + s, r + zero,
                    order + s, r + order, signature[:63], signature + b"\0"):
            self.assertFalse(p256.verify(PUBLIC, message, bad), bad.hex())
        self.assertFalse(p256.verify(PUBLIC, b"samplf", signature))

    def test_refuses_a_key_off_the_curve(self):
        message, signature = VECTORS[0][0], bytes.fromhex(VECTORS[0][1])
        for bad in (PUBLIC[:-1] + bytes([PUBLIC[-1] ^ 1]), b"\x04" + bytes(64), b"\x02" + PUBLIC[1:],
                    b"\x04" + p256.P.to_bytes(32, "big") + PUBLIC[33:], PUBLIC[:33], b""):
            self.assertFalse(p256.is_public_key(bad), bad.hex())
            self.assertFalse(p256.verify(bad, message, signature))
        self.assertTrue(p256.is_public_key(PUBLIC))

    def test_adding_a_point_to_itself_and_to_its_opposite(self):
        opposite = (p256.G[0], p256.P - p256.G[1], 1)
        self.assertEqual(p256._add(p256.G, opposite), p256.ZERO)
        self.assertEqual(p256._affine(p256._add(p256.G, p256.G)), p256._affine(p256._double(p256.G)))
        self.assertEqual(p256._sum(p256.N, p256.G, 0, p256.G)[2], 0)


if __name__ == "__main__":
    unittest.main()
