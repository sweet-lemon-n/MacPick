import Foundation
import CryptoKit

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    fail("usage: update-signing.swift generate | sign <sha256hex> <keyfile>")
}

switch args[1] {
case "generate":
    let key = Curve25519.Signing.PrivateKey()
    print("private_base64=\(key.rawRepresentation.base64EncodedString())")
    print("public_base64=\(key.publicKey.rawRepresentation.base64EncodedString())")
case "sign":
    guard args.count == 4 else { fail("usage: sign <sha256hex> <keyfile>") }
    let raw = try String(contentsOfFile: args[3], encoding: .utf8)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let keyData = Data(base64Encoded: raw) else { fail("keyfile is not base64") }
    let key = try Curve25519.Signing.PrivateKey(rawRepresentation: keyData)
    var digest = Data()
    var index = args[2].startIndex
    while index < args[2].endIndex {
        let next = args[2].index(index, offsetBy: 2, limitedBy: args[2].endIndex) ?? args[2].endIndex
        guard let byte = UInt8(args[2][index..<next], radix: 16) else { fail("bad sha256 hex") }
        digest.append(byte)
        index = next
    }
    print(try key.signature(for: digest).base64EncodedString())
case "verify":
    guard args.count == 5,
          let pub = Data(base64Encoded: args[2]),
          let sig = Data(base64Encoded: args[4]) else { fail("bad args") }
    var data = Data()
    var index = args[3].startIndex
    while index < args[3].endIndex {
        let next = args[3].index(index, offsetBy: 2, limitedBy: args[3].endIndex) ?? args[3].endIndex
        guard let byte = UInt8(args[3][index..<next], radix: 16) else { fail("bad sha256 hex") }
        data.append(byte)
        index = next
    }
    let key = try Curve25519.Signing.PublicKey(rawRepresentation: pub)
    print(key.isValidSignature(sig, for: data) ? "valid" : "invalid")
default:
    fail("unknown command")
}
