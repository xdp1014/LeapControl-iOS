import Foundation
import CommonCrypto
import Security

/// 零跑 CN 云协议用到的全部密码学原语。
enum CU {

    // 登录用的 RSA 公钥（App 内置，RSA-1024 / PKCS#1 v1.5）。
    static let rsaPublicKeyBase64 = "MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQDHUIQKhkwNqJFTZPe98mC1lmpbY9r/+7PEWZg8ebqYXT3sumKRaQ0zcoTx42x0iybmCRXy4CcZrgGAbwKzwqwNw0rFquJ6c7mgQA6k3lZU3p96qBlzK7DSkoFR6mO9pjcd2hlJ8wH+IwI5b8IWWZhwVN/4cM7npG0S0zeRn3soEwIDAQAB"

    static func md5Hex(_ text: String) -> String {
        let data = Data(text.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
        data.withUnsafeBytes { raw in
            _ = CC_MD5(raw.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// MD5 十六进制串的第 8~24 位（App 的 MD5Util.getEncryptString）。
    static func md5Mid16(_ text: String) -> String {
        let hex = md5Hex(text)
        guard hex.count >= 24 else { return hex }
        let start = hex.index(hex.startIndex, offsetBy: 8)
        let end = hex.index(hex.startIndex, offsetBy: 24)
        return String(hex[start..<end])
    }

    static func sha256Hex(_ text: String) -> String {
        let data = Data(text.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { raw in
            _ = CC_SHA256(raw.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func hmacSHA256Hex(key: Data, message: String) -> String {
        let data = Data(message.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        key.withUnsafeBytes { keyRaw in
            data.withUnsafeBytes { dataRaw in
                CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA256),
                       keyRaw.baseAddress, key.count,
                       dataRaw.baseAddress, data.count,
                       &digest)
            }
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func aes128CBCEncryptBase64(plain: String, key: String, iv: String) -> String? {
        let keyData = Data(key.utf8)
        let ivData = Data(iv.utf8)
        let data = Data(plain.utf8)
        guard keyData.count == 16, ivData.count == 16 else { return nil }

        var out = Data(count: data.count + kCCBlockSizeAES128)
        var moved = 0
        let status = out.withUnsafeMutableBytes { outRaw -> Int32 in
            data.withUnsafeBytes { dataRaw -> Int32 in
                keyData.withUnsafeBytes { keyRaw -> Int32 in
                    ivData.withUnsafeBytes { ivRaw -> Int32 in
                        CCCrypt(CCOperation(kCCEncrypt),
                                CCAlgorithm(kCCAlgorithmAES),
                                CCOptions(kCCOptionPKCS7Padding),
                                keyRaw.baseAddress, keyData.count,
                                ivRaw.baseAddress,
                                dataRaw.baseAddress, data.count,
                                outRaw.baseAddress, out.count,
                                &moved)
                    }
                }
            }
        }
        guard status == Int32(kCCSuccess) else { return nil }
        return out.prefix(moved).base64EncodedString()
    }

    static func base64URLDecode(_ text: String) -> Data? {
        var s = text.replacingOccurrences(of: "-", with: "+")
                     .replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        return Data(base64Encoded: s, options: .ignoreUnknownCharacters)
    }

    static func xorHex(_ parts: [Data]) -> String? {
        guard !parts.isEmpty else { return nil }
        let n = parts.map { $0.count }.min() ?? 0
        guard n > 0 else { return nil }
        var out = [UInt8](repeating: 0, count: n)
        for i in 0..<n {
            var v: UInt8 = 0
            for p in parts { v ^= [UInt8](p)[i] }
            out[i] = v
        }
        return out.map { String(format: "%02x", $0) }.joined()
    }

    static func dataFromHex(_ hex: String) -> Data {
        var data = Data(capacity: hex.count / 2)
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            let byte = hex[idx..<next]
            if let v = UInt8(byte, radix: 16) { data.append(v) }
            idx = next
        }
        return data
    }

    static func rsaPublicKey() -> SecKey? {
        guard let der = Data(base64Encoded: rsaPublicKeyBase64) else { return nil }
        let marker = Data([0x30, 0x81, 0x89, 0x02, 0x81, 0x81])
        guard let range = der.range(of: marker) else { return nil }
        let pkcs1 = der.subdata(in: range.lowerBound..<der.count)
        let attrs: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits: 1024
        ]
        var error: Unmanaged<CFError>?
        return SecKeyCreateWithData(pkcs1 as CFData, attrs as CFDictionary, &error)
    }

    static func rsaEncryptBase64URL(_ text: String) -> String? {
        guard let key = rsaPublicKey(), let plain = text.data(using: .utf8) else { return nil }
        var error: Unmanaged<CFError>?
        guard let cipher = SecKeyCreateEncryptedData(key, .rsaEncryptionPKCS1, plain as CFData, &error) else {
            return nil
        }
        return (cipher as Data).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func urlEncode(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}
