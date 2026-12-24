import SwiftUI

struct CommandCenterView: View {
    @EnvironmentObject var model: AppModel
    @State private var temperature = 26
    @State private var windLevel = 3
    @State private var acMode = "wind"
    @State private var circulation = "out"

    var body: some View {
        Form {
            Section("车门 / 寻车") {
                row("解锁", "lock.open.fill") {
                    await model.send(cmdID: 110, state: ["value": "unlock"], title: "解锁")
                }
                row("锁车", "lock.fill") {
                    await model.send(cmdID: 110, state: ["value": "lock"], title: "锁车")
                }
                row("打开后备箱", "car.rear") {
                    await model.send(cmdID: 130, state: ["value": "true"], title: "打开后备箱")
                }
                row("关闭后备箱", "car.rear.and.tire.marks") {
                    await model.send(cmdID: 130, state: ["value": "false"], title: "关闭后备箱")
                }
                row("寻车鸣笛", "light.beacon.max.fill") {
                    await model.send(cmdID: 120, state: ["value": "true"], title: "寻车鸣笛")
                }
                row("自动泊车", "parkingsign.circle") {
                    await model.send(cmdID: 150, state: ["value": "findCar"], title: "自动泊车")
                }
            }

            Section("空调") {
                Stepper("温度 \(temperature)℃", value: $temperature, in: 16...32)
                Stepper("风量 \(windLevel) 档", value: $windLevel, in: 1...7)
                Picker("模式", selection: $acMode) {
                    Text("通风").tag("wind")
                    Text("制冷").tag("cold")
                    Text("制热").tag("hot")
                }
                Picker("循环", selection: $circulation) {
                    Text("外循环").tag("out")
                    Text("内循环").tag("in")
                }
                row("打开空调", "wind") {
                    await model.send(cmdID: 170,
                                     state: AC.on(temp: temperature, wind: windLevel, mode: acMode, circle: circulation),
                                     title: "打开空调")
                }
                row("关闭空调", "wind.snow") {
                    await model.send(cmdID: 170, state: AC.off(), title: "关闭空调")
                }
                ForEach(0..<AC.presets.count, id: \.self) { index in
                    row(AC.presets[index].0, "sparkles") {
                        await model.send(cmdID: 170, state: AC.presets[index].1, title: AC.presets[index].0)
                    }
                }
            }

            Section {
                row("全关（0）", "rectangle.compress.vertical") {
                    await model.send(cmdID: 230, state: ["value": "0"], title: "车窗全关")
                }
                row("微开（2）", "rectangle.lefthalf.inset.filled") {
                    await model.send(cmdID: 230, state: ["value": "2"], title: "车窗微开")
                }
                row("半开（5）", "rectangle.split.2x1") {
                    await model.send(cmdID: 230, state: ["value": "5"], title: "车窗半开")
                }
                row("全开（10）", "rectangle.expand.vertical") {
                    await model.send(cmdID: 230, state: ["value": "10"], title: "车窗全开")
                }
            } header: {
                Text("车窗（四档：0 / 2 / 5 / 10）")
            } footer: {
                Text("车端只回报开/关一位，开度大小需人眼确认。S01 的刻度方向相反。")
            }

            Section("遮阳帘") {
                row("打开", "sun.max") {
                    await model.send(cmdID: 240, state: ["value": "10"], title: "打开遮阳帘")
                }
                row("关闭", "sun.min") {
                    await model.send(cmdID: 240, state: ["value": "0"], title: "关闭遮阳帘")
                }
            }

            Section("座椅") {
                seatRows("主驾加热", 301, "driver")
                seatRows("副驾加热", 301, "copilot")
                seatRows("主驾通风", 370, "driver")
                seatRows("副驾通风", 370, "copilot")
            }

            Section("加热") {
                row("方向盘加热 开", "steeringwheel") {
                    await model.send(cmdID: 320, state: ["level": "2"], title: "方向盘加热开")
                }
                row("方向盘加热 关", "steeringwheel") {
                    await model.send(cmdID: 320, state: ["level": "1"], title: "方向盘加热关")
                }
                row("后视镜加热 开", "rectangle.and.waveform") {
                    await model.send(cmdID: 440, state: ["value": "2"], title: "后视镜加热开")
                }
                row("后视镜加热 关", "rectangle.slash") {
                    await model.send(cmdID: 440, state: ["value": "1"], title: "后视镜加热关")
                }
                row("电池预热 开", "flame") {
                    await model.send(cmdID: 160, state: ["value": "ptcon"], title: "电池预热开")
                }
                row("电池预热 关", "flame.fill") {
                    await model.send(cmdID: 160, state: ["value": "ptcoff"], title: "电池预热关")
                }
            }

            Section {
                row("哨兵模式 开", "eye") {
                    await model.send(cmdID: 400, state: ["value": "on"], title: "哨兵模式开")
                }
                row("哨兵模式 关", "eye.slash") {
                    await model.send(cmdID: 400, state: ["value": "off"], title: "哨兵模式关")
                }
                row("健康充电 开", "heart") {
                    await model.run(title: "健康充电开") { api, vin in
                        try await api.healthyCharging(vin: vin, on: true)
                    }
                }
                row("健康充电 关", "heart.slash") {
                    await model.run(title: "健康充电关") { api, vin in
                        try await api.healthyCharging(vin: vin, on: false)
                    }
                }
            } header: {
                Text("哨兵 / 健康充电")
            } footer: {
                Text("哨兵模式需要 rightList 里有 400 权限；子账号通常没有这个授权，云端会回 code=40。")
            }

            Section("导航") {
                NavigationLink("发送目的地") { DestinationView() }
            }
        }
        .navigationTitle("全部指令")
    }

