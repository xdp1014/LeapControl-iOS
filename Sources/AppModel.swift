import Foundation
import SwiftUI

struct CarStatus {
    var signals: [String: Double] = [:]
    var updatedAt: Date = Date()
    var code: Int = 0
    var message: String = ""

    private func v(_ key: String) -> Double? { signals[key] }
    private func flag(_ key: String) -> Bool? {
        guard let d = signals[key] else { return nil }
        return d != 0
    }

    var soc: Double? { v("100003") ?? v("1204") }
    var range: Double? { v("3260") ?? v("2188") }
    var mileage: Double? { v("1318") }
    var speed: Double? { v("1319") }
    var gear: Int? { v("1010").map { Int($0) } }
    var locked: Bool? { v("1298").map { $0 == 1 } }
    var cabinTemp: Double? { v("1349") }
    var acOn: Bool? { flag("1938") }
    var acMode: Int? { v("3713").map { Int($0) } }
    var acTemp: Double? { v("2183") }
    var charging: Bool? { v("1149").map { Int($0) == 1 } }
    var plugConnected: Bool? { v("1149").map { [1, 2, 3, 4].contains(Int($0)) } }
    var chargeMinutes: Double? { v("1200") }
    var chargeVoltage: Double? { v("1177") }
    var chargeCurrent: Double? { v("1178") }
    var batteryTemp: Double? { v("1182") }
    var healthyCharging: Bool? { flag("48") }
    var sentry: Bool? { flag("3636") }
    var fuelPercent: Double? { v("3235") }
    var fuelRange: Double? { v("3256") ?? v("3259") }
    var latitude: Double? { v("2") }
    var longitude: Double? { v("3") }
    var sunshadePercent: Double? { v("1724") }
    var steeringHeat: Bool? { v("1624").map { $0 > 0 } }
    var mirrorHeat: Bool? { v("49").map { $0 > 0 } }
    var tireFL: Double? { v("2646").map { $0 / 100 } }
    var tireFR: Double? { v("2653").map { $0 / 100 } }
    var tireRL: Double? { v("2660").map { $0 / 100 } }
    var tireRR: Double? { v("2667").map { $0 / 100 } }
    var seatHeatDriver: Int? { v("2100").map { Int($0) } }
    var seatHeatCopilot: Int? { v("2118").map { Int($0) } }
    var seatVentDriver: Int? { v("2101").map { Int($0) } }
    var seatVentCopilot: Int? { v("2119").map { Int($0) } }

    var windowsOpen: Bool? {
        let values = ["1693", "1694", "1695", "1696"].compactMap { signals[$0] }
        guard !values.isEmpty else { return nil }
        return values.contains { $0 != 0 }
    }

    var doorsOpen: Bool? {
        let values = ["1277", "1278", "1279", "1280"].compactMap { signals[$0] }
        guard !values.isEmpty else { return nil }
        return values.contains { $0 != 0 }
    }

    var driving: Bool? {
        if let g = gear { return g == 1 || g == 3 }
        if let s = speed { return s > 0 }
        return nil
    }

    var socText: String { soc.map { String(format: "%.0f%%", $0) } ?? "--" }
    var rangeText: String { range.map { String(format: "%.0f km", $0) } ?? "--" }
    var mileageText: String { mileage.map { String(format: "%.0f km", $0) } ?? "--" }
    var cabinTempText: String { cabinTemp.map { String(format: "%.1f℃", $0) } ?? "--" }
    var lockText: String {
        guard let locked = locked else { return "未知" }
        return locked ? "已锁车" : "未锁车"
    }
    var chargeText: String {
        guard let plug = plugConnected else { return "未知" }
        if plug, charging == true {
            if let m = chargeMinutes, m > 0 {
                return "充电中 · 约 \(Int(m)) 分钟"
            }
            return "充电中"
        }
        if plug { return "已插枪" }
        return "未插枪"
    }
    var acText: String {
        guard let on = acOn else { return "未知" }
        if on { return "空调开" + (acTemp.map { String(format: " %.0f℃", $0) } ?? "") }
        return "空调关"
    }
    var windowText: String {
        guard let open = windowsOpen else { return "--" }
        return open ? "车窗未关" : "车窗已关"
    }
    var tireText: String {
        guard let fl = tireFL else { return "--" }
        func f(_ x: Double?) -> String { x.map { String(format: "%.1f", $0) } ?? "-" }
        return "\(f(fl))/\(f(tireFR))/\(f(tireRL))/\(f(tireRR)) bar"
    }
    var timeText: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: updatedAt)
    }
}

@MainActor
final class AppModel: ObservableObject {

