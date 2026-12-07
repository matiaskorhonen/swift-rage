import Foundation
import Testing
import SwiftRage

/// Tests for hybrid post-quantum (ML-KEM-768 + X25519) identities and recipients.
@Suite("Post-Quantum Keys")
struct PostQuantumTests {
    let plaintext = "Hello, post-quantum SwiftRage!"

    @Test("Generate a post-quantum identity")
    func generate() throws {
        let identity = try AgeIdentity.generate(keyType: .postQuantum)
        let info = try identity.info()

        #expect(identity.keyData.hasPrefix("AGE-SECRET-KEY-PQ-1"))
        #expect(identity.keyType == .postQuantum)
        #expect(info.recipient.hasPrefix("age1pq1"))
        #expect(info.keyType == AgeIdentityInfo.postQuantumKeyType)
        #expect(try identity.toRecipient().keyData == info.recipient)
        #expect(try AgeIdentity.parse(identity.keyData) == identity)
    }

    @Test("Generating defaults to post-quantum")
    func defaultKeyType() throws {
        let identity = try AgeIdentity.generate()

        #expect(identity.keyType == .postQuantum)
        #expect(try identity.info().keyType == AgeIdentityInfo.postQuantumKeyType)
    }

    @Test("Generate a classic x25519 identity")
    func generateX25519() throws {
        let identity = try AgeIdentity.generate(keyType: .x25519)
        let info = try identity.info()

        #expect(identity.keyData.hasPrefix("AGE-SECRET-KEY-1"))
        #expect(identity.keyType == .x25519)
        #expect(info.recipient.hasPrefix("age1") && !info.recipient.hasPrefix("age1pq1"))
        #expect(info.keyType == AgeIdentityInfo.x25519KeyType)
    }

    @Test("Parse a post-quantum identity and recipient made by the age CLI")
    func parseFixture() throws {
        let identity = try AgeIdentity.parse(Fixtures.string("pq-identity.txt"))
        let recipient = try identity.toRecipient()

        #expect(identity.keyType == .postQuantum)
        #expect(try AgeRecipient.parse(recipient.keyData) == recipient)
    }

    @Test("Round trip with post-quantum recipients", arguments: [false, true])
    func roundTrip(armor: Bool) throws {
        let directory = try TemporaryDirectory()
        let input = try directory.write(plaintext, to: "input.txt")
        let encrypted = directory.file("encrypted.age")
        let alice = try AgeIdentity.generate(keyType: .postQuantum)
        let bob = try AgeIdentity.generate(keyType: .postQuantum)

        try AgeEncryption.encryptFile(
            inputURL: input,
            outputURL: encrypted,
            recipients: [alice.toRecipient(), bob.toRecipient()],
            armor: armor
        )

        let metadata = try AgeFileMetadata.parse(fileURL: encrypted)
        #expect(metadata.isArmored == armor)
        #expect(metadata.stanzaTypes == ["mlkem768x25519"])

        for identity in [alice, bob] {
            let decrypted = try AgeDecryption.decryptFile(inputURL: encrypted, identities: [identity])
            defer { try? FileManager.default.removeItem(at: decrypted) }
            #expect(try String(contentsOf: decrypted, encoding: .utf8) == plaintext)
        }

        let stranger = try AgeIdentity.generate(keyType: .postQuantum)
        expectAgeError(.noMatchingIdentity) {
            try AgeDecryption.decryptFile(inputURL: encrypted, identities: [stranger])
        }
    }

    @Test("Decrypt a file encrypted to a post-quantum key by the age CLI")
    func decryptFixture() throws {
        let identity = try AgeIdentity.parse(Fixtures.string("pq-identity.txt"))
        let classic = try AgeIdentity.generate(keyType: .x25519)
        let directory = try TemporaryDirectory()

        let decrypted = try AgeDecryption.decryptFile(
            inputURL: Fixtures.url("pq.age.txt"),
            identities: [classic, identity],
            outputDirectory: directory.url
        )

        #expect(try String(contentsOf: decrypted, encoding: .utf8) == Fixtures.agePlaintext)
    }

    @Test("Mixing post-quantum and classic recipients throws incompatibleRecipients")
    func mixedRecipients() throws {
        let directory = try TemporaryDirectory()
        let input = try directory.write(plaintext, to: "input.txt")
        let encrypted = directory.file("encrypted.age")
        let pq = try AgeIdentity.generate(keyType: .postQuantum).toRecipient()
        let x25519 = try AgeIdentity.generate(keyType: .x25519).toRecipient()
        let ssh = try AgeRecipient.parse(AgeSSHIdentity.parse(Fixtures.string("ed25519")).publicKey)

        for recipients in [[pq, x25519], [ssh, pq]] {
            expectAgeError(.incompatibleRecipients) {
                try AgeEncryption.encryptFile(inputURL: input, outputURL: encrypted, recipients: recipients)
            }
            #expect(!FileManager.default.fileExists(atPath: encrypted.path(percentEncoded: false)))
        }
    }

    @Test("Invalid post-quantum keys are rejected")
    func invalidKeys() {
        expectAgeError(.invalidKey) { try AgeIdentity.parse("AGE-SECRET-KEY-PQ-1INVALID") }
        expectAgeError(.invalidRecipient) { try AgeRecipient.parse("age1pq1invalid") }
    }
}
