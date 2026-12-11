// Package engine implements the cryptographic and authenticated XML boundary for
// XEP-0373/0374. Network access, trust decisions and persistence belong to iOS.
package engine

import (
	"bytes"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"encoding/xml"
	"errors"
	"io"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/ProtonMail/gopenpgp/v3/crypto"
	"github.com/ProtonMail/gopenpgp/v3/profile"
)

const Namespace = "urn:xmpp:openpgp:0"
const MaxMessage = 2 * 1024 * 1024
const MaxRequest = 32 * 1024 * 1024

type Key struct {
	LegacyOnly *bool  `json:"legacyOnly,omitempty"`
	JID        string `json:"jid"`
	Data       []byte `json:"data"`
	// Backup provenance only. Cryptographic validation always checks the key
	// and signature, independently of this optional UI verification flag.
	Verified         *bool `json:"verified,omitempty"`
	ManuallyImported *bool `json:"manuallyImported,omitempty"`
}
type Request struct {
	Operation        string   `json:"operation"`
	Account          string   `json:"account,omitempty"`
	Sender           string   `json:"sender,omitempty"`
	Recipient        string   `json:"recipient,omitempty"`
	Recipients       []string `json:"recipients,omitempty"`
	Key              []byte   `json:"key,omitempty"`
	SecretKeys       [][]byte `json:"secretKeys,omitempty"`
	PublicKeys       []Key    `json:"publicKeys,omitempty"`
	Password         string   `json:"password,omitempty"`
	Data             []byte   `json:"data,omitempty"`
	Body             string   `json:"body,omitempty"`
	URL              string   `json:"url,omitempty"`
	Correction       string   `json:"correction,omitempty"`
	AddIdentity      bool     `json:"addIdentity,omitempty"`
	VerificationTime int64    `json:"verificationTime,omitempty"`
}
type Response struct {
	TransferKeys []TransferKey `json:"transferKeys,omitempty"`
	Emails       []string      `json:"emails,omitempty"`
	Signed       bool          `json:"signed,omitempty"`
	Error        string        `json:"error,omitempty"`
	Fingerprint  string        `json:"fingerprint,omitempty"`
	PublicKey    []byte        `json:"publicKey,omitempty"`
	SecretKey    []byte        `json:"secretKey,omitempty"`
	SecretKeys   [][]byte      `json:"secretKeys,omitempty"`
	PublicKeys   []Key         `json:"publicKeys,omitempty"`
	Data         []byte        `json:"data,omitempty"`
	Body         string        `json:"body,omitempty"`
	URL          string        `json:"url,omitempty"`
	Correction   string        `json:"correction,omitempty"`
	CanEncrypt   bool          `json:"canEncrypt"`
	IsPrivate    *bool         `json:"isPrivate,omitempty"`
}

func Execute(data []byte) (output []byte) {
	defer func() {
		if recover() != nil {
			output = []byte(`{"error":"OpenPGP operation failed"}`)
		}
	}()
	if len(data) > MaxRequest {
		return []byte(`{"error":"OpenPGP request too large"}`)
	}
	var request Request
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&request); err != nil {
		return []byte(`{"error":"Invalid OpenPGP request"}`)
	}
	response, err := Process(request)
	if err != nil {
		response = Response{Error: err.Error()}
	}
	output, _ = json.Marshal(response)
	return
}

func pgp() *crypto.PGPHandle { return crypto.PGPWithProfile(profile.RFC4880()) }

func validJID(jid string) bool {
	return jid != "" && len(jid) < 1024 && strings.Contains(jid, "@") &&
		!strings.ContainsAny(jid, "/\x00\r\n <>\t")
}

func identity(key *crypto.Key, jid string, when int64) error {
	if !validJID(jid) || key.GetVersion() != 4 {
		return errors.New("Invalid OpenPGP XMPP identity")
	}
	id := key.GetEntity().Identities["xmpp:"+jid]
	if id == nil {
		return errors.New("OpenPGP key has no matching xmpp: identity")
	}
	// Verify the identity's self-certification, rather than trusting a parsed UID.
	var err error
	if when == 0 {
		_, err = id.LatestValidSelfCertification(time.Time{}, profile.RFC4880().KeyGenerationConfig(0))
	} else {
		_, err = id.Verify(time.Unix(when, 0), profile.RFC4880().KeyGenerationConfig(0))
	}
	if err != nil {
		return errors.New("OpenPGP XMPP identity self-signature is invalid")
	}
	return nil
}

