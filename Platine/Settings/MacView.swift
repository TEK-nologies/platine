import SwiftUI

// MARK: - Ligne d'autorisation

/// Une autorisation : à quoi elle sert, son état réel, et un bouton qui fait la bonne chose
/// (demande de macOS, ou ouverture du bon volet de Réglages Système, puis retour automatique dans Platine).
struct PermissionRow: View {
    @ObservedObject var perms = Permissions.shared
    let kind: Permissions.Kind

    var body: some View {
        let state = perms.state(kind)
        HStack(spacing: 12) {
            Image(systemName: kind.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tint(state).gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(.body.weight(.medium))
                Text(kind.purpose).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            trailing(state)
        }
        .padding(.vertical, 2)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: state)
        .animation(.easeOut(duration: 0.2), value: perms.waitingFor)
    }

    private func tint(_ state: Permissions.State) -> Color {
        switch state {
        case .granted: return .green
        case .denied: return .orange
        case .unavailable, .appMissing: return .gray
        default: return .accentColor
        }
    }

    @ViewBuilder private func trailing(_ state: Permissions.State) -> some View {
        switch state {
        case .granted:
            Label("Autorisé", systemImage: "checkmark.circle.fill")
                .labelStyle(.iconOnly)
                .font(.title2)
                .foregroundStyle(.green)
                .help(String(localized: "Autorisé"))
                .transition(.scale.combined(with: .opacity))
        case .unavailable, .appMissing:
            Text(state.label).font(.caption).foregroundStyle(.secondary)
        default:
            HStack(spacing: 8) {
                if perms.waitingFor == kind {
                    ProgressView().controlSize(.small)
                        .help(String(localized: "Platine revient ici dès que l'autorisation est donnée"))
                }
                Button(buttonTitle(state)) { perms.request(kind) }
                    .buttonStyle(.borderedProminent)
                    .tint(state == .denied ? .orange : .accentColor)
                    .controlSize(.small)
            }
        }
    }

    private func buttonTitle(_ state: Permissions.State) -> String {
        switch state {
        case .denied: return String(localized: "Ouvrir Réglages…")
        case .appNotRunning: return String(localized: "Lancer et autoriser")
        default: return "Autoriser"
        }
    }
}

// MARK: - Réglages › Autorisations

struct PermissionsSettings: View {
    @ObservedObject var perms = Permissions.shared

    var body: some View {
        Form {
            Section {
                ForEach(Permissions.Kind.allCases.filter(\.essential)) { PermissionRow(kind: $0) }
            } header: {
                Text(String(localized: "Pour la musique"))
            } footer: {
                Text(String(localized: "macOS ne pose la question qu'une fois. Si vous avez refusé, le bouton ouvre le bon volet de Réglages Système ; Platine revient tout seul au premier plan quand c'est activé."))
            }
            Section(String(localized: "Selon les fonctions utilisées")) {
                ForEach(Permissions.Kind.allCases.filter { !$0.essential }) { PermissionRow(kind: $0) }
            }
        }
        .formStyle(.grouped)
        .onAppear { perms.refresh() }
    }
}

// MARK: - Réglages › Ce Mac

struct MacSettings: View {
    @State private var info = SystemInfo.current()
    @State private var checks: [HealthCheck] = []
    @State private var network = String(localized: "Vérification…")
    @State private var copied = false
    @ObservedObject private var perms = Permissions.shared

