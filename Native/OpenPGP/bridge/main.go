package main

/*
#include <stdlib.h>
#include <string.h>
*/
import "C"
import (
	"unsafe"
	"xmpp.de/blabber/openpgp/internal/engine"
)

//export BlabberPGPExecute
func BlabberPGPExecute(input *C.char, length C.int) *C.char {
	if input == nil || length < 0 || length > engine.MaxRequest {
		return C.CString(`{"error":"Invalid OpenPGP input"}`)
	}
	request := C.GoBytes(unsafe.Pointer(input), length)
	defer clear(request)
	return C.CString(string(engine.Execute(request)))
}

//export BlabberPGPFree
func BlabberPGPFree(pointer *C.char) {
	if pointer != nil {
		C.memset(unsafe.Pointer(pointer), 0, C.strlen(pointer))
		C.free(unsafe.Pointer(pointer))
	}
}
func main() {}