func readSingleKey(data []byte) (*crypto.Key, error) {
	// The armor reader stops after its first block. Do not silently import a
	// different key when a file contains several concatenated ASCII exports.
	if bytes.HasPrefix(bytes.TrimSpace(data), []byte("-----BEGIN PGP ")) {
		blocks := bytes.Count(data, []byte("-----BEGIN PGP "))
		if blocks != 1 {
			return nil, errors.New("Choose a file containing exactly one OpenPGP key.")
		}
	}
	return crypto.NewKey(data)
}

func unlocked(data []byte, password string) (*crypto.Key, error) {
	key, err := readSingleKey(data)
	if err != nil {
		return nil, errors.New("Invalid OpenPGP key. Choose a file containing exactly one key.")
	}
	if !key.IsPrivate() {
		return nil, errors.New("A private OpenPGP key is required")
	}
	locked, err := key.IsLocked()
	if err != nil {
		return nil, errors.New("Invalid private key state")
	}
	if locked {
		defer key.ClearPrivateParams()
		key, err = key.Unlock([]byte(password))
		if err != nil {
			return nil, errors.New("Could not unlock private key; check its password")
		}
	}
	return key, nil
}

func describe(key *crypto.Key) (Response, error) {
	pub, err := key.GetPublicKey()
	if err != nil {
		return Response{}, err
	}
	return Response{Fingerprint: strings.ToUpper(key.GetFingerprint()), PublicKey: pub, CanEncrypt: key.CanEncrypt(time.Now().Unix())}, nil
}

