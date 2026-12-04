import SwiftUI

struct SMSInboxView: View {
    @EnvironmentObject private var bleClient: BLEClient
    @StateObject private var store = SMSStore.shared
    @State private var showingComposer = false

    var body: some View {
        NavigationStack {
            Group {
                if store.conversations.isEmpty {
                    ContentUnavailableView {
                        Label("پیامکی نیست", systemImage: "message")
                    } description: {
                        Text(store.syncError ?? (store.isSyncing ? "در حال همگام‌سازی پیامک‌ها…" : "برای دریافت پیامک‌ها، آیفون را به گوشی اندروید وصل کنید."))
                    } actions: {
                        Button("همگام‌سازی") { store.requestHistory() }
                            .disabled(!bleClient.isConnected || store.isSyncing)
                    }
                } else {
                    List(store.conversations) { conversation in
                        NavigationLink {
                            SMSConversationView(address: conversation.address)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(conversation.address).font(.headline)
                                    Spacer()
                                    if let latest = conversation.latest {
                                        Text(latest.date, style: .relative)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                if let latest = conversation.latest {
                                    HStack(spacing: 6) {
                                        if latest.direction == .outgoing { Text("شما:").foregroundStyle(.secondary) }
                                        Text(latest.body).lineLimit(1).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("پیامک‌ها")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if store.isSyncing { ProgressView() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { store.requestHistory() } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(!bleClient.isConnected || store.isSyncing)
                    Button { showingComposer = true } label: { Image(systemName: "square.and.pencil") }
                        .disabled(!bleClient.isConnected)
                }
            }
            .sheet(isPresented: $showingComposer) {
                NavigationStack {
                    SmsComposerView()
                        .navigationTitle("پیامک جدید")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("بستن") { showingComposer = false }
                            }
                        }
                }
            }
            .onAppear { if bleClient.isConnected { store.requestHistory() } }
            .onChange(of: bleClient.isConnected) { _, connected in
                if connected { store.requestHistory() }
            }
        }
    }
}

private struct SMSConversationView: View {
    let address: String
    @EnvironmentObject private var bleClient: BLEClient
    @StateObject private var store = SMSStore.shared
    @State private var reply = ""

    private var messages: [SyncedSMS] { store.messages(for: address) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(messages) { message in
                            HStack {
                                if message.direction == .outgoing { Spacer(minLength: 40) }
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(message.body).textSelection(.enabled)
                                    HStack {
                                        Text(message.date, style: .time)
                                        if message.direction == .outgoing { Text(message.status == "failed" ? "ناموفق" : (message.status == "pending" ? "در حال ارسال" : "ارسال‌شده")) }
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                                .padding(11)
                                .background(message.direction == .outgoing ? Color.blue.opacity(0.16) : Color(.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                if message.direction == .incoming { Spacer(minLength: 40) }
                            }
                            .id(message.id)
                        }
                    }
                    .padding()
                }
                .onChange(of: messages.count) { _, _ in
                    if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            Divider()
            HStack(spacing: 10) {
                TextField("پیامک…", text: $reply, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                Button {
                    let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    bleClient.sendSMS(phoneNumber: address, message: text) { success, _ in
                        if success { DispatchQueue.main.async { reply = "" } }
                    }
                } label: {
                    Image(systemName: "paperplane.fill").font(.title2)
                }
                .disabled(!bleClient.isConnected || reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding()
        }
        .navigationTitle(address)
        .navigationBarTitleDisplayMode(.inline)
    }
}
