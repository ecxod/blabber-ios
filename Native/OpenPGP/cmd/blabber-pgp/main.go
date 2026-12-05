// A local test/interoperability tool. Secrets travel on stdin, never argv.
package main

import (
	"fmt"
	"io"
	"os"
	"xmpp.de/blabber/openpgp/internal/engine"
)

func main() {
	request, err := io.ReadAll(io.LimitReader(os.Stdin, engine.MaxRequest+1))
	if err != nil {
		os.Exit(1)
	}
	defer clear(request)
	fmt.Println(string(engine.Execute(request)))
}