func Process(r Request) (Response, error) {
	switch r.Operation {
	case "inspectLegacy":
		return inspectLegacy(r)
	case "encryptLegacy":
		return encryptLegacy(r)
	case "decryptLegacy":
		return decryptLegacy(r)
	case "decryptLegacyAttachment":
		return decryptLegacyPayload(r, true)
	case "signLegacyPresence":
		return signLegacyPresence(r)
	case "generate":
		if !validJID(r.Account) {
			return Response{}, errors.New("Invalid account JID")
		}
		key, err := pgp().KeyGeneration().AddUserId("xmpp:"+r.Account, "").OverrideProfileAlgorithm(crypto.KeyGenerationCurve25519Legacy).New().GenerateKey()
		if err != nil {
			return Response{}, errors.New("Could not generate OpenPGP key")
		}
		defer key.ClearPrivateParams()
		response, err := describe(key)
		if err != nil {
			return Response{}, err
		}
		response.SecretKey, err = key.Serialize()
		return response, err
	case "importSecret":
		key, err := unlocked(r.Key, r.Password)
		if err != nil {
			return Response{}, err
		}
		defer key.ClearPrivateParams()
		if _, ok := key.GetEntity().Identities["xmpp:"+r.Account]; !ok && r.AddIdentity && validJID(r.Account) {
			if err := key.GetEntity().AddUserId("xmpp:"+r.Account, "", "", profile.RFC4880().KeyGenerationConfig(0)); err != nil {
				return Response{}, errors.New("Could not add the XMPP identity to this key")
			}
		}
		if err := identity(key, r.Account, 0); err != nil {
			return Response{}, err
		}
		response, err := describe(key)
		if err != nil {
			return Response{}, err
		}
		response.SecretKey, err = key.Serialize()
		return response, err
	case "keyInfo":
		// Preview only. This does not bind or import a key; inspect/importSecret
		// still validate the selected account's signed XMPP identity.
		key, err := readSingleKey(r.Key)
		if err != nil {
			return Response{}, errors.New("Invalid OpenPGP key. Choose a file containing exactly one key.")
		}
		defer key.ClearPrivateParams()
		if key.GetVersion() != 4 {
			return Response{}, errors.New("Unsupported OpenPGP key version")
		}
		response, err := describe(key)
		private := key.IsPrivate()
		response.IsPrivate = &private
		return response, err
	case "inspect":
		key, err := readSingleKey(r.Key)
		if err != nil {
			return Response{}, errors.New("Invalid public key. Choose a file containing exactly one public key.")
		}
		defer key.ClearPrivateParams()
		if key.IsPrivate() {
			return Response{}, errors.New("This file contains a private key. Use Import private key for your own key.")
		}
		if err := identity(key, r.Account, 0); err != nil {
			return Response{}, err
		}
		return describe(key)
	case "readKeyBundle":
		return readKeyBundle(r.Key)
	case "exportPublicBundle":
		return exportPublicBundle(r.PublicKeys)
	case "exportSecret":
		if utf8.RuneCountInString(r.Password) < 12 {
			return Response{}, errors.New("Use a backup password with at least 12 characters")
		}
		key, err := unlocked(r.Key, "")
		if err != nil {
			return Response{}, err
		}
		defer key.ClearPrivateParams()
		locked, err := pgp().LockKey(key, []byte(r.Password))
		if err != nil {
			return Response{}, errors.New("Could not protect the private key")
		}
		armor, err := locked.Armor()
		return Response{Data: []byte(armor)}, err
	case "backup":
		if utf8.RuneCountInString(r.Password) < 12 || len(r.SecretKeys) == 0 {
			return Response{}, errors.New("A backup needs keys and a password of at least 12 characters")
		}
		for _, data := range r.SecretKeys {
			key, err := unlocked(data, "")
			if err != nil {
				return Response{}, err
			}
			err = identity(key, r.Account, 0)
			key.ClearPrivateParams()
			if err != nil {
				return Response{}, err
			}
		}
		if err := checkPublicBackup(r.PublicKeys); err != nil {
			return Response{}, err
		}
		plain, err := json.Marshal(struct {
			Format   string   `json:"format"`
			Account  string   `json:"account"`
			Keys     [][]byte `json:"keys"`
			Contacts []Key    `json:"contacts,omitempty"`
		}{"blabber-openpgp-backup-1", r.Account, r.SecretKeys, r.PublicKeys})
		if err != nil {
			return Response{}, err
		}
		defer clear(plain)
		if len(plain) > MaxMessage*8 {
			return Response{}, errors.New("Key backup is too large")
		}
		handle, err := pgp().Encryption().Password([]byte(r.Password)).New()
		if err != nil {
			return Response{}, err
		}
		defer handle.ClearPrivateParams()
		message, err := handle.Encrypt(plain)
		if err != nil {
			return Response{}, errors.New("Could not encrypt the key backup")
		}
		return Response{Data: message.Bytes()}, nil
	case "restore":
		handle, err := pgp().Decryption().Password([]byte(r.Password)).MaxDecompressedMessageSize(MaxMessage * 8).New()
		if err != nil {
			return Response{}, err
		}
		defer handle.ClearPrivateParams()
		result, err := handle.Decrypt(r.Data, crypto.Auto)
		if err != nil {
			return Response{}, errors.New("Backup could not be decrypted; check its password")
		}
		plain := result.Bytes()
		defer clear(plain)
		var backup struct {
			Format   string   `json:"format"`
			Account  string   `json:"account"`
			Keys     [][]byte `json:"keys"`
			Contacts []Key    `json:"contacts,omitempty"`
		}
		if json.Unmarshal(plain, &backup) != nil || backup.Format != "blabber-openpgp-backup-1" || backup.Account != r.Account || len(backup.Keys) == 0 {
			return Response{}, errors.New("Backup does not belong to this XMPP account")
		}
		for _, data := range backup.Keys {
			key, err := unlocked(data, "")
			if err != nil {
				return Response{}, err
			}
			err = identity(key, r.Account, 0)
			key.ClearPrivateParams()
			if err != nil {
				return Response{}, err
			}
		}
		if err := checkPublicBackup(backup.Contacts); err != nil {
			return Response{}, err
		}
		return Response{SecretKeys: backup.Keys, PublicKeys: backup.Contacts}, nil
	case "encrypt":
		return encrypt(r)
	case "decrypt":
		return decrypt(r)
	default:
		return Response{}, errors.New("Unsupported OpenPGP operation")
	}
}

type address struct {
	JID string `xml:"jid,attr"`
}
type timestamp struct {
	Stamp string `xml:"stamp,attr"`
}
type textBody struct {
	XMLName xml.Name `xml:"jabber:client body"`
	Text    string   `xml:",chardata"`
}
type outOfBand struct {
	XMLName xml.Name `xml:"jabber:x:oob x"`
	URL     string   `xml:"jabber:x:oob url"`
}
type correction struct {
	XMLName xml.Name `xml:"urn:xmpp:message-correct:0 replace"`
	ID      string   `xml:"id,attr"`
}
type payload struct {
	Body       *textBody   `xml:"jabber:client body"`
	ServerBody *textBody   `xml:"jabber:server body"`
	OOB        *outOfBand  `xml:"jabber:x:oob x"`
	Correction *correction `xml:"urn:xmpp:message-correct:0 replace"`
}
type signcrypt struct {
	XMLName xml.Name    `xml:"urn:xmpp:openpgp:0 signcrypt"`
	To      []address   `xml:"urn:xmpp:openpgp:0 to"`
	Time    []timestamp `xml:"urn:xmpp:openpgp:0 time"`
	Padding string      `xml:"urn:xmpp:openpgp:0 rpad"`
	Payload []payload   `xml:"urn:xmpp:openpgp:0 payload"`
}

