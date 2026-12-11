package engine

import (
	"bytes"
	"os"
	"os/exec"
	"path/filepath"
	"testing"

	"github.com/ProtonMail/gopenpgp/v3/crypto"
)

func TestLegacyBinaryAttachments(t *testing.T) {
	alice := call(t, Request{Operation: "generate", Account: "f@xmpp.de"})
	bob := call(t, Request{Operation: "generate", Account: "c@xmpp.de"})
	public, _ := crypto.NewKey(bob.PublicKey)
	secret, err := unlocked(alice.SecretKey, "")
	if err != nil {
		t.Fatal(err)
	}
	defer secret.ClearPrivateParams()
	// Non-UTF8 photo bytes, larger than the text-message limit.
	plain := append([]byte{0xff, 0xd8, 0xff, 0xe0, 0, 0}, bytes.Repeat([]byte{0, 0xff, 0x80, 0x01}, MaxMessage/4+1)...)
	for _, signed := range []bool{false, true} {
		builder := pgp().Encryption().Recipient(public)
		if signed {
			builder.SigningKey(secret)
		}
		handle, err := builder.New()
		if err != nil {
			t.Fatal(err)
		}
		message, err := handle.Encrypt(plain)
		if err != nil {
			t.Fatal(err)
		}
		armor, err := message.Armor()
		if err != nil {
			t.Fatal(err)
		}
		for _, ciphertext := range [][]byte{message.Bytes(), []byte(armor)} {
			req := Request{Operation: "decryptLegacyAttachment", Sender: "f@xmpp.de", Recipient: "c@xmpp.de", SecretKeys: [][]byte{bob.SecretKey}, PublicKeys: []Key{{JID: "f@xmpp.de", Data: alice.PublicKey}}, Data: ciphertext}
			result := call(t, req)
			if !bytes.Equal(result.Data, plain) || result.Body != "" || result.Signed != signed {
				t.Fatal("Binary attachment changed or authentication lost")
			}
			if signed && result.Fingerprint != alice.Fingerprint {
				t.Fatal("Wrong signature fingerprint")
			}
			req.SecretKeys = [][]byte{alice.SecretKey}
			if _, err := Process(req); err == nil {
				t.Fatal("Decrypted with another account's key")
			}
			req.SecretKeys = [][]byte{bob.SecretKey}
			req.PublicKeys = nil
			if signed {
				if _, err := Process(req); err == nil {
					t.Fatal("Untrusted signature accepted")
				}
			}
		}
		req := Request{Operation: "decryptLegacyAttachment", Sender: "f@xmpp.de", Recipient: "c@xmpp.de", SecretKeys: [][]byte{bob.SecretKey}, PublicKeys: []Key{{JID: "f@xmpp.de", Data: alice.PublicKey}}, Data: append([]byte{}, message.Bytes()...)}
		req.Data[len(req.Data)-1] ^= 1
		if _, err := Process(req); err == nil {
			t.Fatal("Damaged file released plaintext")
		}
		req.Data = message.Bytes()
		req.Operation = "decryptLegacy"
		if _, err := Process(req); err == nil {
			t.Fatal("Binary file accepted as chat text")
		}
	}
}

func TestGnuPGCompressedPhotoAttachmentAndSizeLimit(t *testing.T) {
	if _, err := exec.LookPath("gpg"); err != nil {
		t.Skip("gpg unavailable")
	}
	bob := call(t, Request{Operation: "generate", Account: "c@xmpp.de"})
	dir := t.TempDir()
	run := func(input []byte, args ...string) []byte {
		t.Helper()
		cmd := exec.Command("gpg", append([]string{"--homedir", dir, "--batch", "--no-tty", "--trust-model", "always"}, args...)...)
		cmd.Stdin = bytes.NewReader(input)
		out, err := cmd.CombinedOutput()
		if err != nil {
			t.Fatalf("gpg failed: %s", out)
		}
		return out
	}
	run(bob.PublicKey, "--import")
	for _, size := range []int{1024, MaxLegacyAttachment + 1} {
		plain := bytes.Repeat([]byte{0xff, 0xd8, 0, 0x80}, size/4+1)[:size]
		path := filepath.Join(dir, "photo.jpg.pgp")
		run(plain, "--yes", "--compress-algo", "ZIP", "--recipient", bob.Fingerprint, "--output", path, "--encrypt")
		ciphertext, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		req := Request{Operation: "decryptLegacyAttachment", Sender: "f@xmpp.de", Recipient: "c@xmpp.de", SecretKeys: [][]byte{bob.SecretKey}, Data: ciphertext}
		result, err := Process(req)
		if size > MaxLegacyAttachment {
			if err == nil {
				t.Fatal("Decompression exceeded attachment limit")
			}
		} else if err != nil || !bytes.Equal(result.Data, plain) || result.Signed {
			t.Fatal("GnuPG photo did not round trip", err)
		}
	}
	req := Request{Operation: "decryptLegacyAttachment", Sender: "f@xmpp.de", Recipient: "c@xmpp.de", SecretKeys: [][]byte{bob.SecretKey}, Data: make([]byte, MaxLegacyAttachmentCiphertext+1)}
	if _, err := Process(req); err == nil {
		t.Fatal("Oversized ciphertext accepted")
	}
}
