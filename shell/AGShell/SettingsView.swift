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
                    LabeledContent("名稱", value: model.sources.info?.name ?? "—")
                    LabeledContent("版本", value: model.sources.info?.version ?? "—")
                    LabeledContent("狀態") {
                        if model.snapshot.ready {
                            Text("運作中").foregroundStyle(Palette.accent)
                        } else if model.sourceProblem != nil {
                            Text("對不上官方網頁").foregroundStyle(Palette.warning)
                        } else {
                            Text(model.sourceConnected ? "讀取中" : "未連線").foregroundStyle(Palette.muted)
                        }
                    }
                    NavigationLink("管理介面源") { SourceManagerView().environmentObject(model) }
                    NavigationLink("介面源除錯") { InspectView().environmentObject(model) }
                } header: {
                    Text("介面源")
                } footer: {
                    Text("介面源是一份 JSON 規則，告訴 App 官方網頁上的對話、按鈕、輸入框在哪裡，概念和「閱讀」App 的書源一樣。官方改版時只要更新介面源。")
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


/// 匯入、更新、匯出介面源
struct SourceManagerView: View {
    @EnvironmentObject private var model: ShellModel
    @State private var urlText = ""
    @State private var pasted = ""
    @State private var message: String?
    @State private var busy = false
    @State private var showPaste = false
    @State private var confirmReset = false

    var body: some View {
        List {
            Section {
                LabeledContent("名稱", value: model.sources.info?.name ?? "—")
                LabeledContent("版本", value: model.sources.info?.version ?? "—")
                if let a = model.sources.info?.author, !a.isEmpty { LabeledContent("作者", value: a) }
                LabeledContent("來源", value: model.sources.isCustom ? "已匯入" : "App 內建")
                if let note = model.sources.info?.note, !note.isEmpty {
                    Text(note).font(.footnote).foregroundStyle(Palette.muted)
                }
            } header: { Text("目前的介面源") }

            Section {
                TextField("https://…/source.json", text: $urlText)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: Palette.minTap)
                Button(busy ? "下載中…" : "從網址匯入") {
                    busy = true
                    Task {
                        if await model.sources.update(from: urlText, force: true) { model.reloadSource() }
                        message = model.sources.lastUpdateMessage
                        busy = false
                    }
                }
                .disabled(busy || urlText.isEmpty)
                .frame(minHeight: Palette.minTap)
                if let u = model.sources.info?.updateUrl, !u.isEmpty {
                    Button("檢查更新") {
                        busy = true
                        Task {
                            if await model.sources.update(from: u) { model.reloadSource() }
                            message = model.sources.lastUpdateMessage
                            busy = false
                        }
                    }
                    .disabled(busy)
                    .frame(minHeight: Palette.minTap)
                }
            } header: {
                Text("網址")
            } footer: {
                Text("介面源裡寫了 updateUrl 的話，每次打開 App 會自動檢查新版。")
            }

            Section {
                Button("貼上介面源 JSON") { showPaste = true }
                    .frame(minHeight: Palette.minTap)
                Button("複製目前的介面源") {
                    UIPasteboard.general.string = model.sources.json
                    message = "已複製到剪貼簿"
                }
                .frame(minHeight: Palette.minTap)
                if model.sources.isCustom {
                    Button("恢復內建介面源", role: .destructive) { confirmReset = true }
                        .frame(minHeight: Palette.minTap)
                }
            }

            if let message {
                Section { Text(message).foregroundStyle(Palette.muted) }
            }
        }
        .navigationTitle("管理介面源")
        .sheet(isPresented: $showPaste) {
            NavigationStack {
                VStack(spacing: 12) {
                    TextEditor(text: $pasted)
                        .font(.system(.footnote, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityLabel("介面源 JSON")
                    if let m = message, showPaste { Text(m).font(.footnote).foregroundStyle(Palette.warning) }
                }
                .padding()
                .navigationTitle("貼上介面源")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showPaste = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("套用") {
                            if let err = model.sources.install(pasted) {
                                message = err
                            } else {
                                message = "已套用 \(model.sources.info?.version ?? "")"
                                showPaste = false
                                model.reloadSource()
                            }
                        }
                        .disabled(pasted.isEmpty)
                    }
                }
                .onAppear {
                    message = nil
                    if pasted.isEmpty, let clip = UIPasteboard.general.string, clip.contains("\"frame\"") { pasted = clip }
                }
            }
        }
        .confirmationDialog("恢復成 App 內建的介面源？", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("恢復", role: .destructive) {
                model.sources.resetToDefault()
                model.reloadSource()
                message = "已恢復內建介面源"
            }
        }
    }
}

/// 擷取官方網頁的結構，給介面源作者寫規則用
struct InspectView: View {
    @EnvironmentObject private var model: ShellModel
    @State private var busy = false

    var body: some View {
        List {
            Section {
                Button(busy ? "擷取中…" : "擷取目前畫面的結構") {
                    busy = true
                    Task {
                        await model.inspect()
                        busy = false
                    }
                }
                .disabled(busy)
                .frame(minHeight: Palette.minTap)
                if let dump = model.inspectDump {
                    ShareLink(item: dump) { Label("分享 / 複製結果", systemImage: "square.and.arrow.up") }
                        .frame(minHeight: Palette.minTap)
                }
            } footer: {
                Text("先到「網頁」分頁打開你想讓 App 支援的畫面（例如有核准請求的對話），再回來按擷取。結果只包含元素的標籤、類別、按鈕文字，不含你輸入框裡的內容；但會包含畫面上的對話文字，分享前可以先看一下。")
            }
            if let p = model.sourceProblem {
                Section("相容性檢查") {
                    ForEach(p, id: \.self) { Text($0).font(.caption.monospaced()) }
                }
            }
            Section("目前抓到的資料") {
                LabeledContent("畫面就緒", value: model.snapshot.ready ? "是" : "否")
                LabeledContent("對話", value: "\(model.snapshot.conversations.count)")
                LabeledContent("訊息", value: "\(model.snapshot.messages.count)")
                LabeledContent("核准請求", value: "\(model.snapshot.approvals.count)")
                LabeledContent("輸入框", value: model.snapshot.composer.present ? "有" : "沒有")
            }
            if let dump = model.inspectDump {
                Section("結構（前 1500 行）") {
                    Text(dump)
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle("介面源除錯")
    }
}
