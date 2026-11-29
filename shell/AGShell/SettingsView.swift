import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: ShellModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("把介面翻成中文", isOn: $model.translationEnabled)
                        .frame(minHeight: Palette.minTap)
                    NavigationLink {
                        MissingStringsView().environmentObject(model)
                    } label: {
                        LabeledContent("未翻譯的文字", value: "\(model.missing.count) 個")
                    }
                    NavigationLink {
                        CustomDictionaryView().environmentObject(model)
                    } label: {
                        Text("自訂翻譯")
                    }
                } header: {
                    Text("翻譯")
                } footer: {
                    Text("只翻譯按鈕、選單等介面文字。agy 的回覆、程式碼和終端機內容維持原文。")
                }

                Section {
                    Button("清除登入狀態與快取", role: .destructive) { confirmClear = true }
                        .frame(minHeight: Palette.minTap)
                } header: {
                    Text("帳號")
                } footer: {
                    Text("清除後需要重新用 Google 帳號登入。")
                }

                Section("關於") {
                    LabeledContent("網址", value: ShellModel.home.absoluteString)
                    LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    Link("遠端控制說明文件", destination: URL(string: "https://antigravity.google/docs/remote-control")!)
                        .frame(minHeight: Palette.minTap)
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .confirmationDialog("確定要清除？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清除並登出", role: .destructive) {
                    Task {
                        await model.clearWebsiteData()
                        dismiss()
                    }
                }
            }
        }
    }
}

/// 列出網頁上還沒翻到的英文，可以一鍵複製成 JSON 貼回「自訂翻譯」或傳給開發者
struct MissingStringsView: View {
    @EnvironmentObject private var model: ShellModel
    @State private var copied = false

    private var templateJSON: String {
        let dict = Dictionary(model.missing.map { ($0, "") }, uniquingKeysWith: { a, _ in a })
        let data = (try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys])) ?? Data()
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    var body: some View {
        List {
            if model.missing.isEmpty {
                Text("目前沒有。用一陣子之後，網頁上沒翻到的英文會出現在這裡。")
                    .foregroundStyle(Palette.muted)
            } else {
                Section {
                    Button(copied ? "已複製" : "複製成翻譯範本（JSON）") {
                        UIPasteboard.general.string = templateJSON
                        copied = true
                    }
                    .frame(minHeight: Palette.minTap)
                } footer: {
                    Text("在範本的引號裡填入中文，貼到「自訂翻譯」就會生效。")
                }
                Section("\(model.missing.count) 個字串") {
                    ForEach(model.missing.reversed(), id: \.self) { s in
                        Text(s).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                    }
                }
            }
        }
        .navigationTitle("未翻譯的文字")
        .toolbar {
            if !model.missing.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button("清空", role: .destructive) { model.clearMissing() }
                }
            }
        }
    }
}

struct CustomDictionaryView: View {
    @EnvironmentObject private var model: ShellModel
    @State private var draft = ""
    @State private var error: String?
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("格式：{\"英文\": \"中文\"}。會覆蓋內建的翻譯。")
                .font(.footnote)
                .foregroundStyle(Palette.muted)
            TextEditor(text: $draft)
                .font(.system(.footnote, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel("自訂翻譯 JSON")
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Palette.destructive)
            }
            Button {
                guard ShellModel.parseCustom(draft) != nil else {
                    error = "JSON 格式不正確，請檢查引號和逗號。"
                    return
                }
                error = nil
                model.customDictJSON = draft
                model.applyCustomDictionary()
                saved = true
            } label: {
                Text(saved ? "已套用" : "儲存並套用")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.background)
                    .frame(maxWidth: .infinity, minHeight: Palette.minTap)
                    .background(Palette.accent, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding()
        .navigationTitle("自訂翻譯")
        .onAppear { draft = model.customDictJSON }
        .onChange(of: draft) { _ in saved = false }
    }
}
