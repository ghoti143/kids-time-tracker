import SwiftUI

// MARK: - Helpers

/// "1h 20m left"-style text is built from this: "1h 20m", "45m", "30s", "0m".
func formatDuration(_ seconds: Double) -> String {
    let total = max(0, Int(seconds.rounded(.down)))
    let h = total / 3600
    let m = (total % 3600) / 60
    if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
    if m > 0 { return "\(m)m" }
    return total > 0 ? "\(total)s" : "0m"
}

private func formatLeft(_ seconds: Double) -> String {
    seconds <= 0 ? "No time left" : "\(formatDuration(seconds)) left"
}

private func formatClock(_ seconds: Double) -> String {
    let total = max(0, Int(seconds.rounded(.up)))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

private func formatMinutes(_ minutes: Int) -> String {
    formatDuration(Double(minutes * 60))
}

// MARK: - PIN prompt

struct PINPromptView: View {
    let title: String
    let onSuccess: () -> Void
    let onCancel: (() -> Void)?

    @State private var pin = ""
    @State private var wrong = false
    @FocusState private var focused: Bool

    init(title: String, onSuccess: @escaping () -> Void, onCancel: (() -> Void)? = nil) {
        self.title = title
        self.onSuccess = onSuccess
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(title).font(.headline).multilineTextAlignment(.center)
            SecureField("PIN", text: $pin)
                .textFieldStyle(.roundedBorder)
                .frame(width: 180)
                .multilineTextAlignment(.center)
                .focused($focused)
                .onSubmit(submit)
            if wrong {
                Text("Wrong PIN").font(.callout).foregroundColor(.red)
            }
            HStack {
                if let onCancel = onCancel {
                    Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                }
                Button("Unlock", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(pin.isEmpty)
            }
        }
        .padding(20)
        .onAppear { focused = true }
    }

    private func submit() {
        if Store.shared.verifyPIN(pin) {
            wrong = false
            pin = ""
            onSuccess()
        } else {
            wrong = true
            pin = ""
            focused = true
        }
    }
}

// MARK: - PIN setup

struct PINSetupView: View {
    let onDone: () -> Void

    @State private var pin = ""
    @State private var confirm = ""
    @State private var error: String? = nil
    @FocusState private var focused: Bool

    init(onDone: @escaping () -> Void) {
        self.onDone = onDone
    }

    var body: some View {
        VStack(spacing: 12) {
            Text("Create a grown-up PIN").font(.headline)
            Text("At least 4 characters. You'll need it to change settings or add time.")
                .font(.callout).foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            SecureField("New PIN", text: $pin)
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .focused($focused)
            SecureField("Confirm PIN", text: $confirm)
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .onSubmit(save)
            if let error = error {
                Text(error).font(.callout).foregroundColor(.red)
            }
            Button("Save PIN", action: save)
                .keyboardShortcut(.defaultAction)
        }
        .padding(20)
        .frame(minWidth: 300)
        .onAppear { focused = true }
    }

    private func save() {
        if pin.count < 4 {
            error = "PIN must be at least 4 characters."
        } else if pin != confirm {
            error = "The PINs don't match."
            confirm = ""
        } else {
            Store.shared.setPIN(pin)
            pin = ""
            confirm = ""
            error = nil
            onDone()
        }
    }
}

// MARK: - Picker

struct PickerView: View {
    let actions: AppActions
    @ObservedObject private var store = Store.shared

    private enum Overlay { case none, setup, prompt }
    @State private var overlay: Overlay = .none

    init(actions: AppActions) {
        self.actions = actions
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.10, green: 0.12, blue: 0.32),
                                    Color(red: 0.30, green: 0.14, blue: 0.45)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()

            VStack(spacing: 40) {
                Text("Who's using the computer?")
                    .font(.system(size: 54, weight: .bold, design: .rounded))
                    .foregroundColor(.white)

                if store.kids.isEmpty {
                    Text("Ask a grown-up to set things up.")
                        .font(.system(size: 28, design: .rounded))
                        .foregroundColor(.white.opacity(0.85))
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 320), spacing: 28)],
                                  spacing: 28) {
                            ForEach(store.kids) { kid in
                                kidButton(kid)
                            }
                        }
                        .padding(.horizontal, 60)
                    }
                    .frame(maxWidth: 1100, maxHeight: 520)
                }
            }

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Button("Grown-ups") {
                        overlay = store.hasPIN ? .prompt : .setup
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.white.opacity(0.45))
                    .padding(24)
                }
            }

            if overlay != .none {
                Color.black.opacity(0.5).ignoresSafeArea()
                    .onTapGesture { overlay = .none }
                Group {
                    if overlay == .setup {
                        PINSetupView {
                            overlay = .none
                            actions.openAdmin()
                        }
                    } else {
                        PINPromptView(title: "Grown-ups: enter your PIN",
                                      onSuccess: {
                                          overlay = .none
                                          actions.openAdmin()
                                      },
                                      onCancel: { overlay = .none })
                    }
                }
                .background(RoundedRectangle(cornerRadius: 16).fill(.regularMaterial))
                .shadow(radius: 20)
            }
        }
    }

    private func kidButton(_ kid: Kid) -> some View {
        let left = store.remainingSeconds(for: kid.id)
        return Button {
            actions.startSession(kidID: kid.id)
        } label: {
            VStack(spacing: 10) {
                Text(kid.name)
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(formatLeft(left))
                    .font(.system(size: 22, design: .rounded))
                    .opacity(0.9)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: 140)
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 28)
                .fill(left > 0 ? Color.blue.opacity(0.65) : Color.gray.opacity(0.5)))
            .overlay(RoundedRectangle(cornerRadius: 28).stroke(Color.white.opacity(0.35), lineWidth: 2))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Expired

