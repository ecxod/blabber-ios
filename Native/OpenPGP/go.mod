module xmpp.de/blabber/openpgp

go 1.26.0

toolchain go1.27.5

require (
	github.com/ProtonMail/go-crypto v1.5.2
	github.com/ProtonMail/gopenpgp/v3 v3.5.2
	github.com/coyim/otr3 v0.0.0-20260317173733-2db8f2c31b07
)

require (
	github.com/awnumar/memcall v0.5.0 // indirect
	github.com/cloudflare/circl v1.6.5 // indirect
	github.com/coyim/constbn v0.0.0-20251201142907-b19b950d1e1c // indirect
	golang.org/x/crypto v0.60.0 // indirect
	golang.org/x/sys v0.50.0 // indirect
)

replace github.com/coyim/otr3 => ./third_party/otr3
