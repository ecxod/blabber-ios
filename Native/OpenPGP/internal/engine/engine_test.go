package engine

import (
	"bytes"
	"encoding/json"
	"github.com/ProtonMail/gopenpgp/v3/crypto"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func call(t *testing.T, r Request) Response {
	t.Helper()
	result, err := Process(r)
	if err != nil {
		t.Fatal(r.Operation, err)
	}
	return result
}
func TestArchiveRestoreAndProtocolBoundary(t *testing.T) {
	alice := call(t, Request{Operation: "generate", Account: "alice@xmpp.de"})
	bob := call(t, Request{Operation: "generate", Account: "bob@xmpp.de"})
	old := call(t, Request{Operation: "generate", Account: "alice@xmpp.de"})
	keys := []Key{{JID: "alice@xmpp.de", Data: alice.PublicKey}, {JID: "bob@xmpp.de", Data: bob.PublicKey}}
	sealed := call(t, Request{Operation: "encrypt", Account: "alice@xmpp.de", Recipient: "bob@xmpp.de", Key: alice.SecretKey, PublicKeys: keys, Body: "Dauerhaft lesbar: Grüße <>&", URL: "aesgcm://xmpp.de/upload/file#secret", Correction: "original-id"})
	r := Request{Operation: "decrypt", Sender: "alice@xmpp.de", Recipient: "bob@xmpp.de", SecretKeys: [][]byte{bob.SecretKey}, PublicKeys: keys, Data: sealed.Data, Correction: "original-id"}
	opened := call(t, r)
	if opened.Body != "Dauerhaft lesbar: Grüße <>&" || opened.URL != "aesgcm://xmpp.de/upload/file#secret" || opened.Fingerprint != alice.Fingerprint {
		t.Fatal("Authenticated payload did not round trip")
	}
	// Sent messages must remain readable using the sender's key too.
	r.SecretKeys = [][]byte{alice.SecretKey}
	call(t, r)
	backup := call(t, Request{Operation: "backup", Account: "alice@xmpp.de", SecretKeys: [][]byte{old.SecretKey, alice.SecretKey}, PublicKeys: keys, Password: "test backup passphrase"})
	if bytes.Contains(backup.Data, alice.SecretKey) {
		t.Fatal("Backup contains raw key material")
	}
	restored := call(t, Request{Operation: "restore", Account: "alice@xmpp.de", Data: backup.Data, Password: "test backup passphrase"})
	r.SecretKeys = restored.SecretKeys
	r.PublicKeys = restored.PublicKeys
	call(t, r)
	if len(restored.PublicKeys) != 2 {
		t.Fatal("Lost trusted historic contact keys")
	}
	for _, bad := range []Request{
		{Operation: "restore", Account: "alice@xmpp.de", Data: backup.Data, Password: "wrong"},
		{Operation: "restore", Account: "bob@xmpp.de", Data: backup.Data, Password: "test backup passphrase"},
		{Operation: "backup", Account: "alice@xmpp.de", SecretKeys: [][]byte{alice.SecretKey}, Password: "short"},
		{Operation: "inspect", Account: "mallory@xmpp.de", Key: alice.PublicKey},
		{Operation: "encrypt", Account: "alice@xmpp.de", Recipient: "bob@xmpp.de", Key: alice.SecretKey, PublicKeys: keys[1:], Body: "missing self recipient"},
	} {
		if _, err := Process(bad); err == nil {
			t.Fatal("Accepted unsafe request", bad.Operation)
		}
	}
	for _, mutate := range []func(*Request){
		func(r *Request) { r.Recipient = "mallory@xmpp.de" },
		func(r *Request) { r.Sender = "mallory@xmpp.de" },
		func(r *Request) { r.Correction = "forged-outer-correction" },
		func(r *Request) { r.PublicKeys = nil },
		func(r *Request) { r.Data = append([]byte(nil), r.Data...); r.Data[len(r.Data)-1] ^= 1 },
	} {
		bad := r
		mutate(&bad)
		if result, err := Process(bad); err == nil || result.Body != "" {
			t.Fatal("Released unauthenticated message")
		}
	}
	pub, _ := crypto.NewKey(bob.PublicKey)
	h, _ := pgp().Encryption().Recipient(pub).New()
	unsigned, _ := h.Encrypt([]byte("unsigned plaintext"))
	bad := r
	bad.SecretKeys = [][]byte{bob.SecretKey}
	bad.Data = unsigned.Bytes()
	if result, err := Process(bad); err == nil || result.Body != "" {
		t.Fatal("Accepted unsigned message")
	}
	protected := call(t, Request{Operation: "exportSecret", Key: alice.SecretKey, Password: "test export passphrase"})
	imported := call(t, Request{Operation: "importSecret", Account: "alice@xmpp.de", Key: protected.Data, Password: "test export passphrase"})
	if imported.Fingerprint != alice.Fingerprint {
		t.Fatal("Key import changed fingerprint")
	}
}

func TestGnuPGInteroperability(t *testing.T) {
	if _, err := exec.LookPath("gpg"); err != nil {
		t.Skip("GnuPG not installed")
	}
	alice := call(t, Request{Operation: "generate", Account: "alice@xmpp.de"})
	bob := call(t, Request{Operation: "generate", Account: "bob@xmpp.de"})
	dir := t.TempDir()
	os.Chmod(dir, 0700)
	gpg := func(input []byte, args ...string) []byte {
		t.Helper()
		cmd := exec.Command("gpg", append([]string{"--homedir", dir, "--batch", "--yes", "--pinentry-mode", "loopback"}, args...)...)
		cmd.Stdin = bytes.NewReader(input)
		var stderr bytes.Buffer
		cmd.Stderr = &stderr
		result, err := cmd.Output()
		if err != nil {
			t.Fatal("GnuPG interoperability:", err, stderr.String())
		}
		return result
	}
	gpg(alice.SecretKey, "--import")
	gpg(bob.SecretKey, "--import")
	keys := []Key{{JID: "alice@xmpp.de", Data: alice.PublicKey}, {JID: "bob@xmpp.de", Data: bob.PublicKey}}
	sealed := call(t, Request{Operation: "encrypt", Account: "alice@xmpp.de", Recipient: "bob@xmpp.de", Key: alice.SecretKey, PublicKeys: keys, Body: "PGP interoperability"})
	plain := gpg(sealed.Data, "--decrypt")
	if !bytes.Contains(plain, []byte("urn:xmpp:openpgp:0")) {
		t.Fatal("GnuPG did not recover OX envelope")
	}
	// Sign/encrypt the recovered XML with an independent implementation.
	encoded := gpg(plain, "--trust-model", "always", "--local-user", alice.Fingerprint, "--recipient", bob.Fingerprint, "--sign", "--encrypt")
	opened := call(t, Request{Operation: "decrypt", Sender: "alice@xmpp.de", Recipient: "bob@xmpp.de", SecretKeys: [][]byte{bob.SecretKey}, PublicKeys: keys, Data: encoded})
	if opened.Body != "PGP interoperability" {
		t.Fatal("Could not read GnuPG signed message")
	}
	keyFile := filepath.Join(dir, "synthetic-export.asc")
	protected := call(t, Request{Operation: "exportSecret", Key: alice.SecretKey, Password: "test export passphrase"})
	if err := os.WriteFile(keyFile, protected.Data, 0600); err != nil {
		t.Fatal(err)
	}
	// The key backup is an ordinary password-protected OpenPGP private key.
	if !bytes.Contains(protected.Data, []byte("BEGIN PGP PRIVATE KEY BLOCK")) {
		t.Fatal("Nonstandard private key export")
	}
}

func TestJSONBoundary(t *testing.T) {
	for _, data := range [][]byte{[]byte(`{`), []byte(`{"operation":"unknown"}`), bytes.Repeat([]byte("x"), MaxRequest+1)} {
		var r Response
		if err := json.Unmarshal(Execute(data), &r); err != nil || r.Error == "" {
			t.Fatal("Invalid request was accepted")
		}
	}
}

func TestPrivateGroupAndMultipleDeviceKeys(t *testing.T) {
	alice := call(t, Request{Operation: "generate", Account: "alice@xmpp.de"})
	bob1 := call(t, Request{Operation: "generate", Account: "bob@xmpp.de"})
	bob2 := call(t, Request{Operation: "generate", Account: "bob@xmpp.de"})
	carol := call(t, Request{Operation: "generate", Account: "carol@xmpp.de"})
	keys := []Key{{JID: "alice@xmpp.de", Data: alice.PublicKey}, {JID: "bob@xmpp.de", Data: bob1.PublicKey}, {JID: "bob@xmpp.de", Data: bob2.PublicKey}, {JID: "carol@xmpp.de", Data: carol.PublicKey}}
	r := Request{Operation: "encrypt", Account: "alice@xmpp.de", Recipient: "room@conference.xmpp.de", Recipients: []string{"bob@xmpp.de", "carol@xmpp.de"}, Key: alice.SecretKey, PublicKeys: keys, Body: "Private OX group"}
	encrypted := call(t, r)
	for _, secret := range [][]byte{alice.SecretKey, bob1.SecretKey, bob2.SecretKey, carol.SecretKey} {
		got := call(t, Request{Operation: "decrypt", Sender: "alice@xmpp.de", Recipient: "room@conference.xmpp.de", SecretKeys: [][]byte{secret}, PublicKeys: keys, Data: encrypted.Data})
		if got.Body != "Private OX group" {
			t.Fatal("Missing group payload")
		}
	}
	// An incomplete member list must not result in a partially encrypted group send.
	r.PublicKeys = keys[:3]
	if _, err := Process(r); err == nil {
		t.Fatal("Accepted missing group member key")
	}
}

func TestBackupPreservesOptionalPersonalVerification(t *testing.T) {
	alice := call(t, Request{Operation: "generate", Account: "alice@xmpp.de"})
	bob := call(t, Request{Operation: "generate", Account: "bob@xmpp.de"})
	yes, no := true, false
	keys := []Key{{JID: "alice@xmpp.de", Data: alice.PublicKey, Verified: &yes, ManuallyImported: &yes}, {JID: "bob@xmpp.de", Data: bob.PublicKey, Verified: &no, ManuallyImported: &no}}
	backup := call(t, Request{Operation: "backup", Account: "alice@xmpp.de", SecretKeys: [][]byte{alice.SecretKey}, PublicKeys: keys, Password: "verification metadata backup"})
	restored := call(t, Request{Operation: "restore", Account: "alice@xmpp.de", Data: backup.Data, Password: "verification metadata backup"})
	if len(restored.PublicKeys) != 2 || restored.PublicKeys[0].Verified == nil || !*restored.PublicKeys[0].Verified || restored.PublicKeys[1].Verified == nil || *restored.PublicKeys[1].Verified {
		t.Fatal("Backup lost the distinction between automatic acceptance and personal verification")
	}
	if restored.PublicKeys[0].ManuallyImported == nil || !*restored.PublicKeys[0].ManuallyImported || restored.PublicKeys[1].ManuallyImported == nil || *restored.PublicKeys[1].ManuallyImported {
		t.Fatal("Backup lost the distinction between manual import and automatic discovery")
	}
	keys[0].Verified, keys[1].Verified = nil, nil
	keys[0].ManuallyImported, keys[1].ManuallyImported = nil, nil
	backup = call(t, Request{Operation: "backup", Account: "alice@xmpp.de", SecretKeys: [][]byte{alice.SecretKey}, PublicKeys: keys, Password: "legacy metadata backup"})
	restored = call(t, Request{Operation: "restore", Account: "alice@xmpp.de", Data: backup.Data, Password: "legacy metadata backup"})
	for _, key := range restored.PublicKeys {
		if key.Verified != nil {
			t.Fatal("Legacy backup verification metadata was changed")
		}
	}
}

func TestImportedMailKeyGetsExplicitXMPPIdentity(t *testing.T) {
	key, err := pgp().KeyGeneration().AddUserId("Alice", "alice@example.net").New().GenerateKey()
	if err != nil {
		t.Fatal(err)
	}
	defer key.ClearPrivateParams()
	data, _ := key.Serialize()
	r := Request{Operation: "importSecret", Account: "alice@xmpp.de", Key: data}
	if _, err := Process(r); err == nil {
		t.Fatal("Added an XMPP identity without explicit authorization")
	}
	r.AddIdentity = true
	imported := call(t, r)
	if imported.Fingerprint != strings.ToUpper(key.GetFingerprint()) {
		t.Fatal("Import changed the primary fingerprint")
	}
	call(t, Request{Operation: "inspect", Account: "alice@xmpp.de", Key: imported.PublicKey})
}

func TestPublicImportAndAmbiguousKeyFiles(t *testing.T) {
	alice := call(t, Request{Operation: "generate", Account: "alice@xmpp.de"})
	bob := call(t, Request{Operation: "generate", Account: "bob@xmpp.de"})
	armor := func(data []byte) []byte {
		key, err := crypto.NewKey(data)
		if err != nil {
			t.Fatal(err)
		}
		defer key.ClearPrivateParams()
		text, err := key.Armor()
		if err != nil {
			t.Fatal(err)
		}
		return []byte(text)
	}
	public := call(t, Request{Operation: "inspect", Account: "alice@xmpp.de", Key: armor(alice.PublicKey)})
	if public.Fingerprint != alice.Fingerprint || len(public.SecretKey) != 0 {
		t.Fatal("Public import changed the fingerprint or returned secret material")
	}
	for _, data := range [][]byte{alice.SecretKey, armor(alice.SecretKey)} {
		if _, err := Process(Request{Operation: "inspect", Account: "alice@xmpp.de", Key: data}); err == nil {
			t.Fatal("Public import accepted a private-key file")
		}
	}
	for _, operation := range []string{"inspect", "importSecret"} {
		var first, second []byte
		if operation == "inspect" {
			first, second = alice.PublicKey, bob.PublicKey
		} else {
			first, second = alice.SecretKey, bob.SecretKey
		}
		for _, data := range [][]byte{append(armor(first), armor(second)...), append(append([]byte(nil), first...), second...)} {
			if _, err := Process(Request{Operation: operation, Account: "alice@xmpp.de", Key: data, AddIdentity: true}); err == nil {
				t.Fatal("Ambiguous key file silently selected its first key", operation)
			}
		}
	}
	if _, err := Process(Request{Operation: "inspect", Account: "bob@xmpp.de", Key: alice.PublicKey}); err == nil {
		t.Fatal("Public key was bound to the wrong XMPP identity")
	}
}

func TestRandomPaddingBoundsAndReadFailures(t *testing.T) {
	small, err := randomPadding(bytes.NewReader(make([]byte, 17)))
	if err != nil || len(small) != 24 {
		t.Fatal("Minimum padding incorrect", err)
	}
	large, err := randomPadding(bytes.NewReader(append([]byte{255}, make([]byte, 271)...)))
	if err != nil || len(large) != 364 {
		t.Fatal("Maximum padding incorrect", err)
	}
	if _, err := randomPadding(bytes.NewReader(nil)); err == nil {
		t.Fatal("Ignored entropy source failure")
	}
	if _, err := randomPadding(bytes.NewReader([]byte{255})); err == nil {
		t.Fatal("Accepted incomplete random padding")
	}
}
