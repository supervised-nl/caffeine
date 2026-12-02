// Ed25519 signing for Caffeine updates (CryptoKit, no dependencies).
//
//   swift Tools/sign-update.swift genkey <private-key-file>
//       Creates a new key pair. Writes the private key (base64) to the file
//       (mode 600) and prints only the public key, which goes into Updater.swift.
//
//   swift Tools/sign-update.swift sign <file>
//       Prints the base64 signature of <file>. Reads the private key (base64)
//       from the CAFFEINE_SIGNING_KEY environment variable.

import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count == 3 else { fail("Usage: sign-update.swift genkey <keyfile> | sign <file>") }

switch args[1] {
case "genkey":
    let path = args[2]
    guard !FileManager.default.fileExists(atPath: path) else { fail("\(path) already exists; not overwriting.") }
    let key = Curve25519.Signing.PrivateKey()
    let created = FileManager.default.createFile(
        atPath: path,
        contents: Data(key.rawRepresentation.base64EncodedString().utf8),
        attributes: [.posixPermissions: 0o600])
    guard created else { fail("Could not write \(path)") }
    print(key.publicKey.rawRepresentation.base64EncodedString())

case "sign":
    guard let encoded = ProcessInfo.processInfo.environment["CAFFEINE_SIGNING_KEY"],
          let raw = Data(base64Encoded: encoded.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
    else { fail("CAFFEINE_SIGNING_KEY is missing or invalid.") }
    guard let data = FileManager.default.contents(atPath: args[2]) else { fail("Cannot read \(args[2])") }
    guard let signature = try? key.signature(for: data) else { fail("Signing failed.") }
    print(signature.base64EncodedString())

default:
    fail("Unknown command \(args[1])")
}
