import Charts
import MerlinShared
import SwiftUI

/// Lesestatistik, Gegenstück zu `Statistics.vue` der Web-App.
struct StatisticsView: View {
    private enum Period: Int, CaseIterable, Identifiable {
        case month = 30, year = 365, all = 0
        var id: Int { rawValue }
        var label: String {
            switch self {
            case .month: L("stats.30Days")
            case .year:  L("stats.12Months")
            case .all:   L("stats.allTime")
            }
        }
    }

    private enum SiteSort: CaseIterable, Identifiable {
        case saved, opened, unread, time
        var id: Self { self }
        var label: String {
            switch self {
            case .saved:  L("stats.savedArticles")
            case .opened: L("stats.opened")
            case .unread: L("stats.neverRead")
            case .time:   L("stats.readingTime")
            }
        }
        func value(_ site: StatsReport.Site) -> Int {
            switch self {
            case .saved:  site.saved
            case .opened: site.opened
            case .unread: site.unread
            case .time:   site.seconds
            }
        }
    }

    private struct PlaceDraft: Identifiable {
        let id = UUID()
        var placeId: Int?
        var name: String
        var lat, lon: Double
        var radius: Int
    }

    @State private var range = Period.month
    @State private var report: StatsReport?
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var sort = SiteSort.saved
    @State private var showAllSites = false
    @State private var heatKind = 0
    @State private var recordPlaces = StatsLocator.isEnabled
    @State private var locator = StatsLocator()
    @State private var draft: PlaceDraft?
    @State private var confirmDelete: String?