struct ExpiredView: View {
    let actions: AppActions
    @ObservedObject var session: SessionState
    @ObservedObject private var store = Store.shared
    @State private var unlocked = false

    init(actions: AppActions, session: SessionState) {
        self.actions = actions
        self.session = session
    }

    private var kidName: String {
        session.activeKidID.flatMap { store.kid($0)?.name } ?? "Hey"
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.45, green: 0.08, blue: 0.14),
                                    Color(red: 0.18, green: 0.10, blue: 0.40)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 28) {
                Text("Time's up!")
                    .font(.system(size: 80, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
                Text("\(kidName), your computer time for today is over.")
                    .font(.system(size: 28, design: .rounded))
                    .foregroundColor(.white.opacity(0.9))
                    .multilineTextAlignment(.center)

                Button("Switch user") { actions.endSession() }
                    .controlSize(.large)

                grownUpArea
                    .frame(width: 380)
                    .background(RoundedRectangle(cornerRadius: 16).fill(.regularMaterial))
                    .padding(.top, 12)
            }
            .padding(40)
        }
        .onAppear { unlocked = false }
        .onChange(of: session.activeKidID) { _ in unlocked = false }
    }

    @ViewBuilder
    private var grownUpArea: some View {
        if unlocked {
            VStack(spacing: 12) {
                Text("Add more time").font(.headline)
                HStack {
                    grantButton("+15 min", 15)
                    grantButton("+30 min", 30)
                }
                HStack {
                    grantButton("+1 hour", 60)
                    grantButton("+2 hours", 120)
                }
                Button("Open settings") { actions.openAdmin() }
            }
            .padding(20)
        } else {
            PINPromptView(title: "Grown-up: enter PIN to add more time") {
                unlocked = true
            }
        }
    }

    private func grantButton(_ label: String, _ minutes: Int) -> some View {
        Button(label) {
            unlocked = false
            actions.grantAndResume(minutes: minutes)
        }
        .frame(minWidth: 80)
    }
}

// MARK: - Floating timer

struct TimerView: View {
    let actions: AppActions
    @ObservedObject var session: SessionState
    @ObservedObject private var store = Store.shared

    init(actions: AppActions, session: SessionState) {
        self.actions = actions
        self.session = session
    }

    private var kidName: String {
        session.activeKidID.flatMap { store.kid($0)?.name } ?? ""
    }

    private var timeColor: Color {
        if session.remainingSeconds < 60 { return .red }
        if session.remainingSeconds < 300 { return .orange }
        return .primary
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(kidName)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Text(formatClock(session.remainingSeconds))
                    .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundColor(timeColor)
            }
            Spacer(minLength: 0)
            Button { actions.endSession() } label: {
                Image(systemName: "rectangle.portrait.and.arrow.right")
            }
            .help("Done")
            Button { actions.showAdminLogin() } label: {
                Image(systemName: "gearshape")
            }
            .help("Grown-up settings")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .frame(width: 220, height: 56)
        .background(RoundedRectangle(cornerRadius: 28).fill(.ultraThinMaterial))
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(timeColor.opacity(0.4), lineWidth: 1))
    }
}

