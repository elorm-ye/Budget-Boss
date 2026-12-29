"""Extract the verified single signer certificate from Android build-tools output."""
import re
import sys

CERT_LINE = re.compile(
    r"^(?:Signer #\d+|V\d+(?:\.\d+)* Signer(?: #\d+)?):?"
    r" certificate SHA-256 digest: ([0-9a-fA-F]{64})$"
)

def signed_certificate(output: str) -> str:
    if re.search(r"certificate DN:.*CN\s*=\s*Android Debug", output, re.I):
        raise ValueError("Development signing certificate")
    lines = output.splitlines()
    counts = [line.strip() for line in lines if line.strip().startswith("Number of signers:")]
    if counts != ["Number of signers: 1"]:
        raise ValueError("Expected exactly one APK signer")
    certs = {
        match.group(1).lower()
        for line in lines
        if (match := CERT_LINE.fullmatch(line.strip())) is not None
    }
    if len(certs) != 1:
        raise ValueError("Expected one unique verified signer certificate")
    return certs.pop()

if __name__ == "__main__":
    try:
        print(signed_certificate(sys.stdin.read()))
    except ValueError as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(1)