    @ViewBuilder
    private func seatRows(_ title: String, _ cmd: Int, _ position: String) -> some View {
        ForEach(0...3, id: \.self) { level in
            Button(level == 0 ? "\(title) · 关" : "\(title) · \(level) 档") {
                Task {
                    await model.send(cmdID: cmd,
                                     state: ["position": position, "level": String(level)],
                                     title: level == 0 ? "\(title)关" : "\(title)\(level)档")
                }
            }
        }
    }

    private func row(_ title: String, _ icon: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Label(title, systemImage: icon)
        }
    }
}

struct DestinationView: View {
    @EnvironmentObject var model: AppModel
    @State private var name = ""
    @State private var address = ""
    @State private var latitude = ""
    @State private var longitude = ""

    var body: some View {
        Form {
            Section {
                TextField("地点名称", text: $name)
                TextField("详细地址", text: $address)
                TextField("纬度 latitude", text: $latitude).keyboardType(.numbersAndPunctuation)
                TextField("经度 longitude", text: $longitude).keyboardType(.numbersAndPunctuation)
            } footer: {
                Text("坐标用 GCJ-02（高德/腾讯地图口径）。下发后车机会收到一条导航目的地。")
            }
            Section {
                Button("发送到车机") {
                    guard let lat = Double(latitude), let lon = Double(longitude) else {
                        model.show("经纬度填写有误", error: true)
                        return
                    }
                    let state: [String: Any] = [
                        "address": address.isEmpty ? name : address,
                        "addressname": name,
                        "latitude": String(lat),
                        "longitude": String(lon),
                        "linenum": "0"
                    ]
                    Task { await model.send(cmdID: 180, state: state, title: "发送目的地") }
                }
            }
        }
        .navigationTitle("发送目的地")
    }
}

struct ChargeView: View {
    @EnvironmentObject var model: AppModel
    @State private var soc = 90.0
    @State private var enabled = false
    @State private var startTime = "00:00"
    @State private var endTime = "08:00"
    @State private var loaded = false

    var body: some View {
        Form {
            Section {
                Text("当前电量 \(model.status?.socText ?? "--") · \(model.status?.chargeText ?? "--")")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            Section("充电上限") {
                Slider(value: $soc, in: 50...100, step: 5)
                Text("\(Int(soc))%")
            }
            Section("预约充电") {
                Toggle("开启预约", isOn: $enabled)
                TextField("开始时间 HH:mm", text: $startTime)
                TextField("结束时间 HH:mm", text: $endTime)
            }
            Section {
                Button("下发充电计划") {
                    Task {
                        await model.run(title: "充电计划") { api, vin in
                            try await api.setChargePlan(vin: vin,
                                                        enable: enabled,
                                                        soc: Int(soc),
                                                        start: startTime,
                                                        end: endTime)
                        }
                    }
                }
            } footer: {
                Text("只改这里填的字段，其余沿用云端当前计划；云端没读到当前计划时不会下发默认值。")
            }
        }
        .navigationTitle("充电")
        .onAppear {
            guard !loaded else { return }
            loaded = true
            Task {
                await model.ensureSession()
                let api = LeapAPI(session: model.session)
                api.logger = { line in Task { @MainActor in model.appendLog(line) } }
                if let resp = try? await api.carConfig(vin: model.activeVIN),
                   let cfg = resp.data["config"] as? [String: Any],
                   let plan = cfg["3"] as? [String: Any] {
                    if let p = LeapAPI.intValue(plan["percent"]) { soc = Double(p) }
                    if let e = LeapAPI.intValue(plan["isEnable"]) { enabled = e == 1 }
                    let b = LeapAPI.stringValue(plan["beginTime"])
                    let t = LeapAPI.stringValue(plan["endTime"])
                    if !b.isEmpty { startTime = b }
                    if !t.isEmpty { endTime = t }
                }
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var mode = "aes"

    var body: some View {
        Form {
            Section {
                SecureField("车辆操作密码（PIN）", text: $model.pinInput)
                Button("保存操作密码") {
                    model.savePIN()
                }
            } header: {
                Text("操作密码")
            } footer: {
                Text("解锁、空调、车窗等指令需要车机操作密码。密码只存在本机，用 App 内置算法加密后上传校验；连续错 3 次会被云端锁定 5 分钟。")
            }

            Section {
                Picker("编码方式", selection: $mode) {
                    Text("默认（账号 token 派生）").tag("aes")
                    Text("车端 JWT 派生").tag("aes_jwt")
                    Text("明文").tag("plain")
                }
                .onChange(of: mode) { newValue in
                    model.setPINMode(newValue)
                }
            } header: {
                Text("进阶")
            } footer: {
                Text("默认即可。若云端提示操作密码错误，可试「车端 JWT 派生」。")
            }

            Section("账号") {
                Text("手机号：\(model.session.phone)")
                Text("账号 ID：\(model.session.accountID)")
                Text("车辆：\(model.session.carType) \(model.activeVIN)")
                NavigationLink("请求日志") { LogView() }
            }

            Section {
                Button("退出登录", role: .destructive) {
                    model.logout()
                }
            }

            Section {
                Text("零跑控车 1.0.0 · 非官方客户端")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                Text("协议移植自 MiRaToo/ha-leapmotor-cn（AGPL-3.0）。接口可能随时失效，操作风险自负。")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("设置")
        .onAppear { mode = model.session.operatePwdMode }
    }
}
