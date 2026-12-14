import SwiftUI

struct Settings: View {
  @EnvironmentObject var deck: Deck
  @State var form = Source()
  @State var address = ""
  @State var code = ""
  @State var diagnostic = ""
  @EnvironmentObject var routes: Routes
  var body: some View {
    Form {
      Section("StreamEast Premium") {
        PremiumButton(settings: true)
        PremiumButton(settings: true, playlist: true)
      }
      Section("Sources") {
        Toggle("Find public sports automatically", isOn: $deck.autoFind)
          .onChange(of: deck.autoFind) { _, _ in Task { await deck.refresh() } }
        Toggle("Synthetic demo", isOn: $deck.profile.demo).onChange(of: deck.profile.demo) {
          _, _ in Task { await deck.refresh() }
        }
        Toggle("Hide spoilers", isOn: $deck.profile.spoilers)
        if deck.autoFind {
          Text(deck.webStatus.isEmpty ? "Checking StreamEast games…" : deck.webStatus)
            .font(.caption).foregroundStyle(Color.sea)
        }
        Button("Refresh guide") {
          Task { await deck.updateMatches() }
          Task { await deck.refresh() }
        }
        if deck.busy { ProgressView() }
        if !deck.discoveryState.isEmpty { Text(deck.discoveryState) }
      }
      Section("Community directories") {
        CommunityButton()
        Button("Open a video page") { routes.open(.browser("")) }
      }
      Section("Windows companion") {
        TextField("Hub address including port", text: $address).keyboardType(.URL)
        SecureField("One-use code", text: $code).keyboardType(.numberPad)
        Button("Pair") {
          Task {
            await deck.pairPhone(address.clean, code.clean)
            code = ""
          }
        }
        if let hub = deck.hub {
          Link("Manage sources on the companion", destination: hub.root)
          Button("Unpair") {
            try? Vault.put("hub", Data())
            deck.hub = nil
            Task { await deck.refresh() }
          }
        }
      }
      Section("Direct sources") {
        Picker("Type", selection: $form.kind) {
          ForEach(["M3U", "Xtream", "Stream"], id: \.self) { Text($0) }
        }
        TextField("Name", text: $form.name)
        SecureField("HTTPS address", text: $form.url).keyboardType(.URL)
        if form.kind == "Xtream" {
          TextField("Username", text: $form.user)
          SecureField("Password", text: $form.password)
        }
        SecureField("Optional XMLTV URL", text: $form.guide).keyboardType(.URL)
        Stepper("Connections • \(form.limit)", value: $form.limit, in: 1...8)
        Button("Save and refresh") {
          let items = deck.sources.filter { $0.id != form.id } + [form]
          form = Source()
          Task { await deck.updateSources(items) }
        }.disabled(
          mediaURL(form.url) == nil || form.name.clean.isEmpty
            || (form.kind == "Xtream" && (form.user.isEmpty || form.password.isEmpty)))
        ForEach(deck.sources) { src in
          Button(src.name) { form = src }
          Button(src.enabled ? "Disable" : "Enable") {
            var s = src
            s.enabled.toggle()
            Task { await deck.updateSources(deck.sources.filter { $0.id != src.id } + [s]) }
          }
          Button("Remove " + src.name) {
            Task { await deck.updateSources(deck.sources.filter { $0.id != src.id }) }
          }
        }
      }
      Section("Favorite teams and channels") {
        ForEach(deck.profile.favorites, id: \.self) { name in
          Button("★ " + name + " • Remove") { deck.toggleFavorite(name) }
        }
      }
      Section("Recovery patience") {
        Button("Sustained • \(Int(deck.profile.patience.sustained)) seconds") {
          let next = deck.profile.patience.sustained + 2
          deck.profile.patience.sustained = next > 30 ? 12 : next
        }
        Button("Incidents • \(deck.profile.patience.incidents) in 120s") {
          let n = deck.profile.patience.incidents
          deck.profile.patience.incidents = n == 6 ? 3 : n + 1
        }
        Button("Total • \(Int(deck.profile.patience.total)) seconds") {
          let n = deck.profile.patience.total
          deck.profile.patience.total = n == 30 ? 12 : n + 2
        }
        Button("Patient defaults") { deck.profile.patience = Patience() }
      }
      Section("Diagnostics") {
        Text(
          "\(UIDevice.current.model) • iOS \(UIDevice.current.systemVersion) • SportsDeck 0.1.0")
        Text("\(deck.tiles.count) streams • \(deck.pressure ? "Reducing load":"Normal")")
        ForEach(deck.history.indices, id: \.self) { index in Text(deck.history[index]) }
        if let hub = deck.hub {
          Button("Send redacted diagnostics") {
            Task {
              do {
                try await hub.send(
                  "diagnostics", ["events": deck.history.joined(separator: "\n")])
                diagnostic = "Sent"
              } catch { diagnostic = "Unavailable" }
            }
          }
          Text(diagnostic)
        }
      }
    }.buttonStyle(.automatic).textFieldStyle(.automatic)
      .textInputAutocapitalization(.never).autocorrectionDisabled()
      .scrollContentBackground(.hidden)
  }
}

// Keep the iPhone independently revocable in the existing companion's device list.
extension Deck {
  func pairPhone(_ address: String, _ code: String) async {
    guard let base = mediaURL(address) else {
      notice = "Check companion address"
      return
    }
    do {
      var client = Hub(root: base, token: "")
      let reply: [String: String] = try await client.call("pair", ["code": code, "name": "iPhone"])
      guard let token = reply["token"] else { throw SourceError.invalid }
      client.token = token
      try Vault.put("hub", JSONEncoder().encode(client))
      hub = client
      revision = -1
      await refresh()
    } catch { notice = "Pairing failed • request a new code" }
  }
}
