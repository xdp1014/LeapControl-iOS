import SwiftUI

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var showCommandCenter = false
    @State private var showCharge = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    statusCard
                    quickActions
                    quickControls
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .background(Color.black.ignoresSafeArea())
            .refreshable { await model.refreshStatus() }
            .navigationTitle(model.currentVehicle?.displayName ?? "零跑控车")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        ForEach(model.vehicles) { v in
                            Button {
                                Task { await model.selectVehicle(v.vin) }
                            } label: {
                                Text("\(v.displayName) \(v.vin)")
                            }
                        }
                    } label: {
                        Image(systemName: "car")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button("全部指令") { showCommandCenter = true }
                        Button("充电") { showCharge = true }
                        Button("设置") { showSettings = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .navigationDestination(isPresented: $showCommandCenter) { CommandCenterView() }
            .navigationDestination(isPresented: $showCharge) { ChargeView() }
            .navigationDestination(isPresented: $showSettings) { SettingsView() }
            .task {
                if model.status == nil {
                    await model.refreshStatus()
                }
            }
        }
    }

    private var statusCard: some View {
        VStack(spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.status?.socText ?? "--")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                    Text("续航 \(model.status?.rangeText ?? "--")")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(model.currentVehicle?.carType ?? model.session.carType)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(model.status?.lockText ?? "未知")
                        .font(.subheadline).bold()
                    Text(model.status.map { "更新 \($0.timeText)" } ?? "--")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                infoCell("充电", model.status?.chargeText ?? "--", "bolt.car")
                infoCell("空调", model.status?.acText ?? "--", "wind")
                infoCell("车窗", model.status?.windowText ?? "--", "rectangle.split.3x1")
                infoCell("车门", doorText, "car.side")
                infoCell("车内温度", model.status?.cabinTempText ?? "--", "thermometer")
                infoCell("总里程", model.status?.mileageText ?? "--", "gauge")
                infoCell("胎压", model.status?.tireText ?? "--", "circle.grid.cross")
                infoCell("哨兵", sentryText, "eye")
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.06))
        .cornerRadius(18)
    }

    private var doorText: String {
        guard let d = model.status?.doorsOpen else { return "--" }
        return d ? "有门未关" : "已关闭"
    }

    private var sentryText: String {
        guard let s = model.status?.sentry else { return "--" }
        return s ? "开" : "关"
    }

    private func infoCell(_ title: String, _ value: String, _ icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundColor(.cyan)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption2).foregroundColor(.secondary)
                Text(value).font(.caption).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(Color.white.opacity(0.05))
        .cornerRadius(10)
    }

    private var quickActions: some View {
        HStack(spacing: 10) {
            bigButton("解锁", "lock.open.fill", .green) {
                Task { await model.send(cmdID: 110, state: ["value": "unlock"], title: "解锁") }
            }
            bigButton("锁车", "lock.fill", .orange) {
                Task { await model.send(cmdID: 110, state: ["value": "lock"], title: "锁车") }
            }
            bigButton("寻车", "light.beacon.max.fill", .yellow) {
                Task { await model.send(cmdID: 120, state: ["value": "true"], title: "寻车鸣笛") }
            }
            bigButton("后备箱", "car.rear.and.tire.marks", .blue) {
                Task { await model.send(cmdID: 130, state: ["value": "true"], title: "打开后备箱") }
            }
        }
    }

    private func bigButton(_ title: String, _ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 20))
                Text(title).font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(color.opacity(0.18))
            .foregroundColor(color)
            .cornerRadius(14)
        }
        .buttonStyle(.plain)
    }

    private var quickControls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                actionTile("空调开", "wind", .cyan) {
                    Task { await model.send(cmdID: 170, state: AC.on(temp: 26, wind: 3, mode: "wind", circle: "out"), title: "开空调") }
                }
                actionTile("空调关", "wind.snow", .gray) {
                    Task { await model.send(cmdID: 170, state: AC.off(), title: "关空调") }
                }
                actionTile("车窗全关", "rectangle.compress.vertical", .indigo) {
                    Task { await model.send(cmdID: 230, state: ["value": "0"], title: "关车窗") }
                }
                actionTile("遮阳帘开", "sun.max", .orange) {
                    Task { await model.send(cmdID: 240, state: ["value": "10"], title: "打开遮阳帘") }
                }
            }
            HStack(spacing: 10) {
                actionTile("电池预热", "flame", .red) {
                    Task { await model.send(cmdID: 160, state: ["value": "ptcon"], title: "电池预热") }
                }
                actionTile("方向盘加热", "steeringwheel", .pink) {
                    Task { await model.send(cmdID: 320, state: ["level": "2"], title: "方向盘加热") }
                }
                actionTile("健康充电", "heart", .green) {
                    Task {
                        await model.run(title: "健康充电") { api, vin in
                            try await api.healthyCharging(vin: vin, on: true)
                        }
                    }
                }
                actionTile("刷新", "arrow.clockwise", .white) {
                    Task { await model.refreshStatus() }
                }
            }
        }
    }

    private func actionTile(_ title: String, _ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 17))
                Text(title).font(.caption2).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.07))
            .foregroundColor(color)
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }
}

enum AC {
    static func on(temp: Int, wind: Int, mode: String, circle: String, wshld: String = "0") -> [String: Any] {
        [
            "circle": circle,
            "mode": mode,
            "operate": "manual",
            "position": "all",
            "temperature": String(temp),
            "windlevel": wind,
            "wshld": wshld
        ]
    }

    static func off() -> [String: Any] {
        [
            "circle": "out",
            "mode": "nohotcold",
            "operate": "off",
            "position": "all",
            "temperature": "26",
            "windlevel": 4,
            "wshld": "1"
        ]
    }

    static let presets: [(String, [String: Any])] = [
        ("极速降温", ["circle": "in", "mode": "cold", "operate": "manual", "position": "all",
                  "temperature": "18", "windlevel": 7, "wshld": "1"]),
        ("极速升温", ["circle": "in", "mode": "hot", "operate": "manual", "position": "all",
                  "temperature": "32", "windlevel": 7, "wshld": "1"]),
        ("快速除味", ["circle": "out", "mode": "nohotcold", "operate": "manual", "position": "all",
                  "temperature": "24", "windlevel": 4, "wshld": "1"]),
        ("风挡除霜", ["circle": "in", "mode": "nohotcold", "operate": "auto", "position": "all",
                  "temperature": "24", "windlevel": 7, "wshld": "2"])
    ]
}
