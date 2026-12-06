package engine

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ProtonMail/gopenpgp/v3/crypto"
)

func mailKey(t *testing.T, email string) Response {
	t.Helper()
	key, err := pgp().KeyGeneration().AddUserId("Mail contact", email).OverrideProfileAlgorithm(crypto.KeyGenerationCurve25519Legacy).New().GenerateKey()
	if err != nil {
		t.Fatal(err)
	}
	defer key.ClearPrivateParams()
	response, err := describe(key)
	if err != nil {
		t.Fatal(err)
	}
	response.SecretKey, err = key.Serialize()
	if err != nil {
		t.Fatal(err)
	}
	return response
}
func TestClassicEmailKeysAndStrictOXSeparation(t *testing.T) {
	alice := call(t, Request{Operation: "generate", Account: "alice@xmpp.de"})
	bob := mailKey(t, "different@example.org")
	info := call(t, Request{Operation: "inspectLegacy", Key: bob.PublicKey})
	if len(info.Emails) != 1 || info.Emails[0] != "different@example.org" || info.Fingerprint != bob.Fingerprint {
		t.Fatal("Email key inspection lost its certified identity")
	}
	if _, err := Process(Request{Operation: "inspect", Account: "bob@xmpp.de", Key: bob.PublicKey}); err == nil {
		t.Fatal("An email-only key must not satisfy the OX identity requirement")
	}
	keys := []Key{{JID: "alice@xmpp.de", Data: alice.PublicKey}, {JID: "bob@xmpp.de", Data: bob.PublicKey}}
	sealed := call(t, Request{Operation: "encryptLegacy", Account: "alice@xmpp.de", Recipient: "bob@xmpp.de", Key: alice.SecretKey, PublicKeys: keys, Body: "Classic Grüße <>&\nEmail key, different XMPP address"})
	request := Request{Operation: "decryptLegacy", Sender: "alice@xmpp.de", Recipient: "bob@xmpp.de", SecretKeys: [][]byte{bob.SecretKey}, PublicKeys: keys, Data: sealed.Data}
	opened := call(t, request)
	if !opened.Signed || opened.Fingerprint != alice.Fingerprint || !strings.HasPrefix(opened.Body, "Classic Grüße") {
		t.Fatal("Classic text/signature did not round trip")
	}
	request.SecretKeys = [][]byte{alice.SecretKey}
	call(t, request)
	request.SecretKeys = [][]byte{bob.SecretKey}
	request.PublicKeys = nil
	if _, err := Process(request); err == nil {
		t.Fatal("A present but untrusted signature must not become unsigned plaintext")
	}
	if _, err := Process(Request{Operation: "decrypt", Sender: "alice@xmpp.de", Recipient: "bob@xmpp.de", SecretKeys: [][]byte{bob.SecretKey}, PublicKeys: keys, Data: sealed.Data}); err == nil {
		t.Fatal("Do not parse a classic body as an OX envelope")
	}
	for _, r := range []Request{
		{Operation: "inspectLegacy", Key: bob.SecretKey},
		{Operation: "encryptLegacy", Account: "alice@xmpp.de", Recipient: "bob@xmpp.de", Key: alice.SecretKey, PublicKeys: keys[1:], Body: "missing self"},
		{Operation: "encryptLegacy", Account: "alice@xmpp.de", Recipient: "bob@xmpp.de", Key: alice.SecretKey, PublicKeys: keys[:1], Body: "missing peer"},
		{Operation: "encryptLegacy", Account: "alice@xmpp.de", Recipient: "bob@xmpp.de", Key: alice.SecretKey, PublicKeys: keys, Body: "unsigned correction", Correction: "id"},
	} {
		if _, err := Process(r); err == nil {
			t.Fatal("Accepted unsafe classic request", r.Operation)
		}
	}
}
func TestClassicUnsignedPeerAndDamagedCiphertext(t *testing.T) {
	bob := call(t, Request{Operation: "generate", Account: "bob@xmpp.de"})
	pub, err := crypto.NewKey(bob.PublicKey)
	if err != nil {
		t.Fatal(err)
	}
	handle, err := pgp().Encryption().Recipient(pub).New()
	if err != nil {
		t.Fatal(err)
	}
	message, err := handle.Encrypt([]byte("Unsigned XEP-0027 peer"))
	if err != nil {
		t.Fatal(err)
	}
	request := Request{Operation: "decryptLegacy", Sender: "alice@xmpp.de", Recipient: "bob@xmpp.de", SecretKeys: [][]byte{bob.SecretKey}, Data: message.Bytes()}
	opened := call(t, request)
	if opened.Signed || opened.Fingerprint != "" || opened.Body != "Unsigned XEP-0027 peer" {
		t.Fatal("Do not invent authentication for an unsigned legacy peer")
	}
	request.Data = append([]byte{}, message.Bytes()...)
	request.Data[len(request.Data)-1] ^= 1
	if _, err := Process(request); err == nil {
		t.Fatal("Damaged ciphertext must not release plaintext")
	}
}
func TestClassicGnuPGInteroperabilityAndPresenceSignature(t *testing.T) {
	if _, err := exec.LookPath("gpg"); err != nil {
		t.Skip("gpg unavailable")
	}
	alice := call(t, Request{Operation: "generate", Account: "alice@xmpp.de"})
	bob := mailKey(t, "bob@example.org")
	dir := t.TempDir()
	os.Chmod(dir, 0700)
	run := func(input []byte, args ...string) []byte {
		t.Helper()
		cmd := exec.Command("gpg", append([]string{"--homedir", dir, "--batch", "--no-tty", "--pinentry-mode", "loopback", "--passphrase", ""}, args...)...)
		if input != nil {
			cmd.Stdin = strings.NewReader(string(input))
		}
		out, err := cmd.CombinedOutput()
		if err != nil {
			t.Fatalf("gpg %v failed: %s", args, out)
		}
		return out
	}
	run(alice.SecretKey, "--import")
	run(bob.SecretKey, "--import")
	keys := []Key{{JID: "alice@xmpp.de", Data: alice.PublicKey}, {JID: "bob@xmpp.de", Data: bob.PublicKey}}
	sealed := call(t, Request{Operation: "encryptLegacy", Account: "alice@xmpp.de", Recipient: "bob@xmpp.de", Key: alice.SecretKey, PublicKeys: keys, Body: "Legacy wire body"})
	if !strings.Contains(string(run(sealed.Data, "--decrypt")), "Legacy wire body") {
		t.Fatal("GnuPG could not read classic ciphertext")
	}
	// Typical XEP-0027 peers encrypt the raw body without an embedded signature.
	path := filepath.Join(dir, "peer.gpg")
	run([]byte("GnuPG unsigned peer"), "--trust-model", "always", "--recipient", bob.Fingerprint, "--output", path, "--encrypt")
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	opened := call(t, Request{Operation: "decryptLegacy", Sender: "alice@xmpp.de", Recipient: "bob@xmpp.de", SecretKeys: [][]byte{bob.SecretKey}, Data: data})
	if opened.Signed || opened.Body != "GnuPG unsigned peer" {
		t.Fatal("GnuPG body mismatch")
	}
	signature := call(t, Request{Operation: "signLegacyPresence", Account: "alice@xmpp.de", Key: alice.SecretKey, Data: []byte("Online")})
	status := filepath.Join(dir, "status.txt")
	sig := filepath.Join(dir, "status.sig")
	os.WriteFile(status, []byte("Online"), 0600)
	os.WriteFile(sig, signature.Data, 0600)
	run(nil, "--verify", sig, status)
	// The imported email key can acquire the XMPP UID without a new fingerprint.
	own := call(t, Request{Operation: "importSecret", Account: "bob@xmpp.de", Key: bob.SecretKey, AddIdentity: true})
	if own.Fingerprint != bob.Fingerprint {
		t.Fatal("Adding an XMPP identity changed the email key fingerprint")
	}
}

