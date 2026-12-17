// pqverify checks a BEP-736 precompile input exactly as bsc v1.8.3 does (core/vm/contracts_pq.go),
// using the same library version (cloudflare/circl v1.6.5). Used by the Foundry mock through vm.ffi.
//
//	usage: pqverify <71|72> <0x input>
//	prints 0x01 if the input verifies, 0x00 otherwise.
package main

import (
	"encoding/hex"
	"fmt"
	"os"
	"strings"

	"github.com/cloudflare/circl/sign/mldsa/mldsa65"
	"github.com/cloudflare/circl/sign/slhdsa"
)

func main() {
	if len(os.Args) != 3 {
		fmt.Fprintln(os.Stderr, "usage: pqverify <71|72> <0x input>")
		os.Exit(2)
	}
	in, err := hex.DecodeString(strings.TrimPrefix(os.Args[2], "0x"))
	if err != nil {
		fmt.Fprintln(os.Stderr, "bad hex")
		os.Exit(2)
	}
	ok := false
	switch os.Args[1] {
	case "71":
		const msgEnd = mldsa65.PublicKeySize + 32
		if len(in) == msgEnd+mldsa65.SignatureSize {
			var pk mldsa65.PublicKey
			if pk.UnmarshalBinary(in[:mldsa65.PublicKeySize]) == nil {
				ok = mldsa65.Verify(&pk, in[mldsa65.PublicKeySize:msgEnd], nil, in[msgEnd:])
			}
		}
	case "72":
		const msgEnd = 32 + 32
		if len(in) == msgEnd+7856 {
			pk := slhdsa.PublicKey{ID: slhdsa.SHA2_128s}
			if pk.UnmarshalBinary(in[:32]) == nil {
				ok = slhdsa.Verify(&pk, slhdsa.NewMessage(in[32:msgEnd]), in[msgEnd:], nil)
			}
		}
	default:
		fmt.Fprintln(os.Stderr, "algorithm must be 71 or 72")
		os.Exit(2)
	}
	if ok {
		fmt.Println("01")
	} else {
		fmt.Println("00")
	}
}
