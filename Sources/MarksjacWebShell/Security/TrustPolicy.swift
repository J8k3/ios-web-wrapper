import CryptoKit
import Foundation
import Security

/// How a TLS server certificate is judged.
///
/// Devices on a home network can't get publicly trusted certificates, so the
/// app pins the device's own certificate: the SHA-256 of its leaf certificate
/// is recorded the first time the person connects with a working token, and
/// every later connection must present that same certificate.
public enum TrustPolicy {
    /// Normal system validation (public websites).
    case system
    /// Accept only a certificate whose SHA-256 fingerprint matches.
    case pinned(sha256: String)
    /// Accept a publicly trusted certificate normally; otherwise accept the
    /// certificate presented and report its fingerprint so it can be pinned.
    /// Only used while pairing, never for an already paired device.
    case trustOnFirstUse

    public struct Outcome {
        public let disposition: URLSession.AuthChallengeDisposition
        public let credential: URLCredential?
        /// The leaf fingerprint to pin, when trust-on-first-use accepted a certificate.
        public let fingerprintToPin: String?
        public let rejectedForPinMismatch: Bool
    }

    /// Evaluates a challenge. Never blocks for `.system` or `.pinned`, so it is
    /// safe on the main thread for those cases.
    public func evaluate(_ challenge: URLAuthenticationChallenge) -> Outcome {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = space.serverTrust else {
            return Outcome(disposition: .performDefaultHandling, credential: nil, fingerprintToPin: nil, rejectedForPinMismatch: false)
        }

        switch self {
        case .system:
            return Outcome(disposition: .performDefaultHandling, credential: nil, fingerprintToPin: nil, rejectedForPinMismatch: false)

        case .pinned(let expected):
            guard let actual = Self.leafFingerprint(trust), Self.fingerprintsMatch(actual, expected) else {
                return Outcome(disposition: .cancelAuthenticationChallenge, credential: nil, fingerprintToPin: nil, rejectedForPinMismatch: true)
            }
            return Outcome(disposition: .useCredential, credential: URLCredential(trust: trust), fingerprintToPin: nil, rejectedForPinMismatch: false)

        case .trustOnFirstUse:
            // May block (revocation checks), so only call from a background queue.
            if SecTrustEvaluateWithError(trust, nil) {
                return Outcome(disposition: .performDefaultHandling, credential: nil, fingerprintToPin: nil, rejectedForPinMismatch: false)
            }
            guard let actual = Self.leafFingerprint(trust) else {
                return Outcome(disposition: .cancelAuthenticationChallenge, credential: nil, fingerprintToPin: nil, rejectedForPinMismatch: false)
            }
            return Outcome(disposition: .useCredential, credential: URLCredential(trust: trust), fingerprintToPin: actual, rejectedForPinMismatch: false)
        }
    }

    static func leafFingerprint(_ trust: SecTrust) -> String? {
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first else { return nil }
        let der = SecCertificateCopyData(leaf) as Data
        return SHA256.hash(data: der).map { String(format: "%02x", $0) }.joined()
    }

    static func fingerprintsMatch(_ lhs: String, _ rhs: String) -> Bool {
        let normalize = { (value: String) in value.lowercased().filter(\.isHexDigit) }
        let a = Array(normalize(lhs).utf8), b = Array(normalize(rhs).utf8)
        guard a.count == b.count, !a.isEmpty else { return false }
        return zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    /// `AB:CD:…` grouping for showing a fingerprint to a person.
    public static func displayFingerprint(_ hex: String) -> String {
        stride(from: 0, to: hex.count, by: 2).map { offset -> String in
            let start = hex.index(hex.startIndex, offsetBy: offset)
            let end = hex.index(start, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            return hex[start..<end].uppercased()
        }.joined(separator: ":")
    }
}
