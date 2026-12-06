package engine

import (
	"bytes"
	"encoding/json"
	"testing"
)

func TestChatImportPreviewDoesNotImportOrExposeSecret(t *testing.T) {
	key := call(t, Request{Operation: "generate", Account: "alice@xmpp.de"})
	locked := call(t, Request{Operation: "exportSecret", Key: key.SecretKey, Password: "a sufficiently long password"})
	for _, fixture := range []struct {
		data    []byte
		private bool
	}{{key.PublicKey, false}, {key.SecretKey, true}, {locked.Data, true}} {
		info := call(t, Request{Operation: "keyInfo", Key: fixture.data})
		if info.Fingerprint != key.Fingerprint || info.IsPrivate == nil || *info.IsPrivate != fixture.private {
			t.Fatal("Key type/fingerprint was not preserved")
		}
		if len(info.SecretKey) != 0 || len(info.SecretKeys) != 0 || len(info.Data) != 0 || len(info.PublicKey) == 0 {
			t.Fatal("Preview must return public material only")
		}
		encoded, _ := json.Marshal(info)
		if bytes.Contains(encoded, []byte("secretKey")) {
			t.Fatal("Private fields escaped the preview boundary")
		}
	}
	// Previewing must not weaken the later ownership check, or turn a contact
	// import into a private-key import.
	for _, r := range []Request{
		{Operation: "inspect", Account: "bob@xmpp.de", Key: key.PublicKey},
		{Operation: "inspect", Account: "alice@xmpp.de", Key: locked.Data},
		{Operation: "importSecret", Account: "alice@xmpp.de", Key: locked.Data, Password: "wrong", AddIdentity: true},
		{Operation: "keyInfo", Key: []byte("not a PGP key")},
		{Operation: "keyInfo", Key: append(append([]byte{}, locked.Data...), locked.Data...)},
	} {
		if _, err := Process(r); err == nil {
			t.Fatal("Accepted unsafe import/preview", r.Operation)
		}
	}
}