    @Published var session = Session()
    @Published var vehicles: [Vehicle] = []
    @Published var selectedVIN: String = ""
    @Published var status: CarStatus?
    @Published var banner: String = ""
    @Published var bannerIsError: Bool = false
    @Published var busy: Bool = false
    @Published var busyTitle: String = ""
    @Published var logs: [String] = []
    @Published var loggedIn: Bool = false
    @Published var phoneInput: String = ""
    @Published var codeInput: String = ""
    @Published var pinInput: String = ""

    private let storeKey = "leapcontrol.session.v1"

    init() {
        load()
        loggedIn = !session.accountToken.isEmpty && !session.hkdfKeyHex.isEmpty
        pinInput = session.operatePwd
        phoneInput = session.phone
    }

    var currentVehicle: Vehicle? {
        if let v = vehicles.first(where: { $0.vin == selectedVIN }) { return v }
        return vehicles.first
    }

    var activeVIN: String {
        if !selectedVIN.isEmpty { return selectedVIN }
        return vehicles.first?.vin ?? session.vin
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storeKey),
              let s = try? JSONDecoder().decode(Session.self, from: data) else { return }
        session = s
        selectedVIN = s.vin
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(session) {
            UserDefaults.standard.set(data, forKey: storeKey)
        }
    }

    private func makeAPI() -> LeapAPI {
        let api = LeapAPI(session: session)
        api.logger = { [weak self] line in
            Task { @MainActor in
                self?.appendLog(line)
            }
        }
        return api
    }

    private func commit(_ api: LeapAPI) {
        session = api.session
        persist()
    }

    func appendLog(_ line: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        logs.append("[\(f.string(from: Date()))] \(line)")
        if logs.count > 400 { logs.removeFirst(logs.count - 400) }
    }

    func show(_ text: String, error: Bool = false) {
        banner = text
        bannerIsError = error
    }

    func requestCode() async {
        let phone = phoneInput.trimmingCharacters(in: .whitespaces)
        guard phone.count >= 11 else { show("请输入 11 位手机号", error: true); return }
        busy = true; busyTitle = "发送验证码"
        let api = makeAPI()
        do {
            let resp = try await api.sendSMSCode(phone: phone)
            commit(api)
            if resp.code == 200 {
                show("验证码已发送，请查看短信")
            } else {
                let hint: String
                switch resp.code {
                case 36: hint = "发送过于频繁，请稍后再试"
                case 1023: hint = "账号环境被风控，请 10 分钟后再试（不要连续重试）"
                case 1019: hint = "参数错误（手机号加密失败）"
                default: hint = resp.message.isEmpty ? "发送失败 code=\(resp.code)" : resp.message
                }
                show(hint, error: true)
            }
        } catch {
            show(error.localizedDescription, error: true)
        }
        busy = false
    }

    func login() async {
        let phone = phoneInput.trimmingCharacters(in: .whitespaces)
        let code = codeInput.trimmingCharacters(in: .whitespaces)
        guard phone.count >= 11, code.count >= 4 else { show("请填写手机号和验证码", error: true); return }
        busy = true; busyTitle = "登录"
        let api = makeAPI()
        do {
            let loginResp = try await api.login(phone: phone, smsCode: code)
            if loginResp.code != 200 {
                commit(api)
                let hint: String
                switch loginResp.code {
                case 1019: hint = "手机号或验证码参数错误"
                case 1020, 1021: hint = "验证码错误或已过期"
                default: hint = loginResp.message.isEmpty ? "登录失败 code=\(loginResp.code)" : loginResp.message
                }
                show(hint, error: true)
                busy = false
                return
            }
            let exchange = try await api.carLogin()
            commit(api)
            if !exchange.ok {
                loggedIn = true
                busy = false
                show("账号登录成功，但车端会话交换失败：code=\(exchange.code) \(exchange.message)", error: true)
                return
            }
            await loadVehicles()
            loggedIn = true
            await refreshStatus()
            show("登录成功")
        } catch {
            commit(api)
            show("登录失败：\(error.localizedDescription)", error: true)
        }
        busy = false
    }

    func logout() {
        session = Session()
        vehicles = []
        selectedVIN = ""
        status = nil
        loggedIn = false
        UserDefaults.standard.removeObject(forKey: storeKey)
    }

    func loadVehicles() async {
        let api = makeAPI()
        do {
            let list = try await api.vehicleList()
            commit(api)
            vehicles = list
            if selectedVIN.isEmpty || !list.contains(where: { $0.vin == selectedVIN }) {
                selectedVIN = list.first?.vin ?? ""
                session.vin = selectedVIN
                session.carType = list.first?.carType ?? session.carType
                persist()
            }
        } catch {
            appendLog("车辆列表失败：\(error.localizedDescription)")
        }
    }

    func ensureSession() async -> Bool {
        guard !session.accountToken.isEmpty else { return false }
        let api = makeAPI()
        commit(api)
        if !session.tokenValid {
            _ = try? await api.refreshAccountToken()
            commit(api)
        }
        if session.hkdfKeyHex.isEmpty || session.carToken.isEmpty {
            _ = try? await api.carLogin()
            commit(api)
        }
        return !session.hkdfKeyHex.isEmpty
    }

    func refreshStatus() async {
        guard await ensureSession() else { show("会话已失效，请重新登录", error: true); return }
        let vin = activeVIN
        guard !vin.isEmpty else { return }
        let api = makeAPI()
        busy = true; busyTitle = "刷新车况"
        do {
            let result = try await api.carState(vin: vin)
            commit(api)
            var s = CarStatus()
            s.signals = result.signals
            s.code = result.code
            s.message = result.message
            s.updatedAt = Date()
            status = s
            if result.signals.isEmpty {
                show("没读到车况（code=\(result.code) \(result.message)）", error: true)
            }
        } catch {
            show("车况读取失败：\(error.localizedDescription)", error: true)
        }
        busy = false
    }

    func send(cmdID: Int, state: [String: Any], title: String, success: String? = nil) async {
        guard !busy else { return }
        guard await ensureSession() else { show("会话已失效，请重新登录", error: true); return }
        let vin = activeVIN
        guard !vin.isEmpty else { return }
        busy = true; busyTitle = title
        let api = makeAPI()
        do {
            let resp = try await api.remoteControl(vin: vin, cmdID: cmdID, state: state)
            commit(api)
            if resp.ok {
                show(success ?? "\(title)：已下发")
                if let msgID = resp.msgID {
                    await pollResult(msgID: msgID, vin: vin, title: title)
                }
            } else {
                show("\(title)失败：\(messageText(resp))", error: true)
            }
        } catch {
            show("\(title)失败：\(error.localizedDescription)", error: true)
        }
        busy = false
    }

    func run(title: String,
             op: @escaping (LeapAPI, String) async throws -> APIResponse,
             success: String? = nil) async {
        guard !busy else { return }
        guard await ensureSession() else { show("会话已失效，请重新登录", error: true); return }
        let vin = activeVIN
        guard !vin.isEmpty else { return }
        busy = true; busyTitle = title
        let api = makeAPI()
        do {
            let resp = try await op(api, vin)
            commit(api)
            if resp.ok {
                show(success ?? "\(title)：已下发")
                if let msgID = resp.msgID {
                    await pollResult(msgID: msgID, vin: vin, title: title)
                }
            } else {
                show("\(title)失败：\(messageText(resp))", error: true)
            }
        } catch {
            show("\(title)失败：\(error.localizedDescription)", error: true)
        }
        busy = false
    }

    private func pollResult(msgID: String, vin: String, title: String) async {
        let api = makeAPI()
        for _ in 0..<8 {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let resp = try? await api.queryCommand(msgID: msgID, vin: vin) else { continue }
            let statusText = LeapAPI.stringValue(resp.data["status"]).ifEmpty(LeapAPI.stringValue(resp.data["result"]))
            if ["1", "success", "true"].contains(statusText.lowercased()) {
                show("\(title)：车辆已执行")
                return
            }
            if ["2", "fail", "failed", "false"].contains(statusText.lowercased()) {
                show("\(title)：车辆执行失败", error: true)
                return
            }
        }
    }

    func messageText(_ resp: APIResponse) -> String {
        let raw = resp.message.isEmpty ? "code=\(resp.code)" : resp.message
        switch resp.code {
        case 40: return "\(raw)（该账号没有这条指令的权限）"
        case 70: return "\(raw)（操作密码错误次数过多，已锁定 5 分钟）"
        case 302002002, 302010205: return "\(raw)（签名校验失败，请刷新车况后重试）"
        case 302002004, 302010202, 302010219: return "\(raw)（会话过期，请重新登录）"
        default: return raw
        }
    }

    func savePIN() {
        session.operatePwd = pinInput.trimmingCharacters(in: .whitespaces)
        persist()
        show(session.operatePwd.isEmpty ? "已清空操作密码" : "操作密码已保存")
    }

    func setPINMode(_ mode: String) {
        session.operatePwdMode = mode
        persist()
    }

    func selectVehicle(_ vin: String) async {
        selectedVIN = vin
        session.vin = vin
        if let v = vehicles.first(where: { $0.vin == vin }) {
            session.carType = v.carType
        }
        persist()
        await refreshStatus()
    }
}
