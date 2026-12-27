import SwiftUI

struct BootSplashView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image("BrandLogo")
                .resizable().scaledToFit()
                .frame(width: 92, height: 92)
                .clipShape(RoundedRectangle(cornerRadius: 22))
            ProgressView().tint(Brand.mint)
            Text("Разработчик: ChDV").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.ink.ignoresSafeArea())
    }
}

struct LockView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image("BrandLogo")
                .resizable().scaledToFit()
                .frame(width: 104, height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .shadow(color: Brand.cyan.opacity(0.2), radius: 16)
            Text("CHDV CLI").font(.title2.weight(.bold))
            Text("Приложение защищено").font(.subheadline).foregroundStyle(.secondary)
            Button {
                Task { await app.unlockWithBiometrics() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "faceid").font(.title3)
                    Text("Открыть с Face ID").font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Brand.mint)
                .foregroundStyle(Brand.ink)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .padding(.horizontal, 36)
            Spacer()
            Text("© ChDV").font(.caption2).foregroundStyle(.secondary).padding(.bottom, 16)
        }
        .background(Brand.ink.ignoresSafeArea())
        .task {
            await app.unlockWithBiometrics()
        }
    }
}

struct LoginView: View {
    @EnvironmentObject var app: AppState
    @State private var user = KeychainStore.read(account: "gate_user") ?? "admin"
    @State private var password = KeychainStore.read(account: "gate_pass") ?? ""
    @State private var serverURL = UserDefaults.standard.string(forKey: "chdv.baseURL") ?? "https://ai.cherfam.ru"

    private var hasSavedCreds: Bool {
        KeychainStore.read(account: "gate_pass") != nil
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Brand.ink, Color(hex: "071A2E"), Brand.ink], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    Spacer(minLength: 36)
                    Image("BrandLogo")
                        .resizable().scaledToFit()
                        .frame(width: 96, height: 96)
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                    VStack(spacing: 4) {
                        HStack(spacing: 6) {
                            Text("ChDV").font(.system(size: 30, weight: .bold)).foregroundStyle(.white)
                            Text("CLI").font(.system(size: 30, weight: .bold)).foregroundStyle(Brand.mint)
                        }
                        Text("Нативный агент на твоём сервере").font(.subheadline).foregroundStyle(.secondary)
                    }

                    VStack(spacing: 12) {
                        TextField("Логин", text: $user)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.username)
                            .padding(13)
                            .background(Color.white.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).stroke(Brand.border))

                        SecureField("Пароль", text: $password)
                            .textContentType(.password)
                            .padding(13)
                            .background(Color.white.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).stroke(Brand.border))
                            .submitLabel(.go)
                            .onSubmit { submit() }

                        if let err = app.loginError {
                            Text(err).font(.caption).foregroundStyle(Color.red).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        }

                        Button(action: submit) {
                            HStack {
                                Spacer()
                                if app.busy { ProgressView().tint(Brand.ink) }
                                else { Text("Войти").font(.headline) }
                                Spacer()
                            }
                            .padding(.vertical, 13)
                            .background(Brand.mint)
                            .foregroundStyle(Brand.ink)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .disabled(app.busy)

                        if hasSavedCreds && BiometricAuth.available() {
                            Button {
                                Task { await app.faceIDLoginFromScreen() }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "faceid")
                                    Text("Войти с Face ID").font(.subheadline.weight(.semibold))
                                }
                                .foregroundStyle(Brand.mint)
                                .padding(.vertical, 6)
                            }
                            .disabled(app.busy)
                        }
                    }
                    .padding(18)
                    .background(Color.white.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Brand.border))
                    .padding(.horizontal, 24)

                    DisclosureGroup("Адрес сервера") {
                        TextField("https://ai.cherfam.ru", text: $serverURL)
                            .font(.caption)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                            .padding(10)
                            .background(Color.white.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .padding(.top, 6)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 30)

                    Text("Разработчик: ChDV  •  © ChDV").font(.caption2).foregroundStyle(.secondary).padding(.bottom, 24)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func submit() {
        let u = user, p = password, url = serverURL
        Task { await app.signIn(user: u, password: p, serverURL: url) }
    }
}
