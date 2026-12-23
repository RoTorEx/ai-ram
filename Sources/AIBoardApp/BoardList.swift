import AIBoardCore
import SwiftUI

struct BoardRoot: View {
    @ObservedObject var model: BoardModel

    var body: some View {
        HStack(spacing: 0) {
            BoardList(model: model).frame(width: BoardWindow.listWidth).background(Ink.list)
            if let detail = model.detail {
                BoardDrawer(model: model, detail: detail)
                    .id(detail.task.id)
                    .frame(width: BoardWindow.drawerWidth)
                    .background(Ink.page)
                    .disabled(model.openTask == nil)
                    .accessibilityHidden(model.openTask == nil)
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(Ink.text)
        // Wider than the window while the drawer slides away, so the left edge has to hold.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(Ink.list)
        .overlayPreferenceValue(MenuAnchor.self) { anchors in
            GeometryReader { space in
                if let menu = model.menu, let anchor = anchors[menu] {
                    BoardMenuPanel(model: model, menu: menu, button: space[anchor], window: space.size)
                }
            }
        }
        .background { Button("") { model.escape() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        .ignoresSafeArea()
        .alert("That did not work", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
            if !model.contents.isCurrent { Button("Update this board") { model.upgrade() } }
            Button("OK", role: .cancel) {}
        } message: { Text(model.actionError ?? "") }
    }
}

struct BoardList: View {
    @ObservedObject var model: BoardModel

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.isSearching { SearchField(model: model) }
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if !model.contents.isCurrent { olderBoard }
                        if model.editor == .task { NewTaskForm(model: model).id("new") }
                        rows
                    }
                    .padding(.bottom, 8)
                }
                .onChange(of: model.editor) { if $0 == .task { reader.scrollTo("new", anchor: .top) } }
            }
            ListFooter(model: model)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button { model.toggle(menu: .project) } label: {
                HStack(spacing: 6) {
                    Text(model.project?.name ?? "All projects").font(.system(size: 14, weight: .bold)).lineLimit(1)
                    Chevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Project: \(model.project?.name ?? "All projects")")
            .anchorPreference(key: MenuAnchor.self, value: .bounds) { [.project: $0] }
            FilterButton(model: model)
            Spacer(minLength: 4)
            Button("New") { model.edit(.task) }.buttonStyle(SolidButton()).help("New task")
        }
        .padding(.leading, 82)
        .padding(.trailing, 10)
        // The window buttons sit 19 points from the top.
        .frame(height: 38)
        .padding(.bottom, 8)
    }

    @ViewBuilder private var rows: some View {
        let groups = model.groups
        if model.filter.hidden { hiddenHeading }
        if let error = model.readError {
            message(error)
        } else if groups.isEmpty && model.filter.narrows {
            let search = model.filter.search.trimmingCharacters(in: .whitespacesAndNewlines)
            message(search.isEmpty ? model.filter.status == nil && !model.filter.waiting ? "No hidden tasks." : "Nothing matches the filter."
                : "Nothing found for “\(search)”\(model.project.map { " in \($0.name)" } ?? "").")
            if model.filter.status != nil || model.filter.waiting {
                Button("Clear the filter") { model.clearFilter() }.buttonStyle(OutlineButton()).padding(.leading, 16)
            } else if !search.isEmpty && model.project != nil {
                Button("Search all projects") { model.choose(project: nil) }.buttonStyle(OutlineButton()).padding(.leading, 16)
            }
        } else if groups.isEmpty && model.doneCount == 0 {
            message("No tasks here yet.")
        }
        ForEach(groups, id: \.project.id) { group in
            if model.filter.project == nil { ProjectHeading(project: group.project, color: model.color(of: group.project.id).color) }
            ForEach(group.tasks) { task in
                TaskRow(task: task, project: group.project.name, color: model.color(of: task.projectID).color, isOpen: task.id == model.openTask,
                        isSelected: model.selection.contains(task.id), excerpt: model.filter.excerpt(from: task), model: model)
            }
        }
        if model.doneCount > 0 {
            Button("\(model.showsDone ? "Fold" : "Show") \(model.doneCount) done") { model.showsDone.toggle() }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Ink.muted)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
        }
    }

