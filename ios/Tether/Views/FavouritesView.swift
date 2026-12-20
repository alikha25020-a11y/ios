import Perception
import SwiftUI
import TetherCore

/// First tab (like Apple's Phone app): starred contacts, tap to call, + to add, swipe to remove.
struct FavouritesView: View {
    @Environment(\.appModel) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var adding = false
    @State private var path: [Contact] = []
    @Namespace private var avatarNamespace

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        NavigationStack(path: $path) {
            List {
                ForEach(model.favourites) { c in
                    HStack(spacing: 12) {
                        HStack(spacing: 12) {
                            Avatar(name: c.name, photo: c.photo, size: 40)
                                .zoomSource(id: c.id, in: avatarNamespace)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.name)
                                    .font(.body.weight(.semibold))
                                    .lineLimit(1)
                                if let p = c.phones.first {
                                    HStack(spacing: 4) {
                                        Image(systemName: "phone.fill")
                                            .font(.caption2)
                                        phoneLabel(p)
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if let p = c.phones.first { model.call(p.n, rememberedFor: p.n) }
                        }

                        Button {
                            path.append(c)
                        } label: {
                            Image(systemName: "info.circle")
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Info"))
                        .accessibilityIdentifier("favourite.info.\(c.id)")
                    }
                    .accessibilityIdentifier("favourite.\(c.id)")
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            withAnimation(Motion.adaptive(Motion.snappy, reduceMotion: reduceMotion)) {
                                model.setStarred(c.id, false)
                            }
                        } label: {
                            Label("Remove", systemImage: "star.slash")
                        }
                        .disabled(!model.linkState.isConnected)
                    }
                    .contextMenu {
                        if let p = c.phones.first {
                            Button { model.call(p.n, rememberedFor: p.n) } label: { Label("Call", systemImage: "phone") }
                            Button { openMessage(p.n) } label: { Label("Message", systemImage: "message") }
                        }
                        Button(role: .destructive) {
                            model.setStarred(c.id, false)
                        } label: {
                            Label("Remove from Favourites", systemImage: "star.slash")
                        }
                        .disabled(!model.linkState.isConnected)
                    }
                }
            }
            .listStyle(.plain)
            .accessibilityIdentifier("favourites.list")
            .animation(Motion.adaptive(Motion.smooth, reduceMotion: reduceMotion), value: model.favourites.map(\.id))
            .refreshable { model.requestSync() }
            .overlay {
                if model.favourites.isEmpty {
                    EmptyStateView("No Favourites",
                                   systemImage: "star",
                                   description: Text("Tap + to add contacts you call often."))
                }
            }
            .navigationTitle("Favourites")
            .navigationDestination(for: Contact.self) { c in
                ContactDetailView(contact: c)
                    .zoomDestination(id: c.id, in: avatarNamespace)
            }
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button { adding = true } label: {
                        Image(systemName: "plus")
                            .accessibilityLabel(Text("Add"))
                    }
                    .disabled(!model.linkState.isConnected)
                    .accessibilityIdentifier("favourites.add")
                    LinkGearButton()
                }
            }
            .sheet(isPresented: $adding) {
                AddFavouriteSheet()
                    .environment(\.appModel, AppModel.shared)
                    .appTheme()
            }
            .floatingCapsules(tab: .favourites)
        }
    }

    @ViewBuilder
    private func phoneLabel(_ p: Phone) -> some View {
        if let label = p.label?.trimmingCharacters(in: .whitespaces), !label.isEmpty {
            Text(verbatim: label)
        } else {
            Text(LocalizedStringKey(p.type.capitalized))
        }
    }

    private func openMessage(_ number: String) {
        Router.shared.tab = .messages
        if let t = model.thread(for: number) { Router.shared.openThread = t } else { Router.shared.compose(to: number) }
    }
}

/// Picker sheet to star a contact from the synced address book.
private struct AddFavouriteSheet: View {
    @Environment(\.appModel) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var candidates: [Contact] {
        let base = model.data.contacts.filter { !$0.starred && !$0.phones.isEmpty }
        guard !search.isEmpty else { return base }
        return base.filter { c in
            SearchText.matches(search, names: [c.name] + c.emails, numbers: c.phones.map(\.n))
        }
    }

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        NavigationStack {
            List(candidates) { c in
                Button {
                    model.setStarred(c.id, true)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Avatar(name: c.name, photo: c.photo, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name).foregroundStyle(.primary)
                            if let p = c.phones.first {
                                Text(model.formatted(p.n))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .environment(\.layoutDirection, .leftToRight)
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search contacts"))
            .overlay {
                if candidates.isEmpty {
                    if search.isEmpty {
                        EmptyStateView("No contacts", systemImage: "person.crop.circle")
                    } else {
                        EmptyStateView(searchText: search)
                    }
                }
            }
            .navigationTitle("Add to Favourites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}