func encrypt(r Request) (Response, error) {
	if !validJID(r.Account) || !validJID(r.Recipient) || len(r.Body)+len(r.URL) > MaxMessage || len(r.PublicKeys) == 0 {
		return Response{}, errors.New("Invalid OpenPGP recipients or message")
	}
	secret, err := unlocked(r.Key, "")
	if err != nil {
		return Response{}, err
	}
	defer secret.ClearPrivateParams()
	if err := identity(secret, r.Account, time.Now().Unix()); err != nil {
		return Response{}, err
	}
	builder := pgp().Encryption().SigningKey(secret)
	seen := map[string]bool{}
	recipients := map[string]bool{r.Account: true}
	if len(r.Recipients) == 0 {
		r.Recipients = []string{r.Recipient}
	}
	if len(r.Recipients) > 256 {
		return Response{}, errors.New("Too many recipients")
	}
	addresses := []address{{r.Recipient}}
	for _, jid := range r.Recipients {
		if !validJID(jid) {
			return Response{}, errors.New("Invalid recipient JID")
		}
		recipients[jid] = true
		if jid != r.Recipient {
			addresses = append(addresses, address{jid})
		}
	}
	for _, item := range r.PublicKeys {
		key, err := crypto.NewKey(item.Data)
		if err != nil {
			return Response{}, errors.New("Invalid recipient public key")
		}
		if key.IsPrivate() {
			key.ClearPrivateParams()
			return Response{}, errors.New("Recipient keys must contain public material only")
		}
		if err := identity(key, item.JID, time.Now().Unix()); err != nil {
			return Response{}, err
		}
		if !key.CanEncrypt(time.Now().Unix()) {
			return Response{}, errors.New("A recipient key is expired, revoked or cannot encrypt")
		}
		if !seen[key.GetFingerprint()] {
			builder.Recipient(key)
			seen[key.GetFingerprint()] = true
		}
		delete(recipients, item.JID)
	}
	if len(recipients) != 0 {
		return Response{}, errors.New("Encrypt to both the recipient and the sender's own keys")
	}
	pad, err := randomPadding(rand.Reader)
	if err != nil {
		return Response{}, err
	}
	p := payload{Body: &textBody{Text: r.Body}}
	if r.URL != "" {
		p.OOB = &outOfBand{URL: r.URL}
	}
	if r.Correction != "" {
		p.Correction = &correction{ID: r.Correction}
	}
	plain, err := xml.Marshal(signcrypt{To: addresses, Time: []timestamp{{time.Now().UTC().Format(time.RFC3339)}}, Padding: pad, Payload: []payload{p}})
	if err != nil {
		return Response{}, err
	}
	defer clear(plain)
	if len(plain) > MaxMessage {
		return Response{}, errors.New("OpenPGP message is too large after XML encoding")
	}
	handle, err := builder.New()
	if err != nil {
		return Response{}, err
	}
	defer handle.ClearPrivateParams()
	message, err := handle.Encrypt(plain)
	if err != nil {
		return Response{}, errors.New("OpenPGP signing/encryption failed")
	}
	return Response{Data: message.Bytes(), Fingerprint: strings.ToUpper(secret.GetFingerprint())}, nil
}

