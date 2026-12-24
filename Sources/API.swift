import Foundation

struct APIError: LocalizedError {
    let code: Int
    let message: String
    var errorDescription: String? { message }

    static func net(_ message: String) -> APIError { APIError(code: -1, message: message) }
}

struct APIResponse {
    var code: Int = -1
    var message: String = ""
    var json: [String: Any] = [:]
    var data: [String: Any] = [:]
    var http: Int = 0

    var ok: Bool { code == 0 || code == 200 }

    var msgID: String? {
        let value = (data["msgID"] ?? data["msgId"] ?? data["messageId"] ?? data["id"]) ?? json["msgID"]
        if let s = value as? String, !s.isEmpty { return s }
        if let n = value as? NSNumber { return n.stringValue }
        if let n = value as? Int { return String(n) }
        return nil
    }
}

struct Vehicle: Identifiable, Hashable {
    var vin: String = ""
    var carType: String = ""
    var nickName: String = ""
    var plate: String = ""
    var series: String = ""
    var source: String = ""
    var rightList: String = ""

    var id: String { vin }
    var displayName: String {
        if !nickName.isEmpty { return nickName }
        if !carType.isEmpty { return carType }
        return vin
    }
    var rights: [String] {
        rightList.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func parse(_ dict: [String: Any], shared: Bool) -> Vehicle? {
        let vin = (dict["vin"] as? String) ?? ""
        if vin.isEmpty { return nil }
        var v = Vehicle()
        v.vin = vin
        v.carType = (dict["carType"] as? String) ?? (dict["cartype"] as? String) ?? ""
        v.nickName = (dict["nickName"] as? String) ?? (dict["carName"] as? String) ?? (dict["vehicleName"] as? String) ?? ""
        v.plate = (dict["plateNumber"] as? String) ?? (dict["plate"] as? String) ?? ""
        v.series = (dict["seriesName"] as? String) ?? (dict["series"] as? String) ?? ""
        v.source = shared ? "shared" : "owner"
        if let rl = dict["rightList"] as? String { v.rightList = rl }
        else if let arr = dict["rightList"] as? [Any] { v.rightList = arr.map { "\($0)" }.joined(separator: ",") }
        return v
    }
}

struct Session: Codable {
    var deviceID: String = ""
    var version: String = "1.22.98"
    var subVersion: String = "3.21.3-2"
    var phone: String = ""
    var accountToken: String = ""
    var accountRefreshToken: String = ""
    var accountID: String = ""
    var userID: String = ""
    var tokenExpireAt: TimeInterval = 0
    var carToken: String = ""
    var carRefreshToken: String = ""
    var r2: String = ""
    var r3: String = ""
    var hkdfKeyHex: String = ""
    var vin: String = ""
    var carType: String = ""
    var operatePwd: String = ""
    var operatePwdMode: String = "aes"

    var tokenValid: Bool {
        tokenExpireAt == 0 || Date().timeIntervalSince1970 < tokenExpireAt - 60
    }
}

final class LeapAPI {

    static let base = "https://appgateway.leapmotor.com"
    static let apiPrefix = "/carownerservice/"
    static let accountBase = "https://appuser.leapmotor.cn/app-user"
    static let globalBase = "https://app-gw-global-master.leapmotor.com"
    static let globalPrefix = "/app/app-global-service/"
    static let signalPath = "/app/app-signal-service/signal/info/query"

    static let defaultPinKey = "f1cf0c025baec0e2"
    static let defaultPinIV = "6b6a1fe94e133fd7"

    var session: Session
    var logger: (String) -> Void = { _ in }

    init(session: Session) {
        self.session = session
        if session.deviceID.isEmpty {
            self.session.deviceID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        }
    }

