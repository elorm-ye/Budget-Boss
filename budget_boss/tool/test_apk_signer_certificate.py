import unittest
from apk_signer_certificate import signed_certificate

CERT = "a" * 64
OTHER = "b" * 64

class TestSignerCertificate(unittest.TestCase):
    def test_legacy_output(self):
        self.assertEqual(signed_certificate(
            f"Verifies\nNumber of signers: 1\nSigner #1 certificate SHA-256 digest: {CERT}\n"
        ), CERT)

    def test_new_output(self):
        self.assertEqual(signed_certificate(
            f"Verifies\nNumber of signers: 1\nV3.0 Signer: certificate SHA-256 digest: {CERT}\n"
            f"V3.0 Signer: public key SHA-256 digest: {OTHER}\n"
        ), CERT)

    def test_v2_and_duplicate_matching_scheme(self):
        self.assertEqual(signed_certificate(
            f"Number of signers: 1\nV2 Signer: certificate SHA-256 digest: {CERT.upper()}\n"
            f"V3.0 Signer #1: certificate SHA-256 digest: {CERT}\n"
        ), CERT)

    def test_multi_signer_or_mismatch_rejected(self):
        for output in [
            f"Number of signers: 1\nSigner #1 certificate DN: CN=Android Debug,O=Android,C=US\nSigner #1 certificate SHA-256 digest: {CERT}\n",
            f"Number of signers: 2\nSigner #1 certificate SHA-256 digest: {CERT}\n",
            f"Number of signers: 1\nV2 Signer: certificate SHA-256 digest: {CERT}\nV3.0 Signer: certificate SHA-256 digest: {OTHER}\n",
            f"Number of signers: 1\nV3.0 Signer: public key SHA-256 digest: {CERT}\n",
            f"Signer #1 certificate SHA-256 digest: {CERT}\n",
        ]:
            with self.assertRaises(ValueError):
                signed_certificate(output)

if __name__ == "__main__":
    unittest.main()