    var body: some View {
        Form {
            Section {
                Picker(L("stats.timeRange"), selection: $range) {
                    ForEach(Period.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                if isLoading { ProgressView() }
                if let errorText {
                    Text(errorText).foregroundStyle(.red)
                }
            }
            if let report {
                content(report)
            }
        }
        .navigationTitle(L("stats.statistics"))
        .task(id: range) {
            await StatsService.shared.flush()
            await load()
        }
        .sheet(item: $draft) { placeSheet($0) }
        .alert(
            confirmDelete == "all" ? L("stats.deleteStatistics") : L("stats.deleteAllPlaces"),
            isPresented: .init(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
            presenting: confirmDelete
        ) { what in
            Button(L("common.delete"), role: .destructive) {
                change { try await MerlinAPI.shared.deleteStats(what) }
            }
            Button(L("common.cancel"), role: .cancel) {}
        } message: { what in
            Text(what == "all" ? L("stats.deleteAllStatisticsAndPlacesThis") : L("stats.deleteAllRecordedPlacesThisCannot"))
        }
    }

    @ViewBuilder
    private func content(_ data: StatsReport) -> some View {
        if !data.enabled {
            Section {
                Text(L("stats.recordingIsSwitchedOffNewActivity"))
                Button(L("stats.switchOn")) { change { try await MerlinAPI.shared.setStatsEnabled(true) } }
            }
        }

        Section {
            row("stats.savedArticles", "\(data.totals.saved)")
            row("stats.opened", "\(data.totals.opened)")
            row("stats.readToTheEnd", "\(data.totals.finished)")
            row("stats.measuredReadingTime", duration(data.totals.readSeconds))
            row("stats.unarchivedNow", "\(data.pile.open)")
            row("stats.readingTimeLeft", duration(data.pile.openMinutes * 60))
            row("stats.oldestUnarchivedInDays", "\(data.pile.oldestDays)")
        }

        if !data.timeline.points.isEmpty {
            Section(L("stats.overTime")) {
                chart(L("stats.savedArticles"), data.timeline.points, \.saved)
                chart(L("stats.unarchivedArticles"), data.timeline.points, \.open)
            }
        }

        websites(data.sites)
        when(data.heatmap)

        Section(L("stats.waitingTimesAndDropOff")) {
            row("stats.daysFromSavingToReadingMedian", number(data.lag.saveToReadDays))
            row("stats.daysFromSavingToArchivingMedian", number(data.lag.saveToArchiveDays))
            row("stats.ageInDaysWhenSavedMedian", number(data.lag.publishToSaveDays))
            Text(L("stats.averageReadingProgressByLength"))
                .font(.footnote)
                .foregroundStyle(.secondary)
            ForEach(data.dropoff.filter { $0.count > 0 }) { bucket in
                LabeledContent(lengthLabel(bucket.length), value: bucket.progress.formatted(.percent.precision(.fractionLength(0))))
            }
        }

        counts(L("navigationMenu.tagsHeader"), data.tags)
        counts(L("stats.authors"), data.authors)
        counts(L("stats.savedWith"), data.clients)
        places(data.places)
        privacy(data)
    }

    private func row(_ key: String.LocalizationValue, _ value: String) -> some View {
        LabeledContent(L(key), value: value)
    }

    private func duration(_ seconds: Int) -> String {
        String(format: L("stats.nHNMin"), "\(seconds / 3600)", "\(seconds % 3600 / 60)")
    }

    private func number(_ value: Double?) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "–"
    }

    private func lengthLabel(_ length: String) -> String {
        switch length {
        case "short":  L("stats.upTo3Min")
        case "medium": L("stats.4To7Min")
        case "long":   L("stats.8To15Min")
        default:       L("stats.over15Min")
        }
    }

    private func chart(_ title: String, _ points: [StatsReport.Point],
                       _ value: KeyPath<StatsReport.Point, Int>) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.footnote).foregroundStyle(.secondary)
            Chart(points) { point in
                BarMark(x: .value("", point.date), y: .value(title, point[keyPath: value]))
            }
            .chartXAxis(.hidden)
            .frame(height: 100)
            HStack {
                Text(points.first?.date ?? "")
                Spacer()
                Text(points.last?.date ?? "")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    private func websites(_ sites: [StatsReport.Site]) -> some View {
        let sorted = sites.sorted { sort.value($0) > sort.value($1) }
        return Section(L("stats.websites")) {
            if sites.isEmpty {
                Text(L("stats.nothingRecordedInThisPeriod"))
            } else {
                Picker(L("stats.website"), selection: $sort) {
                    ForEach(SiteSort.allCases) { Text($0.label).tag($0) }
                }
                ForEach(showAllSites ? sorted : Array(sorted.prefix(10))) { site in
                    VStack(alignment: .leading, spacing: 2) {
                        LabeledContent(site.domain, value: sort == .time ? duration(site.seconds) : "\(sort.value(site))")
                        Text(details(site)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if sites.count > 10 {
                    Button(showAllSites ? "−" : "+ \(sites.count - 10)") { showAllSites.toggle() }
                }
            }
        }
    }

    private func details(_ site: StatsReport.Site) -> String {
        var parts = [
            "\(L("stats.opened")): \(site.opened)",
            "\(L("stats.readToTheEnd")): \(site.finished)",
        ]
        if site.paywalled > 0 { parts.append("\(L("stats.behindPaywall")): \(site.paywalled)") }
        if site.highlights + site.comments > 0 {
            parts.append("\(L("stats.highlightsAndComments")): \(site.highlights + site.comments)")
        }
        return parts.joined(separator: " · ")
    }

    /// Wochentag × Uhrzeit, je kräftiger, desto mehr.
    private func when(_ heatmap: StatsReport.Heatmap) -> some View {
        let grid = [heatmap.save, heatmap.read, heatmap.archive][heatKind]
        let max = Swift.max(1, grid.flatMap { $0 }.max() ?? 0)
        // Kalender zählt ab Sonntag, die Statistik ab Montag.
        let weekdays = Calendar.current.shortWeekdaySymbols
        return Section(L("stats.when")) {
            Picker(L("stats.when"), selection: $heatKind) {
                Text(L("stats.savedArticles")).tag(0)
                Text(L("stats.opened")).tag(1)
                Text(L("articleList.filter.archive")).tag(2)
            }
            .pickerStyle(.segmented)
            VStack(spacing: 2) {
                ForEach(Array(grid.enumerated()), id: \.offset) { day, hours in
                    HStack(spacing: 1) {
                        Text(weekdays[(day + 1) % 7])
                            .font(.caption2)
                            .frame(width: 28, alignment: .leading)
                        ForEach(Array(hours.enumerated()), id: \.offset) { _, count in
                            Rectangle()
                                .fill(count == 0
                                      ? Color(.systemFill)
                                      : Color.blue.opacity(0.25 + 0.75 * Double(count) / Double(max)))
                                .frame(height: 14)
                        }
                    }
                }
                HStack {
                    ForEach([0, 6, 12, 18, 24], id: \.self) { hour in
                        Text("\(hour)")
                        if hour < 24 { Spacer() }
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.leading, 29)
            }
        }
    }

    @ViewBuilder
    private func counts(_ title: String, _ entries: [StatsReport.Count]) -> some View {
        if !entries.isEmpty {
            Section(title) {
                ForEach(entries.prefix(10)) { LabeledContent($0.name, value: "\($0.count)") }
            }
        }
    }

    private func places(_ places: StatsReport.Places) -> some View {
        Group {
            Section(L("stats.places")) {
                if places.list.isEmpty {
                    Text(L("stats.noPlacesRecordedInThisPeriod"))
                }
                if !places.list.isEmpty || !places.named.isEmpty {
                    StatsMap(data: mapData(places))
                        .frame(height: 320)
                        .listRowInsets(EdgeInsets())
                        .accessibilityLabel(L("stats.mapOfYourPlaces"))
                }
                ForEach(Array(places.list.enumerated()), id: \.offset) { _, spot in
                    let position = String(format: "%.5f, %.5f", spot.lat, spot.lon)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(spot.name ?? position).font(.headline)
                        Text(String(format: L("stats.savedNReadNArchivedN"), "\(spot.save)", "\(spot.read)", "\(spot.archive)"))
                            .font(.footnote)
                        if !spot.sites.isEmpty {
                            Text(spot.sites.prefix(3).map { "\($0.name) (\($0.count))" }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            if let url = URL(string: "https://www.openstreetmap.org/?mlat=\(spot.lat)&mlon=\(spot.lon)#map=18/\(spot.lat)/\(spot.lon)") {
                                Link(L("stats.showOnOpenStreetMap"), destination: url)
                            }
                            Spacer()
                            if spot.placeId == nil {
                                Button(L("stats.nameThisPlace")) {
                                    draft = PlaceDraft(placeId: nil, name: "", lat: spot.lat, lon: spot.lon, radius: 150)
                                }
                            }
                        }
                        // Sonst löst ein Tipp auf die Zeile beide Knöpfe aus.
                        .buttonStyle(.borderless)
                        .font(.footnote)
                    }
                }
            }
            if !places.named.isEmpty {
                Section(L("stats.yourPlaces")) {
                    ForEach(places.named) { place in
                        Button {
                            draft = PlaceDraft(placeId: place.id, name: place.name, lat: place.lat,
                                               lon: place.lon, radius: place.radius)
                        } label: {
                            LabeledContent(place.name, value: "\(place.radius) m")
                        }
                        .swipeActions {
                            Button(L("common.delete"), role: .destructive) {
                                change { try await MerlinAPI.shared.deleteStatsPlace(place.id) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func mapData(_ places: StatsReport.Places) -> StatsMapData {
        StatsMapData(
            spots: places.list.map { spot in
                let counts = String(format: L("stats.savedNReadNArchivedN"), "\(spot.save)", "\(spot.read)", "\(spot.archive)")
                return StatsMapData.Spot(
                    lat: spot.lat, lon: spot.lon, total: spot.save + spot.read + spot.archive,
                    title: spot.name ?? String(format: "%.5f, %.5f", spot.lat, spot.lon),
                    detail: ([counts] + spot.sites.prefix(3).map(\.name)).joined(separator: " · "))
            },
            named: places.named.map { .init(lat: $0.lat, lon: $0.lon, radius: $0.radius, name: $0.name) })
    }

    private func privacy(_ data: StatsReport) -> some View {
        Section {
            Toggle(L("stats.recordStatistics"), isOn: .init(
                get: { data.enabled },
                set: { value in change { try await MerlinAPI.shared.setStatsEnabled(value) } }
            ))
            Toggle(L("stats.recordPlacesOnThisDevice"), isOn: .init(
                get: { recordPlaces },
                set: { setRecordPlaces($0) }
            ))
            if data.places.hasLocations {
                Button(L("stats.deleteAllPlaces"), role: .destructive) { confirmDelete = "locations" }
            }
            Button(L("stats.deleteStatistics"), role: .destructive) { confirmDelete = "all" }
        } header: {
            Text(L("stats.recordingAndPrivacy"))
        } footer: {
            Text(L("stats.statisticsAreStoredOnlyOnYour"))
        }
    }

    private func placeSheet(_ initial: PlaceDraft) -> some View {
        PlaceForm(name: initial.name, radius: initial.radius) { name, radius in
            change {
                try await MerlinAPI.shared.saveStatsPlace(id: initial.placeId, name: name, lat: initial.lat,
                                                          lon: initial.lon, radius: radius)
            }
        }
    }

    private struct PlaceForm: View {
        @State var name: String
        @State var radius: Int
        let onSave: (String, Int) -> Void
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            NavigationStack {
                Form {
                    TextField(L("stats.placeName"), text: $name)
                    LabeledContent(L("stats.radiusInMetres")) {
                        TextField(L("stats.radiusInMetres"), value: $radius, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
                .navigationTitle(L("stats.nameThisPlace"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("common.cancel")) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("common.save")) {
                            onSave(name.trimmingCharacters(in: .whitespaces), min(max(radius, 20), 50_000))
                            dismiss()
                        }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func setRecordPlaces(_ enabled: Bool) {
        Task {
            if enabled, !(await locator.requestAuthorization()) {
                errorText = L("stats.locationDenied")
                return
            }
            StatsLocator.isEnabled = enabled
            recordPlaces = enabled
        }
    }

    private func load() async {
        isLoading = true
        errorText = nil
        do {
            let from = range == .all ? nil : Int(Date().timeIntervalSince1970) - range.rawValue * 86_400
            report = try await MerlinAPI.shared.getStats(from: from)
        } catch {
            if !Task.isCancelled { errorText = L("stats.couldNotLoadTheStatistics") }
        }
        isLoading = false
    }

    private func change(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await action()
                await load()
            } catch {
                errorText = L("stats.thatDidNotWork")
            }
        }
    }
}
