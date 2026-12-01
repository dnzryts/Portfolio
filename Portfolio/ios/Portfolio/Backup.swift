import Foundation
import CryptoKit
import CommonCrypto
import Security

/// Password-protected backups in the Android app's format: "PPBK1" + salt(16) + iv(12) + AES-GCM(ciphertext + tag),
/// key = PBKDF2-HMAC-SHA256(password, salt, 60000 rounds, 32 bytes).
enum Backup {
    private static let magic = Data("PPBK1".utf8)
    private static let rounds: UInt32 = 60000

    enum Failure: LocalizedError {
        case notBackup, wrongPassword, crypto
        var errorDescription: String? {
            switch self {
            case .notBackup: return "This isn't a Portfolio backup file."
            case .wrongPassword: return "Wrong password, or the file is damaged."
            case .crypto: return "Couldn't create the key."
            }
        }
    }

    static func isEncrypted(_ d: Data) -> Bool {
        d.count > magic.count + 28 && d.prefix(magic.count) == magic
    }

    private static func key(_ password: String, _ salt: Data) throws -> SymmetricKey {
        var out = [UInt8](repeating: 0, count: 32)
        let pw = Array(password.utf8).map { CChar(bitPattern: $0) }
        let saltBytes = [UInt8](salt)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pw, pw.count, saltBytes, saltBytes.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &out, out.count)
        if status != Int32(kCCSuccess) { throw Failure.crypto }
        return SymmetricKey(data: Data(out))
    }

    static func decrypt(_ d: Data, password: String) throws -> Data {
        guard isEncrypted(d) else { throw Failure.notBackup }
        let bytes = [UInt8](d)
        let m = magic.count
        let salt = Data(bytes[m..<(m + 16)])
        let iv = Data(bytes[(m + 16)..<(m + 28)])
        let body = Data(bytes[(m + 28)...])
        guard body.count > 16 else { throw Failure.notBackup }
        do {
            let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: iv),
                                            ciphertext: body.prefix(body.count - 16),
                                            tag: body.suffix(16))
            return try AES.GCM.open(box, using: try key(password, salt))
        } catch let e as Failure {
            throw e
        } catch {
            throw Failure.wrongPassword
        }
    }

    static func encrypt(_ plain: Data, password: String) throws -> Data {
        var salt = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, salt.count, &salt)
        let nonce = AES.GCM.Nonce()
        let box = try AES.GCM.seal(plain, using: try key(password, Data(salt)), nonce: nonce)
        var out = magic
        out.append(Data(salt))
        out.append(nonce.withUnsafeBytes { Data($0) })
        out.append(box.ciphertext)
        out.append(box.tag)
        return out
    }
}
