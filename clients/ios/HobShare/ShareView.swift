import SwiftUI

/// The share sheet's one screen: the photos, who they are for, what to do
/// with them, Send.
struct ShareView: View {
    @Bindable var model: ShareModel
    @FocusState private var askFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                if model.client == nil {
                    Section {
                        Text("Open Hob and sign in first. The share sheet uses the app's key.")
                    }
                } else {
                    content
                }
            }
            .navigationTitle("Hob mission")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { model.cancelled() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.sending {
                        ProgressView()
                    } else {
                        Button("Send") { Task { await model.send() } }
                            .bold()
                            .disabled(!model.canSend)
                    }
                }
            }
            .task {
                await model.load()
                askFocused = true
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.preparing || !model.images.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(model.images) { image in
                            Image(uiImage: image.thumbnail)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 84, height: 84)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        if model.preparing { ProgressView().frame(width: 84, height: 84) }
                    }
                }
            } footer: {
                Text("Resized to send. Location and other photo metadata are left behind.")
            }
        }

        Section("For") {
            TextField("Agent (e.g. skipsy)", text: $model.assignee)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !model.recentAssignees.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(model.recentAssignees, id: \.self) { name in
                            Button(name) { model.assignee = name }
                                .buttonStyle(.bordered)
                                .tint(name == model.assignee ? Color.accentColor : Color.secondary)
                        }
                    }
                }
            }
        }

        Section {
            TextField("Email this to the landlord with a note about the leak…", text: $model.ask, axis: .vertical)
                .lineLimit(3...10)
                .focused($askFocused)
        } header: {
            Text("What should they do?")
        } footer: {
            Text("The first line becomes the mission's title. hob still asks you before anything is sent on your behalf.")
        }

        if let error = model.error {
            Section { Text(error).foregroundStyle(.red) }
        }
        if let queued = model.queued {
            Section {
                Label("Queued for \(queued.assignee)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
    }
}
