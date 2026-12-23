import AIBoardCore
import AppKit
import SwiftUI

struct BoardDrawer: View {
    @ObservedObject var model: BoardModel
    let detail: BoardTaskDetail

    private var task: BoardTask { detail.task }
    private var color: Color { model.color(of: task.projectID).color }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            band
            ScrollViewReader { reader in
                ScrollView {
                    Group {
                        if model.tab == .task { asked } else { ActivityLog(detail: detail, color: color) }
                    }
                    .padding(EdgeInsets(top: 20, leading: 20, bottom: 24, trailing: 20))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(height: 0).id("end")
                }
                .id(model.tab)
                .onChange(of: model.editor) { if $0 == .addition || $0 == .description { reader.scrollTo("end", anchor: .bottom) } }
                .onChange(of: detail.additions.count) { _ in reader.scrollTo("end", anchor: .bottom) }
            }
        }
    }

    // MARK: - Header in the project's colour

    private var band: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(task.title)
                .font(.system(size: 19, weight: .bold))
                .tracking(-0.2)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, 28)
                .help(task.title)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 14) {
                Button { model.toggle(menu: .status) } label: {
                    HStack(spacing: 6) {
                        StatusSymbol(status: task.status, color: .white, cut: color)
                        Text(task.status.label).fontWeight(.semibold)
                        Chevron()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityLabel("Status: \(task.status.label)")
                .anchorPreference(key: MenuAnchor.self, value: .bounds) { [.status: $0] }
                Text(repository).lineLimit(1).truncationMode(.middle).help(repository)
                TaskKey(task: task)
            }
            .foregroundStyle(.white.opacity(0.9))
            .padding(.top, 8)
            .padding(.bottom, 13)
            HStack(spacing: 4) {
                tab("Task", .task)
                tab("Activity", .activity)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color)
        .overlay(alignment: .topTrailing) {
            Button { model.close() } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 26, height: 26).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close the task")
            .accessibilityLabel("Close the task")
            .padding(11)
        }
    }

    private var repository: String { model.contents.projects.first { $0.id == task.projectID }?.displayRepository ?? "" }

    private func tab(_ title: String, _ tab: BoardModel.Tab) -> some View {
        let on = model.tab == tab
        return Button { model.edit(nil); model.tab = tab } label: {
            Text(title)
                .fontWeight(.semibold)
                .foregroundStyle(on ? Ink.text : .white.opacity(0.9))
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background { if on { TabShape().fill(Ink.page) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: - What was asked, and what came of it

    private var asked: some View {
        VStack(alignment: .leading, spacing: 17) {
            request(outcome: detail.outcome(), isTask: true) {
                if !detail.description.isEmpty {
                    BoardMarkdown(detail.description)
                } else if task.isHidden {
                    Text("No description").foregroundStyle(Ink.muted)
                } else if model.editor == .description {
                    BoardWriter(prompt: "What should be done?", save: model.write, cancel: { model.edit(nil) })
                } else {
                    Button("Write a description") { model.edit(.description) }.buttonStyle(OutlineButton())
                }
            }
            ForEach(detail.additions) { addition in
                request(outcome: detail.outcome(addition: addition.number), isTask: false) {
                    Text(addition.text).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
                .contentShape(Rectangle())
                .drags(task, addition: addition.number)
                .help("\(task.key).\(addition.number). Drag it into a terminal or chat.")
            }
            if task.isHidden {
                HStack(spacing: 12) {
                    Text("This task is hidden.").foregroundStyle(Ink.muted)
                    Button("Unhide") { model.setHidden(false, [task.id]) }.buttonStyle(OutlineButton())
                }
            } else if model.editor == .addition {
                BoardWriter(prompt: "What should be added?", save: model.write, cancel: { model.edit(nil) })
            } else if !detail.description.isEmpty {
                Button("Add to this task") { model.edit(.addition) }.buttonStyle(OutlineButton())
            }
        }
    }

    private func request(outcome: BoardOutcome, isTask: Bool, @ViewBuilder text: () -> some View) -> some View {
        let symbol: BoardStatus = outcome.state == .done ? .done : outcome.state == .taken ? .inProgress : isTask && task.status == .draft ? .draft : .toDo
        return HStack(alignment: .top, spacing: 11) {
            StatusSymbol(status: symbol).padding(.top, isTask ? 2 : 1)
            VStack(alignment: .leading, spacing: 4) {
                text()
                switch outcome.state {
                case .done:
                    (Text(outcome.result.isEmpty ? "Finished." : outcome.result).foregroundColor(Ink.done).fontWeight(.medium)
                        + Text("  \(by(outcome))").foregroundColor(Ink.muted))
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(outcome.result)
                case .taken:
                    Text("\((outcome.actor?.label ?? "agent").capitalizedFirst) \(outcome.actor?.isPerson == true ? "are" : "is") working on it").fontWeight(.semibold).foregroundStyle(Ink.progress)
                case .open:
                    if !isTask { Text("Waiting for an agent").fontWeight(.semibold).foregroundStyle(Ink.accent) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func by(_ outcome: BoardOutcome) -> String {
        [outcome.actor?.label, outcome.at.map { BoardClock.short($0) }].compactMap { $0 }.joined(separator: ", ").replacingOccurrences(of: " ", with: "\u{00A0}")
    }
}

/// Click copies the UUID, dragging gives a command.
private struct TaskKey: View {
    let task: BoardTask
    @State private var copied = false

    var body: some View {
        HStack(spacing: 5) {
            Text(copied ? "Copied" : task.key).font(.system(size: 12, design: .monospaced))
            Image(systemName: "square.on.square").font(.system(size: 10))
        }
        .fixedSize()
        .contentShape(Rectangle())
        .onTapGesture(perform: copy)
        .drags(task)
        .help("Click to copy the UUID. Drag into a terminal or chat.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(task.key), copy the UUID")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, copy)
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(task.id, forType: .string)
        Task {
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            copied = false
        }
    }
}

private struct TabShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r: CGFloat = 8
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: r)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: r)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Activity

private struct ActivityLog: View {
    let detail: BoardTaskDetail
    let color: Color
    @State private var unfolded: Set<String> = []

    private struct Line: Identifiable {
        let id: String
        var entry: BoardEntry?
        var folded: [BoardEntry] = []
        var isMinor = true
    }

    private var lines: [Line] {
        detail.moments.flatMap { moment -> [Line] in
            switch moment {
            case .event(let entry): return [Line(id: entry.id, entry: entry, isMinor: false)]
            case .notes(let notes):
                // The oldest note names the group, so new notes do not fold it again.
                let id = "notes-\(notes.last?.id ?? "")"
                if notes.count > 2 && !unfolded.contains(id) { return [Line(id: id, folded: notes)] }
                return notes.map { Line(id: $0.id, entry: $0) }
            }
        }
    }

    var body: some View {
        let lines = lines
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(lines) { line in row(line, isLast: line.id == lines.last?.id) }
        }
    }

    private func row(_ line: Line, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(line.entry.map { BoardClock.short($0.at) } ?? "")
                .font(.system(size: 12)).monospacedDigit().foregroundStyle(Ink.muted)
                .frame(width: 48, alignment: .leading)
                .help(line.entry.map { BoardClock.full($0.at) } ?? "")
            dot(line).frame(width: 20, height: 18)
            content(line).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.bottom, isLast ? 0 : 13)
        .background(alignment: .topLeading) {
            if !isLast { Rectangle().fill(Ink.line).frame(width: 2).padding(.leading, 65).padding(.top, 14).padding(.bottom, -4) }
        }
    }

    @ViewBuilder private func dot(_ line: Line) -> some View {
        if line.isMinor {
            Circle().fill(Ink.status(.draft)).frame(width: 6, height: 6)
        } else {
            let entry = line.entry!
            switch entry.kind {
            case .taken: Circle().strokeBorder(Ink.done, lineWidth: 2.5).background(Ink.page, in: Circle()).frame(width: 12, height: 12)
            case .added, .blocked: Circle().fill(Ink.accent).frame(width: 12, height: 12)
            default: Circle().fill(Ink.done).frame(width: 12, height: 12)
            }
        }
    }

    @ViewBuilder private func content(_ line: Line) -> some View {
        if let entry = line.entry, line.isMinor {
            LongText(text: minor(entry)).font(.system(size: 12.5)).foregroundStyle(Ink.muted)
        } else if let entry = line.entry {
            VStack(alignment: .leading, spacing: 0) {
                (Text(entry.actor.label).bold() + Text(" \(phrase(entry))")
                    + Text(entry.kind == .taken ? entry.actor.shortSession.map { "  session \($0)" } ?? "" : "").font(.system(size: 11.5)).foregroundColor(Ink.muted))
                    .help(entry.actor.session.map { "Session \($0)" } ?? "")
                if !entry.text.isEmpty { LongText(text: entry.text) }
            }
        } else {
            Button("\(line.folded.count) notes by \(names(line.folded))") { unfolded.insert(line.id) }
                .buttonStyle(.plain).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.muted)
        }
    }

    private func names(_ notes: [BoardEntry]) -> String {
        var seen: [String] = []
        for note in notes {
            let name = note.actor.isPerson ? "you" : note.actor.name
            if !seen.contains(name) { seen.append(name) }
        }
        return seen.joined(separator: ", ")
    }

    private func minor(_ entry: BoardEntry) -> String {
        switch entry.kind {
        case .created: return "\(entry.actor.label.capitalizedFirst) created the task"
        case .hidden, .unhidden: return "\(entry.actor.label.capitalizedFirst) \(entry.kind == .hidden ? "hid" : "unhid") the task"
        case .status: return "\(entry.actor.label.capitalizedFirst) moved it to \(entry.to?.label.lowercased() ?? "")"
        default: return entry.text
        }
    }

    private func phrase(_ entry: BoardEntry) -> String {
        switch entry.kind {
        case .taken:
            if let number = entry.addition { return "took addition \(number)" }
            return entry.also.isEmpty ? "took the task" : "took the task and addition \(entry.also.map(String.init).joined(separator: ", "))"
        case .finished: return entry.addition.map { "finished addition \($0)" } ?? "finished the task"
        case .added: return "added to the task"
        case .blocked: return "is blocked"
        default: return "marked it done"
        }
    }
}

/// Reports can run to pages. They start short and open on a click.
private struct LongText: View {
    let text: String
    @State private var whole = false

    private var isLong: Bool { text.count > 420 || text.filter { $0 == "\n" }.count > 8 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text).lineSpacing(1).lineLimit(isLong && !whole ? 6 : nil).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            if isLong {
                Button(whole ? "Show less" : "Show all") { whole.toggle() }.buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(Ink.muted)
            }
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
