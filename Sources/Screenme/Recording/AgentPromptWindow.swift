import AppKit
import SwiftUI

/// The review of a recording for an agent: its tasks, to correct and send.
@MainActor
enum AgentPromptWindow {
    static func show(_ report: AIReport) {
        let id = "agentPrompt-\(report.folder.path)"
        let window = WindowPresenter.shared.show(id, title: "Tasks for Your Agent", size: CGSize(width: 720, height: 720),
                                                 style: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]) {
            AgentPromptView(report: report) { WindowPresenter.shared.close(id) }
        }
        window.contentMinSize = CGSize(width: 560, height: 420)
    }
}

private struct AgentPromptView: View {
    let report: AIReport
    let close: () -> Void
    @State private var prompt: AgentPrompt
    @State private var agent: AgentApp?
    private let agents = AgentApp.allCases.filter(\.isInstalled)

    init(report: AIReport, close: @escaping () -> Void) {
        self.report = report
        self.close = close
        _prompt = State(initialValue: AgentPrompt(report))
        let last = Prefs[Pref.agentApp]
        _agent = State(initialValue: agents.contains(last) ? last : agents.first)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        TextField("Title", text: $prompt.title)
                            .textFieldStyle(.plain)
                            .font(.dsDisplay)
                        Text("From your \(Duration.format(report.environment.video.duration)) recording. Check the tasks, then send them.")
                            .font(.dsCallout)
                            .foregroundStyle(Palette.secondaryLabel)
                    }
                    if case .silent(let why) = report.narration {
                        Label("No words to read. \(why)", systemImage: "waveform.slash")
                            .font(.dsCallout)
                            .foregroundStyle(Palette.warning)
                    }
                    ForEach(Array($prompt.tasks.enumerated()), id: \.element.id) { index, $task in
                        TaskCard(number: index + 1, task: $task, report: report,
                                 merge: index == 0 ? nil : { withAnimation(.panelIfAllowed) { prompt.mergeIntoPrevious(task.id) } },
                                 remove: prompt.tasks.count == 1 ? nil : { withAnimation(.panelIfAllowed) { prompt.tasks.removeAll { $0.id == task.id } } })
                    }
                    if !prompt.pages.isEmpty { pages }
                }
                .padding(.horizontal, Space.xxxl)
                .padding(.top, 44)
                .padding(.bottom, Space.xxl)
            }
            Divider()
            footer
        }
        .background(Palette.panel)
        .ignoresSafeArea(edges: .top)
    }

    private var pages: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Pages you had open").font(.dsHeadline)
            ForEach(prompt.pages) { page in
                HStack(spacing: Space.m) {
                    Image(systemName: "link").foregroundStyle(Palette.secondaryLabel)
                    Text(page.title.isEmpty ? page.url : page.title).lineLimit(1)
                    Text(page.url).lineLimit(1).truncationMode(.middle).foregroundStyle(Palette.secondaryLabel)
                    Spacer(minLength: 0)
                    SymbolButton("Leave Out", symbol: "xmark", help: "Leaves this page out of the tasks. The recording and its summary still show it.", style: .toolbar(width: 22)) {
                        prompt.pages.removeAll { $0.id == page.id }
                    }
                }
                .font(.dsCallout)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: Space.m) {
            GlassCapsuleButton(title: "Show Files", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([report.folder.appendingPathComponent(ReportLayout.summary)])
            }
            Spacer()
            GlassCapsuleButton(title: "Copy Prompt", systemImage: "doc.on.doc") { copy() }
                .help("Copies the tasks and the picture of all frames, to paste into any agent.")
            if let agent {
                if agents.count > 1 {
                    GlassMenuButton(title: agent.title, help: "Choose the agent to send to") {
                        Picker("Agent", selection: Binding(get: { agent }, set: { self.agent = $0; Prefs[Pref.agentApp] = $0 })) {
                            ForEach(agents) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.inline)
                    }
                }
                GlassCapsuleButton(title: agents.count > 1 ? "Send" : "Send to \(agent.title)", systemImage: "paperplane.fill", isProminent: true) {
                    send(to: agent)
                }
                .keyboardShortcut(.return, modifiers: .command)
                .help("Opens \(agent.title) with the message written. You press Return there to send it. (⌘Return)")
            }
        }
        .padding(.horizontal, Space.xxl)
        .padding(.vertical, Space.l)
    }

    /// Writes the tasks as they are now next to the report. Nil, with the error shown, when it cannot.
    private func write() -> URL? {
        let url = report.folder.appendingPathComponent(ReportLayout.prompt)
        do {
            try prompt.text(for: report).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            CaptureCoordinator.shared.report(error)
            return nil
        }
    }

    private func copy() {
        guard write() != nil else { return }
        AIReporter.copy(prompt.text(for: report), with: report)
        Toast.show("Prompt copied", symbol: "doc.on.doc.fill")
    }

    private func send(to agent: AgentApp) {
        guard let url = write() else { return }
        guard NSWorkspace.shared.open(agent.link(AgentApp.message(promptAt: url, tasks: prompt.tasks.count))) else {
            return Feedback.failure("\(agent.title) did not open. Use Copy Prompt instead.", duration: 3)
        }
        close()
        Toast.show("Ready in \(agent.title). Press Return there to send.", symbol: "paperplane.fill", duration: 3)
    }
}