    var body: some View {
        Form {
            Section {
                MacHeader(info: info)
            }

            Section {
                ForEach(checks) { CheckRow(check: $0) }
                LabeledContent(String(localized: "Services en ligne")) {
                    Text(network).foregroundStyle(.secondary)
                }
            } header: {
                Text(String(localized: "Vérifications"))
            } footer: {
                Text(String(localized: "Chaque point indique qui est en cause s'il y a un souci : Platine, un réglage de macOS, ce Mac, ou une autre app / le réseau."))
            }

            Section(String(localized: "Écrans")) {
                ForEach(info.displays, id: \.self) { d in
                    LabeledContent {
                        Text(d.hasNotch ? String(localized: "Encoche · l'île s'y loge") : String(localized: "Sans encoche · île en pastille")).foregroundStyle(.secondary)
                    } label: {
                        Label("\(d.name) — \(d.pixels)\(d.isMain ? " (principal)" : "")", systemImage: d.hasNotch ? "laptopcomputer" : "display")
                    }
                }
            }

            Section(String(localized: "Caméras")) {
                if info.cameras.isEmpty {
                    Label("Aucune caméra détectée", systemImage: "video.slash").foregroundStyle(.secondary)
                }
                ForEach(info.cameras, id: \.self) { c in
                    LabeledContent { Text(c.kind).foregroundStyle(.secondary) } label: { Label(c.name, systemImage: "web.camera") }
                }
            }

            Section(String(localized: "Périphériques USB")) {
                if info.usb.isEmpty {
                    Text("Aucun").foregroundStyle(.secondary)
                }
                ForEach(info.usb, id: \.self) { u in
                    LabeledContent { Text(u.vendor).foregroundStyle(.secondary) } label: { Label(u.name, systemImage: "cable.connector") }
                }
            }

            Section(String(localized: "Son et lecteurs")) {
                LabeledContent(String(localized: "Sortie audio"), value: info.audioOutput)
                ForEach(info.players, id: \.name) { p in
                    LabeledContent(p.name) {
                        Image(systemName: p.installed ? "checkmark.circle.fill" : "minus.circle")
                            .foregroundStyle(p.installed ? .green : .secondary)
                    }
                }
            }

            Section {
                HStack {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(HealthChecks.report(info, checks: checks, network: network), forType: .string)
                        withAnimation { copied = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { withAnimation { copied = false } }
                    } label: {
                        Label(copied ? "Copié" : "Copier le rapport", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.borderedProminent)
                    Button(String(localized: "Afficher le journal")) { NSWorkspace.shared.activateFileViewerSelecting([Diagnostics.fileURL]) }
                    Spacer()
                    Button(String(localized: "Revérifier"), action: reload)
                }
            } footer: {
                Text(String(localized: "Le rapport ne contient ni numéro de série, ni nom d'utilisateur, ni mot de passe. Collez-le dans un message pour demander de l'aide."))
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: reload)
        .onChange(of: perms.states) { _, _ in checks = HealthChecks.run(info) }
    }

    private func reload() {
        perms.refresh()
        info = SystemInfo.current()
        checks = HealthChecks.run(info)
        network = String(localized: "Vérification…")
        Task {
            let n = await HealthChecks.checkNetwork()
            await MainActor.run { network = n }
        }
    }
}

struct MacHeader: View {
    let info: SystemInfo

    private var symbol: String {
        let n = info.macName.lowercased()
        if n.contains("mini") { return "macmini.fill" }
        if n.contains("studio") { return "macstudio.fill" }
        if n.contains("macbook") { return "laptopcomputer" }
        if n.contains("pro") && !n.contains("book") { return "macpro.gen3.fill" }
        return "desktopcomputer"
    }

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.primary)
                .frame(width: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(info.macName).font(.title2.weight(.semibold))
                Text("\(info.chip) · \(info.memoryGB) Go · \(info.macOS)").foregroundStyle(.secondary)
                Text("Platine \(info.appVersion) · \(info.architecture)").font(.caption).foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .padding(.vertical, 6)
    }
}

private struct CheckRow: View {
    let check: HealthCheck

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(color).font(.system(size: 15)).frame(width: 18).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(check.title).font(.body.weight(.medium))
                    if let owner = check.owner, check.level != .ok {
                        Text(LocalizedStringKey(owner.rawValue))
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(color.opacity(0.15)))
                            .foregroundStyle(color)
                    }
                }
                Text(check.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let fix = check.fix, let label = check.fixLabel {
                Button(label, action: fix).controlSize(.small)
            }
        }
    }

    private var icon: String {
        switch check.level {
        case .ok: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        }
    }

    private var color: Color {
        switch check.level {
        case .ok: return .green
        case .info: return .blue
        case .warning: return .orange
        }
    }
}