func TestClassicCannotBypassOXOrLoseEmailBackupBinding(t *testing.T) {
	alice := call(t, Request{Operation: "generate", Account: "alice@xmpp.de"})
	bob := call(t, Request{Operation: "generate", Account: "bob@xmpp.de"})
	keys := []Key{{JID: "alice@xmpp.de", Data: alice.PublicKey}, {JID: "bob@xmpp.de", Data: bob.PublicKey}}
	sealed := call(t, Request{Operation: "encrypt", Account: "alice@xmpp.de", Recipient: "bob@xmpp.de", Key: alice.SecretKey, PublicKeys: keys, Body: "OX authenticated recipient"})
	if _, err := Process(Request{Operation: "decryptLegacy", Sender: "alice@xmpp.de", Recipient: "bob@xmpp.de", SecretKeys: [][]byte{bob.SecretKey}, PublicKeys: keys, Data: sealed.Data}); err == nil {
		t.Fatal("Classic must not bypass the OX envelope verification")
	}
	mail := mailKey(t, "email@example.org")
	legacy := true
	emailKey := Key{JID: "other@xmpp.de", Data: mail.PublicKey, LegacyOnly: &legacy}
	backup := call(t, Request{Operation: "backup", Account: "alice@xmpp.de", SecretKeys: [][]byte{alice.SecretKey}, PublicKeys: []Key{emailKey}, Password: "native legacy backup passphrase"})
	restored := call(t, Request{Operation: "restore", Account: "alice@xmpp.de", Data: backup.Data, Password: "native legacy backup passphrase"})
	if len(restored.PublicKeys) != 1 || restored.PublicKeys[0].LegacyOnly == nil || !*restored.PublicKeys[0].LegacyOnly || restored.PublicKeys[0].JID != "other@xmpp.de" {
		t.Fatal("Backup lost the explicit classic key binding")
	}
	if _, err := Process(Request{Operation: "encrypt", Account: "alice@xmpp.de", Recipient: "other@xmpp.de", Key: alice.SecretKey, PublicKeys: []Key{keys[0], emailKey}, Body: "forged legacy flag in OX"}); err == nil {
		t.Fatal("A legacy backup flag cannot weaken OX key identity checks")
	}
}