// MARK: - Admin

struct AdminView: View {
    let actions: AppActions
    @ObservedObject private var store = Store.shared

    @State private var newName = ""
    @State private var newMinutes = 60
    @State private var showChangePIN = false
    @State private var confirmQuit = false

    init(actions: AppActions) {
        self.actions = actions
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Time Tracker Settings").font(.title2.bold())

                    GroupBox(label: Text("Kids").font(.headline)) {
                        VStack(alignment: .leading, spacing: 12) {
                            if store.kids.isEmpty {
                                Text("No kids yet. Add one below.").foregroundColor(.secondary)
                            }
                            ForEach(store.kids) { kid in
                                KidEditorRow(kid: kid)
                                if kid.id != store.kids.last?.id { Divider() }
                            }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    GroupBox(label: Text("Add kid").font(.headline)) {
                        HStack {
                            TextField("Name", text: $newName)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit(addKid)
                            Stepper(value: $newMinutes, in: 0...720, step: 15) {
                                Text("\(formatMinutes(newMinutes)) / day")
                                    .monospacedDigit()
                            }
                            Button("Add", action: addKid)
                                .disabled(trimmedNewName.isEmpty)
                        }
                        .padding(8)
                    }

                    GroupBox(label: Text("Security").font(.headline)) {
                        HStack {
                            Button("Change PIN") { showChangePIN = true }
                            Spacer()
                        }
                        .padding(8)
                    }

                    Text("Forgot the PIN? Delete ~/Library/Application Support/KidsTimeTracker/config.json (or run reset.sh) and relaunch; you'll be asked to create a new PIN and re-add kids.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }

            Divider()
            HStack {
                Button("Quit Time Tracker", role: .destructive) { confirmQuit = true }
                Spacer()
                Button("Close") { actions.closeAdmin() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(minWidth: 560, minHeight: 520)
        .sheet(isPresented: $showChangePIN) {
            PINSetupView { showChangePIN = false }
        }
        .confirmationDialog("Quit Time Tracker?", isPresented: $confirmQuit) {
            Button("Quit", role: .destructive) { actions.quitApp() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Time will not be tracked until the next login.")
        }
    }

    private var trimmedNewName: String {
        newName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func addKid() {
        guard !trimmedNewName.isEmpty else { return }
        store.addKid(name: trimmedNewName, dailyMinutes: newMinutes)
        newName = ""
    }
}

/// One editable kid. Keeps a local copy of name/minutes and writes it to the store on commit,
/// so the once-a-second store updates never fight with typing.
private struct KidEditorRow: View {
    let kid: Kid
    @ObservedObject private var store = Store.shared

    @State private var name: String
    @State private var minutes: Int
    @State private var confirmDelete = false
    @FocusState private var nameFocused: Bool

    init(kid: Kid) {
        self.kid = kid
        _name = State(initialValue: kid.name)
        _minutes = State(initialValue: kid.dailyMinutes)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($nameFocused)
                    .onSubmit(commit)
                    .onChange(of: nameFocused) { focused in
                        if !focused { commit() }
                    }
                Stepper(value: $minutes, in: 0...720, step: 15) {
                    Text("\(formatMinutes(minutes)) / day")
                        .monospacedDigit()
                }
                .onChange(of: minutes) { _ in commit() }
            }

            Text("Used today: \(formatDuration(store.usedSeconds(for: kid.id))), left: \(formatDuration(store.remainingSeconds(for: kid.id)))")
                .font(.callout)
                .foregroundColor(.secondary)
                .monospacedDigit()

            HStack {
                Text("Add time today:").font(.callout)
                Button("+15m") { store.grantBonus(minutes: 15, for: kid.id) }
                Button("+30m") { store.grantBonus(minutes: 30, for: kid.id) }
                Button("+1h") { store.grantBonus(minutes: 60, for: kid.id) }
                Spacer()
                Button("Reset today") { store.resetToday(for: kid.id) }
                Button("Delete", role: .destructive) { confirmDelete = true }
            }
        }
        .confirmationDialog("Delete \(kid.name)?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { store.removeKid(kid.id) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes them and today's usage.")
        }
    }

    private func commit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = kid
        updated.name = trimmed.isEmpty ? kid.name : trimmed
        updated.dailyMinutes = minutes
        if trimmed.isEmpty { name = kid.name }
        if let current = store.kid(kid.id), current == updated { return }
        store.updateKid(updated)
    }
}
