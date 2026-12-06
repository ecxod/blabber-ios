package engine

import (
	"bytes"
	"os"
	"os/exec"
	"strings"
	"testing"

	"github.com/ProtonMail/gopenpgp/v3/crypto"
)

func TestPublicKeyCollectionsPreserveEveryKey(t *testing.T) {
	alice := call(t, Request{Operation: "generate", Account: "alice@xmpp.de"})
	bob := mailKey(t, "bob@example.test")
	exports := []Key{{Data: alice.PublicKey}, {Data: bob.PublicKey}}
	armored := call(t, Request{Operation: "exportPublicBundle", PublicKeys: exports}).Data
	a, _ := crypto.NewKey(alice.PublicKey)
	aa, _ := a.Armor()
	b, _ := crypto.NewKey(bob.PublicKey)
	ba, _ := b.Armor()
	for _, data := range [][]byte{append(append([]byte{}, alice.PublicKey...), bob.PublicKey...), armored, []byte(aa + "\n" + ba), append([]byte("Export from Kleopatra\n\n"), armored...)} {
		got := call(t, Request{Operation: "readKeyBundle", Key: data})
		if len(got.TransferKeys) != 2 || got.TransferKeys[0].Fingerprint != alice.Fingerprint || got.TransferKeys[1].Fingerprint != bob.Fingerprint {
			t.Fatal("Collection was truncated or fingerprints changed")
		}
		for _, key := range got.TransferKeys {
			if key.IsPrivate || len(key.Identities) == 0 {
				t.Fatal("Public preview changed kind or lost signed identities")
			}
			call(t, Request{Operation: "inspectLegacy", Key: key.Data})
		}
		if _, err := Process(Request{Operation: "inspect", Account: "unrelated@xmpp.de", Key: got.TransferKeys[0].Data}); err == nil {
			t.Fatal("Preview bypassed explicit contact ownership validation")
		}
	}
	// Preserve the established single-private-key attachment route.
	private := call(t, Request{Operation: "exportSecret", Key: alice.SecretKey, Password: "a protected existing key"})
	got := call(t, Request{Operation: "readKeyBundle", Key: private.Data})
	if len(got.TransferKeys) != 1 || !got.TransferKeys[0].IsPrivate {
		t.Fatal("Single private-key compatibility lost")
	}
	imported := call(t, Request{Operation: "importSecret", Account: "alice@xmpp.de", Key: got.TransferKeys[0].Data, Password: "a protected existing key"})
	if imported.Fingerprint != alice.Fingerprint {
		t.Fatal("Existing private import changed fingerprint")
	}
}

func TestPublicCollectionBoundaries(t *testing.T) {
	key := call(t, Request{Operation: "generate", Account: "alice@xmpp.de"})
	public := call(t, Request{Operation: "exportPublicBundle", PublicKeys: []Key{{Data: key.PublicKey}}}).Data
	bad := [][]byte{nil, []byte("ordinary text"), []byte("Issuer: Example\n-----BEGIN CERTIFICATE-----\nYWJj\n-----END CERTIFICATE-----"), append(append([]byte{}, public...), []byte("\n-----BEGIN PGP PUBLIC KEY BLOCK-----\ntruncated")...), append(append([]byte{}, key.SecretKey...), key.PublicKey...), bytes.Repeat(key.PublicKey, maxTransferKeys+1), bytes.Repeat([]byte("x"), maxTransfer+1)}
	for _, data := range bad {
		got, err := Process(Request{Operation: "readKeyBundle", Key: data})
		if err == nil || len(got.TransferKeys) != 0 {
			t.Fatal("Accepted unsafe, incomplete, mixed-private or oversized collection")
		}
	}
	for _, keys := range [][]Key{nil, {{Data: key.SecretKey}}, {{Data: []byte("invalid")}}} {
		if got, err := Process(Request{Operation: "exportPublicBundle", PublicKeys: keys}); err == nil || len(got.Data) != 0 {
			t.Fatal("Public export accepted private/invalid keys")
		}
	}
}

func TestPublicCollectionGnuPGInteroperability(t *testing.T) {
	if _, err := exec.LookPath("gpg"); err != nil {
		t.Skip("GnuPG not installed")
	}
	dir := t.TempDir()
	if err := os.Chmod(dir, 0700); err != nil {
		t.Fatal(err)
	}
	gpg := func(input []byte, args ...string) []byte {
		t.Helper()
		cmd := exec.Command("gpg", append([]string{"--homedir", dir, "--batch", "--yes", "--pinentry-mode", "loopback"}, args...)...)
		cmd.Stdin = bytes.NewReader(input)
		var stderr bytes.Buffer
		cmd.Stderr = &stderr
		out, err := cmd.Output()
		if err != nil {
			t.Fatal("GnuPG public collection interoperability", err, stderr.String())
		}
		return out
	}
	// Independent RSA key generation and export, as used by desktop key managers.
	gpg(nil, "--passphrase", "", "--quick-generate-key", "Collection Fixture <collection@example.test>", "rsa2048", "sign", "0")
	second := call(t, Request{Operation: "generate", Account: "second@xmpp.de"})
	gpg(second.PublicKey, "--import")
	for _, args := range [][]string{{"--export"}, {"--armor", "--export"}} {
		bundle := call(t, Request{Operation: "readKeyBundle", Key: gpg(nil, args...)})
		if len(bundle.TransferKeys) != 2 {
			t.Fatal("Did not read all independently exported certificates")
		}
		keys := []Key{}
		for _, k := range bundle.TransferKeys {
			keys = append(keys, Key{Data: k.Data})
		}
		exported := call(t, Request{Operation: "exportPublicBundle", PublicKeys: keys})
		gpg(exported.Data, "--import")
		listing := string(gpg(exported.Data, "--with-colons", "--import-options", "show-only", "--dry-run", "--import"))
		if strings.Count(listing, "\npub:")+btoi(strings.HasPrefix(listing, "pub:")) != 2 {
			t.Fatal("GnuPG could not recover both exported public keys")
		}
	}
}
func btoi(value bool) int {
	if value {
		return 1
	}
	return 0
}
