import SwiftUI

struct LoginView: View {
    @EnvironmentObject var model: AppModel
    @State private var countdown = 0
    @State private var timer: Timer?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("手机号", text: $model.phoneInput)
                        .keyboardType(.numberPad)
                    HStack {
                        TextField("短信验证码", text: $model.codeInput)
                            .keyboardType(.numberPad)
                        Button(countdown > 0 ? "\(countdown)s" : "获取验证码") {
                            startCountdown()
                            Task { await model.requestCode() }
                        }
                        .buttonStyle(.borderless)
                        .disabled(countdown > 0)
                    }
                } header: {
                    Text("零跑账号登录")
                } footer: {
                    Text("国内云同一账号只允许一个活跃会话：用主账号登录会把手机上的官方 App 顶下线。建议在官方 App 里邀请一个子账号，用子账号登录这里。")
                }

                Section {
                    Button {
                        Task { await model.login() }
                    } label: {
                        HStack {
                            Spacer()
                            Text("登录").bold()
                            Spacer()
                        }
                    }
                    .disabled(model.phoneInput.isEmpty || model.codeInput.isEmpty)
                }

                Section {
                    Text("用零跑国内云 HTTP 接口做的第三方控车客户端，协议移植自开源项目 MiRaToo/ha-leapmotor-cn（AGPL-3.0）。不是官方 App，接口随时可能被服务端调整。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    NavigationLink("请求日志") { LogView() }
                }
            }
            .navigationTitle("零跑控车")
        }
    }

    private func startCountdown() {
        countdown = 60
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            if countdown > 0 { countdown -= 1 }
        }
    }
}

struct LogView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if model.logs.isEmpty {
                    Text("暂无日志").foregroundColor(.secondary)
                }
                ForEach(Array(model.logs.enumerated()), id: \.offset) { item in
                    Text(item.element)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
        .navigationTitle("请求日志")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("清空") { model.logs.removeAll() }
            }
        }
    }
}
