package engine

// XEP-0027 uses a raw message body, not an OX signcrypt envelope. Keep
// identity() and decrypt() unchanged so the protocols cannot be confused.
import (
	"bytes"
	"encoding/xml"
	"errors"
	"github.com/ProtonMail/gopenpgp/v3/constants"
	"github.com/ProtonMail/gopenpgp/v3/crypto"
	"github.com/ProtonMail/gopenpgp/v3/profile"
	"strings"
	"time"
	"unicode/utf8"
)

func legacyIdentity(key *crypto.Key) error {
	if key.GetVersion() != 4 {
		return errors.New("Unsupported OpenPGP key version")
	}
	for _, id := range key.GetEntity().Identities {
		if _, err := id.LatestValidSelfCertification(time.Time{}, profile.RFC4880().KeyGenerationConfig(0)); err == nil {
			return nil
		}
	}
	return errors.New("OpenPGP key has no valid self-certified identity")
}
func inspectLegacy(r Request) (Response, error) {
	key, err := readSingleKey(r.Key)
	if err != nil {
		return Response{}, errors.New("Invalid public key")
	}
	defer key.ClearPrivateParams()
	if key.IsPrivate() {
		return Response{}, errors.New("Only public keys may be assigned to contacts")
	}
	if err := legacyIdentity(key); err != nil {
		return Response{}, err
	}
	response, err := describe(key)
	if err != nil {
		return Response{}, err
	}
	for _, id := range key.GetEntity().Identities {
		if _, err := id.LatestValidSelfCertification(time.Time{}, profile.RFC4880().KeyGenerationConfig(0)); err == nil && id.UserId != nil && id.UserId.Email != "" {
			response.Emails = append(response.Emails, id.UserId.Email)
		}
	}
	return response, nil
}
func encryptLegacy(r Request) (Response, error) {
	if !validJID(r.Account) || !validJID(r.Recipient) || len(r.Body) > MaxMessage || !utf8.ValidString(r.Body) || r.Correction != "" {
		return Response{}, errors.New("Invalid classic OpenPGP message; corrections are not authenticated by XEP-0027")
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
	required := map[string]bool{r.Account: true}
	recipients := r.Recipients
	if len(recipients) == 0 {
		recipients = []string{r.Recipient}
	}
	if len(recipients) > 256 || len(r.PublicKeys) > 4096 {
		return Response{}, errors.New("Too many recipients")
	}
	for _, jid := range recipients {
		if !validJID(jid) {
			return Response{}, errors.New("Invalid recipient")
		}
		required[jid] = true
	}
	seen := map[string]bool{}
	for _, item := range r.PublicKeys {
		if _, ok := required[item.JID]; !ok {
			continue
		}
		key, err := readSingleKey(item.Data)
		if err != nil {
			return Response{}, errors.New("Invalid recipient key")
		}
		if key.IsPrivate() {
			key.ClearPrivateParams()
			return Response{}, errors.New("Recipient keys must be public")
		}
		if err := legacyIdentity(key); err != nil {
			return Response{}, err
		}
		if !key.CanEncrypt(time.Now().Unix()) {
			return Response{}, errors.New("A recipient key is revoked, expired or cannot encrypt")
		}
		if !seen[key.GetFingerprint()] {
			builder.Recipient(key)
			seen[key.GetFingerprint()] = true
		}
		required[item.JID] = false
	}
	for _, missing := range required {
		if missing {
			return Response{}, errors.New("Encrypt to every recipient and the sender's own keys")
		}
	}
	handle, err := builder.New()
	if err != nil {
		return Response{}, err
	}
	defer handle.ClearPrivateParams()
	encoded, err := handle.Encrypt([]byte(r.Body))
	if err != nil {
		return Response{}, errors.New("Classic OpenPGP encryption failed")
	}
	return Response{Data: encoded.Bytes(), Fingerprint: strings.ToUpper(secret.GetFingerprint()), Signed: true}, nil
}

// Attachments have a separate binary result and bounded decompression budget.
const MaxLegacyAttachment = 16 * 1024 * 1024
const MaxLegacyAttachmentCiphertext = 20 * 1024 * 1024

func decryptLegacy(r Request) (Response, error) {
	return decryptLegacyPayload(r, false)
}
func decryptLegacyPayload(r Request, attachment bool) (Response, error) {
	maxPlain, maxCipher := MaxMessage, MaxMessage*2
	if attachment {
		maxPlain, maxCipher = MaxLegacyAttachment, MaxLegacyAttachmentCiphertext
	}
	if !validJID(r.Sender) || !validJID(r.Recipient) || len(r.Data) > maxCipher || len(r.SecretKeys) == 0 || len(r.SecretKeys) > 256 {
		return Response{}, errors.New("Invalid classic OpenPGP ciphertext")
	}
	builder := pgp().Decryption().MaxDecompressedMessageSize(int64(maxPlain))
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
		key, err := readSingleKey(item.Data)
		if err != nil {
			return Response{}, err
		}
		if key.IsPrivate() {
			key.ClearPrivateParams()
			return Response{}, errors.New("Verification keys must be public")
		}
		if err := legacyIdentity(key); err != nil {
			return Response{}, err
		}
		builder.VerificationKey(key)
	}
	handle, err := builder.New()
	if err != nil {
		return Response{}, err
	}
	defer handle.ClearPrivateParams()
	result, err := handle.Decrypt(r.Data, crypto.Auto)
	if err != nil {
		return Response{}, errors.New("Classic OpenPGP decryption failed")
	}
	// An unsigned legacy peer is supported, but never treat an invalid or
	// untrusted embedded signature as if it were an unsigned message.
	signed := result.SignatureError() == nil && result.SignedByKey() != nil
	if !signed {
		status := result.SignatureErrorExplicit()
		if status == nil || status.Status != constants.SIGNATURE_NOT_SIGNED {
			return Response{}, errors.New("Classic OpenPGP signature is invalid or its key is not trusted")
		}
	}
	plain := result.Bytes()
	defer clear(plain)
	if (!attachment && !utf8.Valid(plain)) || len(plain) > maxPlain {
		return Response{}, errors.New("Invalid classic OpenPGP text")
	}
	// A replayed OX envelope must not bypass its authenticated recipient and
	// timestamp checks by being presented as a classic message.
	decoder := xml.NewDecoder(bytes.NewReader(plain))
	for i := 0; i < 32; i++ {
		token, err := decoder.Token()
		if err != nil {
			break
		}
		if start, ok := token.(xml.StartElement); ok {
			if start.Name.Space == Namespace && (start.Name.Local == "signcrypt" || start.Name.Local == "sign" || start.Name.Local == "crypt") {
				return Response{}, errors.New("An OX envelope cannot be used as a classic message")
			}
			break
		}
	}
	response := Response{Signed: signed}
	if attachment {
		// plain is wiped on return; the response must own its binary bytes.
		response.Data = append([]byte{}, plain...)
	} else {
		response.Body = string(plain)
	}
	if signed {
		response.Fingerprint = strings.ToUpper(result.SignedByKey().GetFingerprint())
	}
	return response, nil
}
func signLegacyPresence(r Request) (Response, error) {
	if !validJID(r.Account) || len(r.Data) > 16*1024 || !utf8.Valid(r.Data) {
		return Response{}, errors.New("Invalid presence text")
	}
	key, err := unlocked(r.Key, "")
	if err != nil {
		return Response{}, err
	}
	defer key.ClearPrivateParams()
	if err := identity(key, r.Account, time.Now().Unix()); err != nil {
		return Response{}, err
	}
	handle, err := pgp().Sign().SigningKey(key).Detached().Utf8().New()
	if err != nil {
		return Response{}, err
	}
	defer handle.ClearPrivateParams()
	signature, err := handle.Sign(r.Data, crypto.Bytes)
	if err != nil {
		return Response{}, err
	}
	return Response{Data: signature, Fingerprint: strings.ToUpper(key.GetFingerprint()), Signed: true}, nil
}