    private var hiddenHeading: some View {
        HStack {
            Label("Hidden tasks", systemImage: "archivebox").font(.system(size: 13, weight: .semibold))
            Spacer()
            Button("Back to the list") { model.showHidden(false) }.buttonStyle(.plain).foregroundStyle(Ink.muted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func message(_ text: String) -> some View {
        Text(text).foregroundStyle(Ink.muted).padding(.horizontal, 16).padding(.vertical, 18).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var olderBoard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("This board was made by an older version. You can read it. To change it, update it once.").fixedSize(horizontal: false, vertical: true)
            Button("Update this board") { model.upgrade() }
                .buttonStyle(OutlineButton())
                .help("Adds two tables. Your tasks do not change, and older versions keep working.")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

private struct ProjectHeading: View {
    let project: BoardProject
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Text(project.name.first.map { String($0).uppercased() } ?? "")
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(color, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityHidden(true)
            Text(project.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
        }
        .padding(EdgeInsets(top: 13, leading: 14, bottom: 4, trailing: 14))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct TaskRow: View {
    let task: BoardTask
    let project: String
    let color: Color
    let isOpen: Bool
    let isSelected: Bool
    let excerpt: String?
    let model: BoardModel
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 9) {
            StatusSymbol(status: task.status, color: isOpen ? .white : nil, cut: isOpen ? color : Ink.list)
            VStack(alignment: .leading, spacing: 1) {
                Text(task.title).lineLimit(1)
                if let excerpt { Text(excerpt).font(.system(size: 11.5)).foregroundStyle(isOpen ? .white.opacity(0.85) : Ink.muted).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            WaitingBadge(count: task.waiting)
            Text(BoardClock.short(task.updatedAt)).font(.system(size: 12)).monospacedDigit().foregroundStyle(isOpen ? .white : Ink.muted)
        }
        .foregroundStyle(isOpen ? .white : Ink.text)
        .padding(.leading, 16)
        .padding(.trailing, 14)
        .frame(height: excerpt == nil ? 30 : 44)
        .background(isOpen ? color : isSelected ? Ink.selection : hovered ? Ink.hover : .clear)
        .overlay(alignment: .leading) { if isSelected { Rectangle().fill(isOpen ? .white : Ink.text).frame(width: 4) } }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture {
            let keys = NSApp.currentEvent?.modifierFlags ?? []
            model.click(task, command: keys.contains(.command), shift: keys.contains(.shift))
        }
        .contextMenu {
            Button(isSelected ? "Deselect" : "Select") { model.select(task) }
            Button(task.isHidden ? "Unhide" : "Hide") { model.setHidden(!task.isHidden, isSelected ? Array(model.selection) : [task.id]) }
        }
        .drags(task)
        .help(task.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(task.title), \(task.status.label), \(project)\(task.waiting > 0 ? ", \(task.waiting) waiting for an agent" : "")\(excerpt.map { ", \($0)" } ?? "")")
        .accessibilityAddTraits(isOpen || isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default) { model.click(task, command: false, shift: false) }
        .accessibilityAction(named: isSelected ? "Deselect" : "Select") { model.select(task) }
        .accessibilityAction(named: task.isHidden ? "Unhide" : "Hide") { model.setHidden(!task.isHidden, [task.id]) }
    }
}

private struct SearchField: View {
    @ObservedObject var model: BoardModel
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.muted).accessibilityHidden(true)
            TextField(model.project.map { "Search \($0.name)" } ?? "Search all projects", text: Binding(get: { model.filter.search }, set: { model.search($0) }))
                .textFieldStyle(.plain)
                .focused($focused)
                .onExitCommand { model.escape() }
            Button { model.endSearch() } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Ink.muted).frame(width: 20, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Leave the search")
            .accessibilityLabel("Leave the search")
        }
        .padding(.leading, 10)
        .padding(.trailing, 5)
        .frame(height: 30)
        .background(Ink.page, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Ink.line))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onChange(of: model.searchRequests) { _ in focused = true }
    }
}

/// Appears for a selection, and after hiding for as long as Undo is offered.
private struct ListFooter: View {
    @ObservedObject var model: BoardModel

    var body: some View {
        if !model.selection.isEmpty {
            bar {
                Text("\(model.selection.count) selected").monospacedDigit()
                Spacer(minLength: 4)
                Button("Cancel") { model.clearSelection() }.buttonStyle(.plain).foregroundStyle(Ink.muted)
                Button(model.filter.hidden ? "Unhide" : "Hide") { model.setHidden(!model.filter.hidden, Array(model.selection)) }.buttonStyle(SolidButton())
            }
        } else if let notice = model.notice {
            bar {
                Text(notice.text).lineLimit(2).help(notice.hidden ? "Nothing is deleted. Hidden tasks are in the filter. Reports of an agent at work still arrive." : "")
                Spacer(minLength: 4)
                Button("Undo") { model.undoNotice() }.buttonStyle(OutlineButton())
            }
        }
    }

    private func bar(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 12, content: content)
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .frame(height: 46)
            .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
    }
}

private struct NewTaskForm: View {
    @ObservedObject var model: BoardModel
    @State private var title = ""
    @State private var chosen = ""
    @FocusState private var focused: Bool

    private var projects: [BoardProject] { model.contents.projects.filter { !$0.isLoose } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("What needs doing?", text: $title)
                .textFieldStyle(.plain)
                .focused($focused)
                .padding(.horizontal, 9)
                .frame(height: 32)
                .background(Ink.page, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Ink.accent, lineWidth: 1.5))
                .onSubmit { model.createTask(title, projectID: target) }
            if model.filter.project == nil {
                Menu {
                    ForEach(projects) { project in Button(project.name) { chosen = project.id } }
                    if !projects.isEmpty { Divider() }
                    Button(BoardRules.looseProjectName) { chosen = "none" }
                } label: { Text(name).foregroundStyle(Ink.muted) }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel("Project: \(name)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    private var target: String? {
        if let id = model.filter.project { return id }
        return chosen == "none" ? nil : projects.first { $0.id == chosen }?.id ?? projects.first?.id
    }

    private var name: String { projects.first { $0.id == target }?.name ?? BoardRules.looseProjectName }
}

/// Quiet until it is used. Then it shows what it filters by.
private struct FilterButton: View {
    @ObservedObject var model: BoardModel

    var body: some View {
        let filter = model.filter
        Button { model.toggle(menu: .filter) } label: {
            HStack(spacing: 4) {
                if let status = filter.status { StatusSymbol(status: status, cut: Ink.list) }
                if filter.waiting { Text("+").font(.system(size: 12, weight: .bold)).foregroundStyle(Ink.onAccent).frame(width: 16, height: 16).background(Ink.accent, in: Circle()) }
                if filter.hidden { Image(systemName: "archivebox").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.text) }
                if filter.status == nil && !filter.waiting && !filter.hidden { Image(systemName: "line.3.horizontal.decrease").font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.muted) }
            }
            .frame(minWidth: 24, minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Filter the list")
        .accessibilityLabel((["Filter"] + [filter.status?.label, filter.waiting ? "addition waiting" : nil, filter.hidden ? "hidden tasks" : nil].compactMap { $0 }).joined(separator: ", "))
        .anchorPreference(key: MenuAnchor.self, value: .bounds) { [.filter: $0] }
    }
}

// MARK: - Menus inside the window

struct MenuAnchor: PreferenceKey {
    static let defaultValue: [BoardModel.Menu: Anchor<CGRect>] = [:]
    static func reduce(value: inout [BoardModel.Menu: Anchor<CGRect>], nextValue: () -> [BoardModel.Menu: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

struct BoardMenuPanel: View {
    @ObservedObject var model: BoardModel
    let menu: BoardModel.Menu
    let button: CGRect
    let window: CGSize
    private let width: CGFloat = 216

    var body: some View {
        let top = button.maxY + 6
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001).onTapGesture { model.escape() }
            VStack(alignment: .leading, spacing: 0) { items }
                .padding(5)
                .frame(width: width, alignment: .leading)
                .background(Ink.page, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line))
                .shadow(color: .black.opacity(0.3), radius: 16, y: 10)
                .frame(maxHeight: window.height - top - 8, alignment: .top)
                .offset(x: max(8, min(button.minX - 8, window.width - width - 8)), y: top)
        }
    }

    @ViewBuilder private var items: some View {
        switch menu {
        case .project:
            let all = model.contents.projects
            item("All projects", on: model.filter.project == nil, note: "\(all.reduce(0) { $0 + $1.count })") { square(ProjectColor.loose.color) } action: { model.choose(project: nil) }
            ViewThatFits(in: .vertical) {
                VStack(spacing: 0) { projects(all) }
                ScrollView { VStack(spacing: 0) { projects(all) } }
            }
            divider
            if model.editor == .project {
                NewProjectField(model: model)
            } else {
                item("New project", on: false) { Image(systemName: "plus").font(.system(size: 10, weight: .bold)).frame(width: 10) } action: { model.edit(.project) }
            }
        case .filter:
            item("Search", on: false, note: "⌘F") { symbol("magnifyingglass") } action: { model.beginSearch() }
            divider
            item("Any status", on: model.filter.status == nil) { Color.clear.frame(width: 16, height: 16) } action: { model.choose(status: nil) }
            ForEach(BoardStatus.allCases, id: \.self) { status in
                item(status.label, on: model.filter.status == status) { StatusSymbol(status: status) } action: { model.choose(status: status) }
            }
            divider
            item("Waiting for an agent", on: model.filter.waiting) { WaitingBadge(count: 1).scaleEffect(0.85).frame(width: 16) } action: { model.toggleWaiting() }
                .help("Tasks with an addition nobody has taken")
            item("Hidden tasks", on: model.filter.hidden, note: "\(model.hiddenCount)") { symbol("archivebox") } action: { model.showHidden(!model.filter.hidden) }
        case .status where model.detail?.task.isHidden == true:
            hide(false)
        case .status:
            let unfinished = model.detail?.unfinished ?? 0
            ForEach(BoardRules.choices(unfinished: unfinished, current: model.detail?.task.status), id: \.self) { status in
                item(status.label, on: model.detail?.task.status == status) { StatusSymbol(status: status) } action: { model.move(to: status) }
            }
            if unfinished > 0 {
                Text("Review and done come after \(unfinished == 1 ? "the open addition is" : "the \(unfinished) open additions are") finished.")
                    .font(.system(size: 12)).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 9).padding(.vertical, 6)
            }
            divider
            hide(true)
        }
    }

    private func hide(_ hidden: Bool) -> some View {
        item(hidden ? "Hide" : "Unhide", on: false) { symbol(hidden ? "archivebox" : "arrow.uturn.backward") } action: { model.setHidden(hidden, [model.openTask].compactMap { $0 }) }
            .help(hidden ? "Takes the task out of the list. Nothing is deleted." : "Puts the task back in the list")
    }

    private func symbol(_ name: String) -> some View { Image(systemName: name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.muted).frame(width: 16, height: 16) }

    private func projects(_ all: [BoardProject]) -> some View {
        ForEach(all) { project in
            item(project.name, on: model.filter.project == project.id, note: "\(project.count)") { square(model.color(of: project.id).color) } action: { model.choose(project: project.id) }
        }
    }

    private var divider: some View { Rectangle().fill(Ink.line).frame(height: 1).padding(.vertical, 5) }
    private func square(_ color: Color) -> some View { RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10) }

    private func item(_ title: String, on: Bool, note: String? = nil, @ViewBuilder icon: () -> some View, action: @escaping () -> Void) -> some View {
        MenuItem(title: title, on: on, note: note, icon: icon(), action: action)
    }
}

private struct MenuItem<Icon: View>: View {
    let title: String
    let on: Bool
    let note: String?
    let icon: Icon
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                icon.accessibilityHidden(true)
                Text(title).fontWeight(on ? .bold : .regular).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                if let note { Text(note).monospacedDigit().foregroundStyle(Ink.muted) }
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(hovered ? Ink.hover : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct NewProjectField: View {
    @ObservedObject var model: BoardModel
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Name", text: $name)
            .textFieldStyle(.plain)
            .focused($focused)
            .padding(.horizontal, 9)
            .frame(height: 30)
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Ink.accent, lineWidth: 1.5))
            .onSubmit { model.createProject(name) }
            .onAppear { DispatchQueue.main.async { focused = true } }
            .accessibilityLabel("Name of the new project")
    }
}
