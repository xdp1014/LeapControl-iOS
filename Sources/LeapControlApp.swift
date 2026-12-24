import SwiftUI

@main
struct LeapControlApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            if model.loggedIn {
                HomeView()
            } else {
                LoginView()
            }
        }
        .overlay(alignment: .top) {
            if !model.banner.isEmpty {
                BannerView(text: model.banner, isError: model.bannerIsError)
                    .padding(.top, 8)
                    .onTapGesture { model.banner = "" }
            }
        }
        .overlay {
            if model.busy {
                BusyView(title: model.busyTitle)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.banner)
    }
}

struct BannerView: View {
    let text: String
    let isError: Bool

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundColor(.white)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((isError ? Color.red : Color.green).opacity(0.9))
            .cornerRadius(12)
            .padding(.horizontal, 16)
    }
}

struct BusyView: View {
    let title: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                Text(title.isEmpty ? "处理中…" : title)
                    .font(.subheadline)
                    .foregroundColor(.white)
            }
            .padding(24)
            .background(Color.black.opacity(0.75))
            .cornerRadius(16)
        }
    }
}