    private func http(_ method: String,
                      _ urlString: String,
                      _ headers: [String: String],
                      body: Data? = nil,
                      contentType: String? = nil) async throws -> ([String: Any], Int) {
        guard let url = URL(string: urlString) else { throw APIError.net("URL 不可用") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 25
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        if let ct = contentType { request.setValue(ct, forHTTPHeaderField: "Content-Type") }
        if let body = body {
            request.httpBody = body
        } else if method != "GET" {
            request.httpBody = Data()
        }

        logger("→ \(method) \(urlString.prefix(160))")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let text = String(data: data, encoding: .utf8) ?? ""
        logger("← \(status) \(text.prefix(300))")

        if let object = try? JSONSerialization.jsonObject(with: data),
           let obj = object as? [String: Any] {
            return (obj, status)
        }
        if text.isEmpty { return ([:], status) }
        return (["_raw": text], status)
    }

    private var hkdfKey: Data { CU.dataFromHex(session.hkdfKeyHex) }

    private func signedHeaders() -> [String: String] {
        return [
            "acceptLanguage": "zh-CN",
            "channel": "1",
            "deviceType": "android",
            "source": "leapmotor",
            "timestamp": String(Int(Date().timeIntervalSince1970 * 1000)),
            "version": session.version.isEmpty ? "1.22.98" : session.version,
            "deviceId": session.deviceID
        ]
    }

    private func extraHeaders(accountScope: Bool) -> [String: String] {
        var h: [String: String] = [
            "x-region": "CN",
            "x-subversion": session.subVersion.isEmpty ? "3.21.3-2" : session.subVersion,
            "x-api-signature-version": "2.0"
        ]
        if !session.carToken.isEmpty { h["token"] = session.carToken }
        let uid = accountScope ? (session.accountID.isEmpty ? session.userID : session.accountID) : session.userID
        if !uid.isEmpty { h["userId"] = uid }
        if !session.vin.isEmpty { h["carvin"] = session.vin }
        if !session.carType.isEmpty { h["cartype"] = session.carType }
        return h
    }

    private func hmacSign(payload: [String: String], headers: [String: String]) -> String {
        var merged = payload
        merged.merge(headers) { _, new in new }
        let text = merged.keys.sorted().map { merged[$0] ?? "" }.joined()
        return CU.hmacSHA256Hex(key: hkdfKey, message: text)
    }

    private func buildHeaders(_ payload: [String: String], accountScope: Bool = false) -> [String: String] {
        var headers = signedHeaders()
        let sig = hmacSign(payload: payload, headers: headers)
        headers.merge(extraHeaders(accountScope: accountScope)) { _, new in new }
        headers["sign"] = sig
        headers["digest"] = sig
        return headers
    }

    private func queryString(_ params: [String: String]) -> String {
        params.keys.sorted().map { "\(CU.urlEncode($0))=\(CU.urlEncode(params[$0] ?? ""))" }.joined(separator: "&")
    }

    func carCall(path: String,
                 params: [String: String] = [:],
                 method: String = "GET",
                 form: Bool = false,
                 accountScope: Bool = false) async throws -> APIResponse {
        guard !session.hkdfKeyHex.isEmpty else { throw APIError(code: -2, message: "缺少签名密钥，请重新登录") }
        var url = LeapAPI.base + LeapAPI.apiPrefix + path
        var body: Data?
        if method == "GET" {
            if !params.isEmpty {
                url += (url.contains("?") ? "&" : "?") + queryString(params)
            }
        } else if form {
            body = queryString(params).data(using: .utf8)
        }
        let headers = buildHeaders(params, accountScope: accountScope)
        let (json, status) = try await http(method, url, headers, body: body,
                                            contentType: form ? "application/x-www-form-urlencoded" : nil)
        return Self.makeResponse(json, http: status)
    }

    func globalCall(_ path: String, params: [String: String] = [:]) async throws -> APIResponse {
        guard !session.hkdfKeyHex.isEmpty else { throw APIError(code: -2, message: "缺少签名密钥，请重新登录") }
        var url = LeapAPI.globalBase + LeapAPI.globalPrefix + path
        if !params.isEmpty { url += "?" + queryString(params) }
        let headers = buildHeaders(params, accountScope: true)
        let (json, status) = try await http("GET", url, headers)
        return Self.makeResponse(json, http: status)
    }

    static func makeResponse(_ json: [String: Any], http: Int) -> APIResponse {
        var r = APIResponse()
        r.json = json
        r.http = http
        r.code = intValue(json["code"]) ?? intValue(json["result"]) ?? (http == 200 ? 0 : -1)
        r.message = (json["message"] as? String) ?? (json["msg"] as? String) ?? ""
        if let d = json["data"] as? [String: Any] { r.data = d }
        return r
    }

    static func intValue(_ any: Any?) -> Int? {
        if let i = any as? Int { return i }
        if let n = any as? NSNumber { return n.intValue }
        if let s = any as? String { return Int(s) }
        if let d = any as? Double { return Int(d) }
        return nil
    }

    static func doubleValue(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String { return Double(s) }
        return nil
    }

    static func stringValue(_ any: Any?) -> String {
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        if let i = any as? Int { return String(i) }
        return ""
    }

    private var accountHeaders: [String: String] {
        [
            "APPPlatform": "Android",
            "APPVersion": session.version.isEmpty ? "1.22.98" : session.version,
            "C-VERSIONS": "APP",
            "Content-Type": "application/json;charset=UTF-8",
            "APPImei": session.deviceID
        ]
    }

    func sendSMSCode(phone: String) async throws -> APIResponse {
        guard let cipher = CU.rsaEncryptBase64URL(phone) else {
            throw APIError.net("手机号加密失败")
        }
        let url = "\(LeapAPI.accountBase)/applogin/compliance/sendmessagecode?phoneNo=\(CU.urlEncode(cipher))"
        let (json, status) = try await http("GET", url, accountHeaders)
        return Self.makeResponse(json, http: status)
    }

    func login(phone: String, smsCode: String) async throws -> APIResponse {
        guard let cipher = CU.rsaEncryptBase64URL(phone) else {
            throw APIError.net("手机号加密失败")
        }
        let q: [String: String] = [
            "phoneNoCiphertext": cipher,
            "smsCode": smsCode,
            "os": "android",
            "pageUrl": "精选",
            "deviceID": session.deviceID
        ]
        let url = "\(LeapAPI.accountBase)/applogin/check_login_with_phone?" + queryString(q)
        let (json, status) = try await http("POST", url, accountHeaders)
        let resp = Self.makeResponse(json, http: status)
        guard resp.code == 200 else { return resp }

        var vo: [String: Any] = [:]
        for key in ["appLoginVO", "appOneLoginVO", "appOtherLoginVO"] {
            if let d = resp.data[key] as? [String: Any] { vo = d; break }
        }
        if vo.isEmpty, let t = resp.data["token"] as? String, !t.isEmpty { vo = resp.data }
        let token = Self.stringValue(vo["token"] ?? vo["accessToken"])
        let uid = Self.stringValue(vo["accountId"] ?? vo["userId"] ?? vo["id"])
        guard !token.isEmpty, !uid.isEmpty else {
            throw APIError(code: resp.code, message: "登录响应不完整")
        }
        session.phone = phone
        session.accountToken = token
        session.accountRefreshToken = Self.stringValue(vo["refreshToken"])
        session.accountID = uid
        session.userID = uid
        let ttl = Self.doubleValue(vo["tokenExpired"] ?? vo["expiresIn"]) ?? 0
        session.tokenExpireAt = ttl > 0 ? Date().timeIntervalSince1970 + ttl : 0
        return resp
    }

    func refreshAccountToken() async throws -> APIResponse {
        guard !session.accountRefreshToken.isEmpty else {
            throw APIError.net("缺少 refreshToken，需要重新短信登录")
        }
        guard let cipher = CU.rsaEncryptBase64URL(session.phone) else {
            throw APIError.net("手机号加密失败")
        }
        var params: [String: String] = [
            "timespan": String(Int(Date().timeIntervalSince1970 * 1000)),
            "nonce": String(Int.random(in: 1000000...9999999)),
            "deviceID": session.deviceID,
            "refreshtoken": session.accountRefreshToken,
            "accountId": session.accountID,
            "accountNumber": cipher
        ]
        let signInput = params.keys.sorted().map { params[$0] ?? "" }.joined()
        params["signStr"] = CU.md5Mid16(signInput)
        params.removeValue(forKey: "refreshtoken")

        var headers = accountHeaders
        headers.removeValue(forKey: "Content-Type")
        headers["XFX-CDN-CROSS-REFRESH-NODE"] = session.accountRefreshToken
        headers["XFX-CDN-VRS"] = "v4"
        if !session.accountToken.isEmpty { headers["XFX-CDN-CROSS-NODE"] = session.accountToken }

        let url = "\(LeapAPI.accountBase)/appuseroperate/getnewtoken?" + queryString(params)
        let (json, status) = try await http("GET", url, headers)
        let resp = Self.makeResponse(json, http: status)
        if resp.code == 200 {
            let t = Self.stringValue(resp.data["token"])
            if !t.isEmpty {
                session.accountToken = t
                let ttl = Self.doubleValue(resp.data["tokenExpired"]) ?? 0
                session.tokenExpireAt = ttl > 0 ? Date().timeIntervalSince1970 + ttl : 0
                let rt = Self.stringValue(resp.data["refreshToken"])
                if !rt.isEmpty { session.accountRefreshToken = rt }
                if let aid = resp.data["accountId"] { session.accountID = Self.stringValue(aid) }
            }
        }
        return resp
    }

    private func exchange(path: String, body: [String: String]) async throws -> APIResponse {
        var core: [String: String] = [
            "acceptLanguage": "zh-CN",
            "channel": "1",
            "deviceType": "android",
            "source": "leapmotor",
            "timestamp": String(Int(Date().timeIntervalSince1970 * 1000)),
            "version": session.version.isEmpty ? "1.22.98" : session.version,
            "nonce": String(Int.random(in: 1000000...9999999))
        ]
        var merged = core
        merged.merge(body) { _, new in new }
        let digest = CU.sha256Hex(merged.keys.sorted().map { merged[$0] ?? "" }.joined()).uppercased()

        core["x-region"] = "CN"
        core["x-subversion"] = session.subVersion.isEmpty ? "3.21.3-2" : session.subVersion
        core["x-api-signature-version"] = "2.0"
        core["Content-Type"] = "application/json; charset=utf-8"
        core["sign"] = digest
        core["digest"] = digest

        guard let url = URL(string: LeapAPI.globalBase + "/" + path) else {
            throw APIError.net("交换地址不可用")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        for (k, v) in core { request.setValue(v, forHTTPHeaderField: k) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        logger("→ POST exchange \(path)")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let text = String(data: data, encoding: .utf8) ?? ""
        logger("← \(status) \(text.prefix(300))")
        let json: [String: Any]
        if let object = try? JSONSerialization.jsonObject(with: data),
           let dict = object as? [String: Any] {
            json = dict
        } else {
            json = [:]
        }
        let resp = Self.makeResponse(json, http: status)
        if resp.ok { applyExchange(resp) }
        return resp
    }

    func carLogin() async throws -> APIResponse {
        let accountID = session.accountID.isEmpty ? session.userID : session.accountID
        guard !session.accountToken.isEmpty, !accountID.isEmpty else {
            throw APIError.net("需要先完成账号登录")
        }
        return try await exchange(path: "base/base-user/account/v1/login",
                                  body: ["identifier": accountID,
                                         "security": session.accountToken,
                                         "identifierType": "1"])
    }

    private func applyExchange(_ resp: APIResponse) {
        let token = Self.stringValue(resp.data["accessToken"])
        guard !token.isEmpty else { return }
        let signParam = (resp.data["signParam"] as? [String: Any]) ?? [:]
        let r2 = Self.stringValue(signParam["r2"])
        let r3 = Self.stringValue(signParam["r3"])
        guard let r2d = CU.base64URLDecode(r2),
              let r3d = CU.base64URLDecode(r3),
              let sigPart = token.split(separator: ".").last,
              let sig = CU.base64URLDecode(String(sigPart)),
              let key = CU.xorHex([r2d, r3d, sig]) else {
            logger("车端会话参数无效（signParam/accessToken 解析失败）")
            return
        }
        session.carToken = token
        session.r2 = r2
        session.r3 = r3
        session.hkdfKeyHex = key
        let rt = Self.stringValue(resp.data["refreshToken"])
        if !rt.isEmpty { session.carRefreshToken = rt }
        let uid = Self.stringValue(resp.data["accountId"])
        if !uid.isEmpty { session.userID = uid }
    }

    func vehicleList() async throws -> [Vehicle] {
        let resp = try await globalCall("v1/vehicle/list")
        guard resp.ok else { return [] }
        var list: [Vehicle] = []
        if let bind = resp.data["bindcars"] as? [[String: Any]] {
            list += bind.compactMap { Vehicle.parse($0, shared: false) }
        }
        if let shared = resp.data["sharedcars"] as? [[String: Any]] {
            list += shared.compactMap { Vehicle.parse($0, shared: true) }
        }
        if let all = resp.data["vehicles"] as? [[String: Any]], list.isEmpty {
            list += all.compactMap { Vehicle.parse($0, shared: false) }
        }
        return list
    }

    func carConfig(vin: String) async throws -> APIResponse {
        try await carCall(path: "v3/api/vehicleinfo/commonConfig", params: ["vin": vin])
    }

    func carState(vin: String) async throws -> (signals: [String: Double], raw: [String: Any], code: Int, message: String) {
        var resp = try await signalQuery(base: LeapAPI.base, vin: vin, form: true, cartype: nil)
        var signals = Self.extractSignals(resp)
        if signals.isEmpty || resp.code != 0 {
            if session.carType.uppercased() == "T03" || session.carType.isEmpty {
                let region = (try? await carRoute(vin: vin)) ?? ""
                if !region.isEmpty {
                    for useForm in [false, true] {
                        let retry = try await signalQuery(base: region, vin: vin, form: useForm, cartype: "T03")
                        let s = Self.extractSignals(retry)
                        if !s.isEmpty {
                            resp = retry
                            signals = s
                            break
                        }
                    }
                }
            }
        }
        return (signals, resp.json, resp.code, resp.message)
    }

    private func signalQuery(base: String, vin: String, form: Bool, cartype: String?) async throws -> APIResponse {
        let params = ["vin": vin]
        var headers = buildHeaders(params)
        if let ct = cartype {
            headers["cartype"] = ct
            headers["carvin"] = vin
        }
        guard let url = URL(string: base + LeapAPI.signalPath) else {
            throw APIError.net("车况地址不可用")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        if form {
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = queryString(params).data(using: .utf8)
        } else {
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: params, options: [])
        }
        logger("→ 车况 \(base) form=\(form)")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let text = String(data: data, encoding: .utf8) ?? ""
        logger("← \(status) \(text.prefix(260))")
        let json: [String: Any]
        if let object = try? JSONSerialization.jsonObject(with: data),
           let dict = object as? [String: Any] {
            json = dict
        } else {
            json = [:]
        }
        return Self.makeResponse(json, http: status)
    }

    private func carRoute(vin: String) async throws -> String {
        let resp = try await globalCall("v1/vehicle/getCarRoute", params: ["vin": vin])
        guard resp.ok, let base = resp.data["appRegion"] as? String, !base.isEmpty else { return "" }
        return base
    }

    static func extractSignals(_ resp: APIResponse) -> [String: Double] {
        var source: [String: Any] = [:]
        if let map = resp.data["signalMap"] as? [String: Any] { source = map }
        else if let map = resp.data["signal"] as? [String: Any] { source = map }
        else { source = resp.data }

        var out: [String: Double] = [:]
        for (k, v) in source {
            if let d = doubleValue(v) { out[k] = d }
            else if let b = v as? Bool { out[k] = b ? 1 : 0 }
        }
        return out
    }

    func encryptedPIN() -> String? {
        guard !session.operatePwd.isEmpty else { return nil }
        switch session.operatePwdMode {
        case "plain":
            return session.operatePwd
        case "md5mid16":
            return CU.md5Mid16(session.operatePwd)
        case "md5":
            return CU.md5Hex(session.operatePwd)
        case "aes_jwt":
            let token = session.carToken.isEmpty ? session.accountToken : session.carToken
            let keys = pinKeyIV(token: token)
            return CU.aes128CBCEncryptBase64(plain: session.operatePwd, key: keys.0, iv: keys.1)
        default:
            let keys = pinKeyIV(token: session.accountToken)
            return CU.aes128CBCEncryptBase64(plain: session.operatePwd, key: keys.0, iv: keys.1)
        }
    }

    private func pinKeyIV(token: String) -> (String, String) {
        guard token.count >= 64 else { return (LeapAPI.defaultPinKey, LeapAPI.defaultPinIV) }
        let t1 = String(token.prefix(32))
        let t2 = String(token.dropFirst(32).prefix(32))
        return (CU.md5Mid16(t1), CU.md5Mid16(t2))
    }

    func verifyPIN(vin: String) async throws -> APIResponse {
        guard let pwd = encryptedPIN() else {
            throw APIError(code: -3, message: "未设置操作密码")
        }
        return try await carCall(path: "v3/api/appoperate/verifyoperatepwdnew",
                                 params: ["vin": vin, "oprpwd": pwd],
                                 method: "POST", form: true)
    }

    func remoteControl(vin: String, cmdID: Int, state: [String: Any]) async throws -> APIResponse {
        if !session.operatePwd.isEmpty {
            let verify = try await verifyPIN(vin: vin)
            if verify.code != 0 {
                return verify
            }
        }
        guard let stateData = try? JSONSerialization.data(withJSONObject: state, options: []),
              let stateText = String(data: stateData, encoding: .utf8) else {
            throw APIError.net("指令内容编码失败")
        }
        var body: [String: String] = [
            "cmdid": String(cmdID),
            "state": stateText,
            "carvin": vin,
            "nonce": String(Int.random(in: 1000000...9999999))
        ]
        if let pwd = encryptedPIN() { body["oppwd"] = pwd }
        let previousVin = session.vin
        session.vin = vin
        defer { session.vin = previousVin }
        return try await carCall(path: "v3/api/appremotectl", params: body, method: "POST", form: true)
    }

    func queryCommand(msgID: String, vin: String) async throws -> APIResponse {
        let previousVin = session.vin
        session.vin = vin
        defer { session.vin = previousVin }
        return try await carCall(path: "v3/api/appremotectl/query", params: ["msgID": msgID])
    }

    func healthyCharging(vin: String, on: Bool) async throws -> APIResponse {
        if !session.operatePwd.isEmpty {
            let verify = try await verifyPIN(vin: vin)
            if verify.code != 0 { return verify }
        }
        var body: [String: String] = ["carvin": vin, "state": on ? "1" : "0"]
        if let pwd = encryptedPIN() { body["oppwd"] = pwd }
        let previousVin = session.vin
        session.vin = vin
        defer { session.vin = previousVin }
        return try await carCall(path: "v3/api/healthyCharging/control", params: body, method: "POST", form: true)
    }

    func setChargePlan(vin: String,
                       enable: Bool? = nil,
                       soc: Int? = nil,
                       start: String? = nil,
                       end: String? = nil) async throws -> APIResponse {
        let config = try await carConfig(vin: vin)
        var plan: [String: Any] = [:]
        if let cfg = config.data["config"] as? [String: Any] {
            plan = (cfg["3"] as? [String: Any]) ?? [:]
        }
        if plan.isEmpty {
            throw APIError(code: -4, message: "没读到当前充电计划，稍后重试")
        }
        let content: [String: Any] = [
            "chargeEnable": enable.map { $0 ? 1 : 0 } ?? Self.intValue(plan["isEnable"]) ?? 0,
            "chargesoc": soc ?? Self.intValue(plan["percent"]) ?? 80,
            "circulation": Self.intValue(plan["circulation"]) ?? 0,
            "cycles": Self.stringValue(plan["cycles"]).ifEmpty("1,1,1,1,1,1,1"),
            "endtime": end ?? Self.stringValue(plan["endTime"]).ifEmpty("08:00"),
            "recharge": Self.intValue(plan["recharge"]) ?? 0,
            "starttime": start ?? Self.stringValue(plan["beginTime"]).ifEmpty("00:00")
        ]
        return try await remoteControl(vin: vin, cmdID: 190, state: content)
    }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