func decrypt(r Request) (Response, error) {
	if !validJID(r.Sender) || !validJID(r.Recipient) || len(r.Data) > MaxMessage*2 || len(r.SecretKeys) == 0 {
		return Response{}, errors.New("Missing OpenPGP key or invalid message")
	}
	when := r.VerificationTime
	if when == 0 {
		when = time.Now().Unix()
	}
	builder := pgp().Decryption().MaxDecompressedMessageSize(MaxMessage).VerifyTime(when)
	for _, data := range r.SecretKeys {
		key, err := unlocked(data, "")
		if err != nil {
			return Response{}, err
		}
		defer key.ClearPrivateParams()
		builder.DecryptionKey(key)
	}
	for _, item := range r.PublicKeys {
		if item.JID != r.Sender {
			continue
		}
		key, err := crypto.NewKey(item.Data)
		if err != nil {
			return Response{}, errors.New("Invalid verification key")
		}
		if key.IsPrivate() {
			key.ClearPrivateParams()
			return Response{}, errors.New("Verification keys must be public")
		}
		// Historic public-key versions can contain expired/revoked UIDs.
		// They are retained for old archives, but only versions valid at the
		// archived message time may verify that message.
		if identity(key, r.Sender, when) == nil {
			builder.VerificationKey(key)
		}
	}
	handle, err := builder.New()
	if err != nil {
		return Response{}, err
	}
	defer handle.ClearPrivateParams()
	result, err := handle.Decrypt(r.Data, crypto.Bytes)
	if err != nil {
		return Response{}, errors.New("OpenPGP message could not be decrypted")
	}
	// Decrypt() may succeed despite a bad/missing signature. Never release that data.
	if result.SignatureError() != nil || result.SignedByKey() == nil {
		return Response{}, errors.New("OpenPGP signature is missing, untrusted or invalid")
	}
	if err := identity(result.SignedByKey(), r.Sender, when); err != nil {
		return Response{}, err
	}
	plain := result.Bytes()
	defer clear(plain)
	var envelope signcrypt
	decoder := xml.NewDecoder(bytes.NewReader(plain))
	if err := decoder.Decode(&envelope); err != nil {
		return Response{}, errors.New("Invalid OpenPGP signcrypt envelope")
	}
	// No extra root, processing instruction, or DTD after the signed envelope.
	for {
		token, err := decoder.Token()
		if err == io.EOF {
			break
		}
		if err != nil {
			return Response{}, errors.New("Invalid OpenPGP envelope tail")
		}
		if data, ok := token.(xml.CharData); !ok || strings.TrimSpace(string(data)) != "" {
			return Response{}, errors.New("Unexpected OpenPGP envelope content")
		}
	}
	if len(envelope.Time) != 1 || len(envelope.Payload) != 1 {
		return Response{}, errors.New("Invalid OpenPGP envelope cardinality")
	}
	stamp, err := time.Parse(time.RFC3339Nano, envelope.Time[0].Stamp)
	if err != nil || abs(stamp.Unix()-result.SignatureCreationTime()) > 600 {
		return Response{}, errors.New("OpenPGP signed timestamps do not agree")
	}
	addressed := false
	for _, to := range envelope.To {
		if to.JID == r.Recipient {
			addressed = true
		}
	}
	if !addressed {
		return Response{}, errors.New("OpenPGP recipient does not match the outer message")
	}
	p := envelope.Payload[0]
	if p.Body == nil {
		p.Body = p.ServerBody
	}
	if p.Body == nil {
		return Response{}, errors.New("OpenPGP message contains no body")
	}
	response := Response{Body: p.Body.Text, Fingerprint: strings.ToUpper(result.SignedByKey().GetFingerprint())}
	if p.OOB != nil {
		response.URL = p.OOB.URL
	}
	if p.Correction != nil {
		response.Correction = p.Correction.ID
	}
	if response.Correction != r.Correction {
		return Response{}, errors.New("Unsigned message correction does not match its signed payload")
	}
	return response, nil
}
func abs(value int64) int64 {
	if value < 0 {
		return -value
	}
	return value
}

func Fingerprint(data []byte) string { return strings.ToUpper(hex.EncodeToString(data)) }

// Trusted contact keys travel only inside the password-encrypted backup. They
// restore historical signature verification, without advertising old keys anew.
func checkPublicBackup(keys []Key) error {
	if len(keys) > 4096 {
		return errors.New("Too many contact keys in backup")
	}
	for _, item := range keys {
		key, err := crypto.NewKey(item.Data)
		if err != nil {
			return errors.New("Invalid backup contact key")
		}
		if key.IsPrivate() {
			key.ClearPrivateParams()
			return errors.New("Backup contact keys must be public")
		}
		if !validJID(item.JID) {
			return errors.New("Invalid backup contact binding")
		}
		if item.LegacyOnly != nil && *item.LegacyOnly {
			if err := legacyIdentity(key); err != nil {
				return err
			}
		} else if err := identity(key, item.JID, 0); err != nil {
			return err
		}
	}
	return nil
}

// XEP-0373 recommends padding with both random contents and random length.
func randomPadding(random io.Reader) (string, error) {
	var size [1]byte
	if _, err := io.ReadFull(random, size[:]); err != nil {
		return "", err
	}
	pad := make([]byte, 16+int(size[0]))
	if _, err := io.ReadFull(random, pad); err != nil {
		return "", err
	}
	return base64.StdEncoding.EncodeToString(pad), nil
}
