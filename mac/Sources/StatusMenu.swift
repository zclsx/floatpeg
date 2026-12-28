import AppKit

@MainActor
struct StatusMenuState {
    let pinned: TargetWindow?
    let pinnedPauses: Bool
    let isVideo: Bool
    let isConcealed: Bool
    let message: String?
}

@MainActor
final class StatusMenu {
    struct Actions {
        let toggle, pick, unpin, conceal, relaunch, openPermissions, settings, quit: () -> Void
        let select: (WindowInfo) -> Void
    }

    let panel = GlassPanel()
    var isPresented: Bool { panel.isVisible }
    private let actions: Actions
    private var expanded = false
    private var closedAt = Date.distantPast
    private let recentCount = 5

    init(actions: Actions) {
        self.actions = actions
        panel.onClose = { [weak self] in
            self?.expanded = false
            self?.closedAt = Date()
        }
    }

    func toggle(_ state: StatusMenuState, below anchor: CGRect) {
        if isPresented { return panel.dismiss() }
        guard Date().timeIntervalSince(closedAt) > 0.25 else { return }
        show(state, below: anchor)
    }

    func show(_ state: StatusMenuState, below anchor: CGRect, expanded: Bool = false) {
        self.expanded = expanded
        let all = WindowInfo.visible()
        let pinned = all.first { $0.id == state.pinned?.id }
        let others = all.filter { $0.id != state.pinned?.id }
        var rows: [NSView] = []

        if let target = state.pinned {
            rows.append(MenuRow(icon: icon(target.pid), title: pinned?.title.isEmpty == false ? pinned!.title : target.appName,
                                detail: L("menu.pinned", target.appName), trailing: L("menu.unpin"), style: .pinned, tip: pinned?.fullName,
                                action: closing(actions.unpin)))
            rows.append(MenuRow(icon: symbol(state.isConcealed ? "eye" : "eye.slash"), title: L(state.isConcealed ? "menu.show" : "menu.hide"),
                                trailing: Settings.hideShortcut.label, action: closing(actions.conceal)))
            if state.pinnedPauses {
                rows.append(MenuRow(icon: symbol("exclamationmark.triangle.fill"), title: L(state.isVideo ? "menu.videoPauses" : "menu.pauses"), trailing: L("menu.fix"),
                                    style: .warning, action: closing(actions.relaunch)))
            }
            rows.append(MenuRow.divider())
        }
        if !Permissions.granted {
            rows.append(MenuRow(icon: symbol("hand.raised.fill"), title: L("menu.permissions"), trailing: L("menu.open"), style: .warning,
                                action: closing(actions.openPermissions)))
        }
        if let message = state.message { rows.append(MenuRow.note(message)) }
        rows.append(MenuRow(icon: symbol("pin"), title: L("menu.pinCurrent"), trailing: Settings.pinShortcut.label, action: closing(actions.toggle)))
        rows.append(MenuRow(icon: symbol("cursorarrow.rays"), title: L("menu.pick"), trailing: Settings.pickShortcut.label, action: closing(actions.pick)))
        rows.append(MenuRow.divider())
        rows.append(MenuRow.header(L(expanded ? "menu.all" : "menu.recent")))
        if expanded {
            let list = others.map(row)
            rows.append(MenuRow.scroll(list, height: min(CGFloat(list.count) * 34, 340)))
        } else {
            rows += others.prefix(recentCount).map(row)
            if others.count > recentCount {
                rows.append(MenuRow(icon: symbol("ellipsis"), title: L("menu.more", others.count - recentCount), action: { [weak self] in
                    self?.show(state, below: anchor, expanded: true)
                }))
            }
        }
        rows.append(MenuRow.divider())
        rows.append(MenuRow(icon: symbol("gearshape"), title: L("menu.settings"), action: closing(actions.settings)))
        rows.append(MenuRow(icon: symbol("power"), title: L("menu.quit"), action: closing(actions.quit)))
        panel.present(rows, below: anchor)
    }

    private func row(_ window: WindowInfo) -> NSView {
        MenuRow(icon: icon(window.pid), title: window.fullName, badge: window.pausesWhenCovered ? "pause.circle" : nil,
                tip: window.pausesWhenCovered ? "\(window.fullName)\n\(L("menu.pausesTip"))" : window.fullName,
                action: closing { [actions] in actions.select(window) })
    }

    private func closing(_ action: @escaping () -> Void) -> () -> Void {
        { [weak self] in
            self?.panel.dismiss()
            action()
        }
    }

    private func icon(_ pid: pid_t) -> NSImage? { NSRunningApplication(processIdentifier: pid)?.icon }
    private func symbol(_ name: String) -> NSImage? { NSImage(systemSymbolName: name, accessibilityDescription: nil) }
}
