import SwiftUI
import UIKit

struct ChatPlusSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    @Binding var permissionMode: String
    @Binding var planMode: Bool
    @Binding var swarmMode: Bool
    @Binding var inChatGen: Bool

    var onCamera: () -> Void
    var onPhotos: () -> Void
    var onFiles: () -> Void
    var onGoal: () -> Void

    private func permissionLabel(_ v: String) -> String {
        switch v {
        case "manual": return tr("Вручную", "Manual")
        case "auto": return tr("Авто", "Auto")
        case "yolo": return tr("Не спрашивать", "Never ask")
        default: return tr("Вручную", "Manual")
        }
    }

    private func runAfterDismiss(_ action: @escaping () -> Void) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { action() }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(.primary)
                            .frame(width: 38, height: 38)
                            .background(Color(UIColor.secondarySystemBackground)).clipShape(Circle())
                    }.buttonStyle(.plain)
                    Spacer()
                    Text(tr("Добавление в чат", "Add to chat")).font(.headline)
                    Spacer()
                    Color.clear.frame(width: 38, height: 38)
                }
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)

                ScrollView {
                    VStack(spacing: 14) {
                        groupCard {
                            actionRow("Камера", "camera") { runAfterDismiss(onCamera) }
                            rowDivider
                            actionRow("Фото из галереи", "photo.on.rectangle") { runAfterDismiss(onPhotos) }
                            rowDivider
                            actionRow("Файлы", "paperclip") { runAfterDismiss(onFiles) }
                        }

                        groupCard {
                            NavigationLink {
                                permissionsScreen
                            } label: {
                                rowContent("Разрешения", "hand.raised", value: permissionLabel(permissionMode), chevron: true)
                            }
                            .buttonStyle(.plain)
                        }

                        groupCard {
                            toggleRow("План", "pencil.line", isOn: $planMode)
                            rowDivider
                            toggleRow("Рой субагентов", "point.3.connected.trianglepath.dotted", isOn: $swarmMode)
                            rowDivider
                            actionRow("Цель (Goal)", "target", chevron: true) { runAfterDismiss(onGoal) }
                            rowDivider
                            toggleRow("Генерировать прямо в чате по запросу", "sparkles", isOn: $inChatGen)
                            rowDivider
                            NavigationLink {
                                PluginsHubTab()
                                    .environmentObject(app)
                                    .navigationTitle("Плагины")
                                    .navigationBarTitleDisplayMode(.inline)
                            } label: {
                                rowContent("Плагины", "puzzlepiece.extension", chevron: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 24)
                }
            }
            .background(Color(UIColor.systemBackground))
            .toolbar(.hidden, for: .navigationBar)
        }
        .presentationDetents([.fraction(0.78), .large])
        .presentationDragIndicator(.visible)
    }

    private var permissionsScreen: some View {
        List {
            ForEach([("manual", "Вручную", "Спрашивать перед опасными действиями"),
                     ("auto", "Авто", "Рутина выполняется сама, риск — спрашивать"),
                     ("yolo", "Не спрашивать", "Выполнять всё без вопросов")], id: \.0) { code, title, sub in
                Button {
                    permissionMode = code
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).foregroundStyle(.primary)
                            Text(sub).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if permissionMode == code { Image(systemName: "checkmark").foregroundStyle(Brand.accent) }
                    }
                }
            }
        }
        .navigationTitle("Разрешения")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var rowDivider: some View {
        Divider().padding(.leading, 52)
    }

    @ViewBuilder
    private func groupCard<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 0) { content() }
            .background(Color(UIColor.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func rowContent(_ title: String, _ icon: String, value: String = "", chevron: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18)).foregroundStyle(.primary)
                .frame(width: 28, alignment: .center)
            Text(title).font(.system(size: 16)).foregroundStyle(.primary)
            Spacer(minLength: 6)
            if !value.isEmpty {
                Text(value).font(.system(size: 15)).foregroundStyle(.secondary).lineLimit(1)
            }
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary.opacity(0.7))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    private func actionRow(_ title: String, _ icon: String, chevron: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            rowContent(title, icon, chevron: chevron)
        }.buttonStyle(.plain)
    }

    private func toggleRow(_ title: String, _ icon: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18)).foregroundStyle(.primary)
                .frame(width: 28, alignment: .center)
            Text(title).font(.system(size: 16)).foregroundStyle(.primary)
            Spacer(minLength: 6)
            Toggle("", isOn: isOn).labelsHidden().tint(Brand.accent)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}
