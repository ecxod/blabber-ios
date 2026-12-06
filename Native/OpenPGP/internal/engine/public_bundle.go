// Standard public-key collections exported by Kleopatra/GnuPG/OpenKeychain.
// Parsing never assigns owners, trusts keys or changes the private-key store.
package engine

import (
	"bytes"
	"errors"
	"io"
	"sort"
	"strings"
	"time"

	"github.com/ProtonMail/go-crypto/openpgp/armor"
	"github.com/ProtonMail/go-crypto/openpgp/packet"
	openpgp "github.com/ProtonMail/go-crypto/openpgp/v2"
	"github.com/ProtonMail/gopenpgp/v3/crypto"
	"github.com/ProtonMail/gopenpgp/v3/profile"
)

const maxTransfer = 16 * 1024 * 1024
const maxTransferKeys = 256

type TransferKey struct {
	Fingerprint string   `json:"fingerprint"`
	Data        []byte   `json:"data"`
	IsPrivate   bool     `json:"isPrivate"`
	Identities  []string `json:"identities"`
}

func readKeyBundle(data []byte) (Response, error) {
	keys, err := parseKeyBundle(data)
	if err != nil {
		return Response{}, err
	}
	// A single private-key attachment keeps the established own-key import.
	// A collection is deliberately public-only; never import secret material as
	// a contact key or silently take the first key from a mixed collection.
	if len(keys) > 1 {
		for _, key := range keys {
			if key.IsPrivate {
				return Response{}, errors.New("This collection contains private keys. Use the existing private-key import for one key at a time.")
			}
		}
	}
	return Response{TransferKeys: keys}, nil
}

func parseKeyBundle(data []byte) ([]TransferKey, error) {
	if len(data) == 0 || len(data) > maxTransfer {
		return nil, errors.New("Key file is too large or empty")
	}
	var keys []TransferKey
	var parse func([]byte) error
	parse = func(binary []byte) error {
		reader := packet.NewReader(bytes.NewReader(binary))
		for {
			entity, err := openpgp.ReadEntity(reader)
			if err == io.EOF {
				break
			}
			if err != nil {
				return errors.New("Invalid or unsupported OpenPGP key bundle")
			}
			key, err := crypto.NewKeyFromEntity(entity)
			if err != nil {
				return errors.New("Invalid OpenPGP key")
			}
			serialized, err := key.Serialize()
			item := TransferKey{Fingerprint: strings.ToUpper(key.GetFingerprint()), Data: serialized, IsPrivate: key.IsPrivate(), Identities: []string{}}
			for name, id := range key.GetEntity().Identities {
				if _, err := id.LatestValidSelfCertification(time.Time{}, profile.RFC4880().KeyGenerationConfig(0)); err == nil {
					item.Identities = append(item.Identities, name)
				}
				if len(item.Identities) > 64 {
					key.ClearPrivateParams()
					return errors.New("Too many identities in this key")
				}
			}
			sort.Strings(item.Identities)
			version := key.GetVersion()
			key.ClearPrivateParams()
			if err != nil || version != 4 {
				return errors.New("Unsupported OpenPGP key version or encoding")
			}
			keys = append(keys, item)
			if len(keys) > maxTransferKeys {
				return errors.New("Too many keys in this backup")
			}
		}
		return nil
	}
	rest := bytes.TrimSpace(data)
	if len(rest) > 0 && rest[0] < 0x80 {
		if begin := bytes.Index(rest, []byte("-----BEGIN ")); begin >= 0 {
			rest = rest[begin:]
		}
	}
	if bytes.HasPrefix(rest, []byte("-----BEGIN ")) && !bytes.HasPrefix(rest, []byte("-----BEGIN PGP ")) {
		return nil, errors.New("This file contains an X.509 or PEM certificate, not OpenPGP keys.")
	}
	if bytes.HasPrefix(rest, []byte("-----BEGIN PGP ")) {
		for len(rest) > 0 {
			var kind string
			for _, candidate := range []string{"PUBLIC", "PRIVATE"} {
				if bytes.HasPrefix(rest, []byte("-----BEGIN PGP "+candidate+" KEY BLOCK-----")) {
					kind = candidate
					break
				}
			}
			if kind == "" {
				return nil, errors.New("Backup does not contain only transferable OpenPGP keys")
			}
			end := []byte("-----END PGP " + kind + " KEY BLOCK-----")
			at := bytes.Index(rest, end)
			if at < 0 {
				return nil, errors.New("Incomplete OpenPGP key block")
			}
			block, err := armor.Decode(bytes.NewReader(rest[:at+len(end)]))
			if err != nil {
				return nil, errors.New("Invalid OpenPGP armor")
			}
			binary, err := io.ReadAll(io.LimitReader(block.Body, maxTransfer+1))
			if err != nil || len(binary) > maxTransfer {
				return nil, errors.New("Invalid or oversized key block")
			}
			err = parse(binary)
			clear(binary)
			if err != nil {
				return nil, err
			}
			rest = bytes.TrimSpace(rest[at+len(end):])
		}
	} else if err := parse(data); err != nil {
		return nil, err
	}
	if len(keys) == 0 {
		return nil, errors.New("Backup contains no OpenPGP keys")
	}
	return keys, nil
}

func exportPublicBundle(keys []Key) (Response, error) {
	if len(keys) == 0 || len(keys) > maxTransferKeys {
		return Response{}, errors.New("Choose between 1 and 256 public keys")
	}
	var binary bytes.Buffer
	for _, entry := range keys {
		key, err := readSingleKey(entry.Data)
		if err != nil {
			return Response{}, errors.New("Invalid public key in collection")
		}
		if key.IsPrivate() {
			key.ClearPrivateParams()
			return Response{}, errors.New("Public-key export must not contain private keys")
		}
		data, err := key.GetPublicKey()
		if err != nil {
			return Response{}, errors.New("Could not export public keys")
		}
		binary.Write(data)
		if binary.Len() > maxTransfer/2 {
			return Response{}, errors.New("Key collection is too large")
		}
	}
	var out bytes.Buffer
	writer, err := armor.Encode(&out, openpgp.PublicKeyType, nil)
	if err != nil {
		return Response{}, errors.New("Could not export public keys")
	}
	if _, err = writer.Write(binary.Bytes()); err != nil {
		return Response{}, err
	}
	if err = writer.Close(); err != nil {
		return Response{}, err
	}
	return Response{Data: out.Bytes()}, nil
}