/// One task: its title, what was said, how to tell it is done, and pictures of what was pointed at.
private struct TaskCard: View {
    let number: Int
    @Binding var task: AgentPrompt.AgentTask
    let report: AIReport
    /// Nil when there is no task before it.
    let merge: (() -> Void)?
    /// Nil for the only task.
    let remove: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(spacing: Space.m) {
                Text("\(number)")
                    .font(.dsNumeric)
                    .foregroundStyle(Palette.onAccent)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Palette.accent))
                TextField("Task", text: $task.title)
                    .textFieldStyle(.plain)
                    .font(.dsTitle)
                if let merge {
                    SymbolButton("Join to the Task Above", symbol: "arrow.up.to.line", help: "Makes one task of the two.", action: merge)
                }
                if let remove {
                    SymbolButton("Remove", symbol: "trash", help: "Leaves this task out.", action: remove)
                }
            }
            field("What to do", text: $task.instructions, prompt: "Nothing was said here. Write what you want.")
            field("Done when", text: $task.acceptance, prompt: "Optional. Left empty, the agent says how it will check before it starts.")
            if !task.pointedAt.isEmpty {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ForEach(task.pointedAt.indices, id: \.self) { Text(task.pointedAt[$0]) }
                }
                .font(.dsCaption)
                .foregroundStyle(Palette.secondaryLabel)
            }
            if !task.keyframes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.m) {
                        ForEach(task.keyframes, id: \.self) { FrameThumbnail(url: report.folder.appendingPathComponent(ReportLayout.frame($0))) }
                    }
                }
            }
        }
        .padding(Space.xl)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.fill))
        .hairline(radius: Radius.card)
    }

    private func field(_ title: String, text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.dsMicro).foregroundStyle(Palette.secondaryLabel)
            TextField(title, text: text, prompt: Text(prompt), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.dsCallout)
                .lineLimit(1...12)
        }
    }
}

/// A keyframe, opened in full with a click.
private struct FrameThumbnail: View {
    let url: URL
    @State private var image: CGImage?

    var body: some View {
        Button { NSWorkspace.shared.open(url) } label: {
            ZStack {
                Palette.fill
                if let image { Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fit) }
            }
            .frame(width: 168, height: 105)
            .clipShape(RoundedRectangle(cornerRadius: Radius.thumbnail, style: .continuous))
            .hairline(radius: Radius.thumbnail)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open Frame")
        .help("Opens the picture in full.")
        .task {
            let url = url
            image = await Task.detached { Thumbnails.decodeImage(at: url, maxPixelSize: 400) }.value
        }
    }
}
