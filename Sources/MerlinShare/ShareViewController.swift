import CoreLocation
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import MerlinShared

class ShareViewController: UIViewController {

    // MARK: – Keychain credential store
    // Same store as CredentialsStore in the main app (MerlinShared): the
    // shared app group first, then the app's old Keychain group. The old
    // fixed group alone was not readable here once xtool signed the extension
    // with its own keychain-access-groups (see KeychainAccessGroups).

    private let keychain = SharedKeychain.current
    private typealias Account = SharedKeychain.Account

    private func keychainRead(_ account: Account) -> String? {
        keychain.read(account)
    }

    private func keychainWrite(_ value: String, for account: Account) {
        keychain.write(value, for: account)
    }

    private var storedURL: String {
        get { keychainRead(.nextcloudUrl) ?? "" }
        set {
            keychainWrite(
                newValue
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "/$", with: "", options: .regularExpression),
                for: .nextcloudUrl
            )
        }
    }
    private var storedUsername: String {
        get { keychainRead(.username) ?? "" }
        set { keychainWrite(newValue.trimmingCharacters(in: .whitespacesAndNewlines), for: .username) }
    }
    private var storedPassword: String {
        get { keychainRead(.appPassword) ?? "" }
        set { keychainWrite(newValue.trimmingCharacters(in: .whitespacesAndNewlines), for: .appPassword) }
    }

    private var isConfigured: Bool {
        !storedURL.isEmpty && !storedUsername.isEmpty && !storedPassword.isEmpty
    }

    /// Muss dieselbe Logik wie CredentialsStore.BackendKind der Hauptapp
    /// spiegeln (gleicher Keychain-Wert, gleicher Default) - siehe dortigen
    /// Kommentar zur Nextcloud-vs-merlin-server-Unterscheidung.
    private var apiPrefix: String {
        keychainRead(.backendKind) == "standalone" ? "/api" : "/index.php/apps/merlin/api"
    }

    // MARK: – Shared UI

    private let containerView: UIView = {
        let v = UIView()
        v.backgroundColor = .systemBackground
        v.layer.cornerRadius = 16
        v.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }()

    /// Loaded as a plain PNG from SwiftPM's resource bundle, like the main
    /// app's logo: SwiftPM builds (xtool) don't compile the asset catalog, so
    /// `UIImage(named:)` finds nothing there.
    private static var logo: UIImage? {
        guard let url = Bundle.module.url(forResource: "merlin-logo", withExtension: "png") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    private let iconView: UIImageView = {
        let iv = UIImageView(image: ShareViewController.logo)
        iv.contentMode = .scaleAspectFit
        iv.translatesAutoresizingMaskIntoConstraints = false
        return iv
    }()

    private let titleLabel: UILabel = {
        let l = UILabel()
        l.text = "Merlin"
        l.font = .systemFont(ofSize: 17, weight: .semibold)
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }()

    private let subtitleLabel: UILabel = {
        let l = UILabel()
        l.font = .systemFont(ofSize: 14)
        l.textColor = .secondaryLabel
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }()

    // MARK: – Saving UI

    private let activityIndicator: UIActivityIndicatorView = {
        let ai = UIActivityIndicatorView(style: .medium)
        ai.translatesAutoresizingMaskIntoConstraints = false
        return ai
    }()

    private let statusLabel: UILabel = {
        let l = UILabel()
        l.font = .systemFont(ofSize: 13)
        l.textColor = .secondaryLabel
        l.textAlignment = .center
        l.numberOfLines = 0
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }()

    /// Upload progress of shared files (hidden while saving a link).
    private let progressView: UIProgressView = {
        let p = UIProgressView(progressViewStyle: .default)
        p.translatesAutoresizingMaskIntoConstraints = false
        p.isHidden = true
        return p
    }()

    // MARK: – Staging UI (confirm URL + optional tags before saving)

    private let urlPreviewLabel: UILabel = {
        let l = UILabel()
        l.font = .systemFont(ofSize: 13)
        l.textColor = .secondaryLabel
        l.numberOfLines = 2
        l.lineBreakMode = .byTruncatingMiddle
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }()

    // Vertical scroll view that holds the existing tags as an indented tree
    // (sub-tags below their parent tag)
    private let tagChipsScrollView: UIScrollView = {
        let sv = UIScrollView()
        sv.showsHorizontalScrollIndicator = false
        sv.alwaysBounceVertical = false
        sv.translatesAutoresizingMaskIntoConstraints = false
        return sv
    }()
    private let tagChipsStack: UIStackView = {
        let s = UIStackView()
        s.axis = .vertical
        s.spacing = 2
        s.alignment = .fill
        s.translatesAutoresizingMaskIntoConstraints = false
        return s
    }()
    private static let tagRowHeight: CGFloat = 36
    /// Visible rows before the tag list scrolls.
    private static let maxVisibleTagRows = 5
    private lazy var tagListHeightConstraint =
        tagChipsScrollView.heightAnchor.constraint(equalToConstant: Self.tagRowHeight)
    private let tagsLoadingLabel: UILabel = {
        let l = UILabel()
        l.text = L("share.staging.loadingTags")
        l.font = .systemFont(ofSize: 13)
        l.textColor = .secondaryLabel
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }()

    private let tagsField: UITextField = {
        let f = UITextField()
        f.placeholder = L("share.staging.newTagPlaceholder")
        f.borderStyle = .roundedRect
        f.font = .systemFont(ofSize: 15)
        f.autocorrectionType = .no
        f.autocapitalizationType = .none
        f.returnKeyType = .done
        f.heightAnchor.constraint(equalToConstant: 44).isActive = true
        f.translatesAutoresizingMaskIntoConstraints = false
        return f
    }()

    private let confirmSaveButton: UIButton = {
        var config = UIButton.Configuration.filled()
        config.title = L("share.staging.saveButton")
        config.cornerStyle = .medium
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attrs in
            var a = attrs; a.font = UIFont.systemFont(ofSize: 18, weight: .semibold); return a
        }
        let btn = UIButton(configuration: config)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.heightAnchor.constraint(equalToConstant: 56).isActive = true
        return btn
    }()

    private lazy var stagingStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [
            urlPreviewLabel,
            compressionRow,
            tagChipsScrollView,
            tagsField,
            reminderRow,
        ])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    // MARK: – Reminder (staging mode for links)

    /// "Remind me: …" with a menu; hidden until the server is known to
    /// support reminders.
    private lazy var reminderButton: UIButton = {
        var config = UIButton.Configuration.gray()
        config.image = UIImage(systemName: "bell")
        config.imagePadding = 8
        let btn = UIButton(configuration: config)
        btn.showsMenuAsPrimaryAction = true
        btn.heightAnchor.constraint(equalToConstant: 40).isActive = true
        return btn
    }()
    private lazy var reminderPicker: UIDatePicker = {
        let picker = UIDatePicker()
        picker.datePickerMode = .dateAndTime
        picker.preferredDatePickerStyle = .compact
        picker.contentHorizontalAlignment = .leading
        picker.isHidden = true
        picker.addTarget(self, action: #selector(reminderPickerChanged), for: .valueChanged)
        return picker
    }()
    private let reminderHintLabel: UILabel = {
        let l = UILabel()
        l.text = L("reminders.syncHint")
        l.font = .systemFont(ofSize: 12)
        l.textColor = .systemRed
        l.numberOfLines = 0
        l.isHidden = true
        return l
    }()
    private lazy var reminderRow: UIStackView = {
        let row = UIStackView(arrangedSubviews: [reminderButton, reminderPicker, reminderHintLabel])
        row.axis = .vertical
        row.spacing = 6
        row.isHidden = true
        return row
    }()
    private var reminderTimes = ReminderTimes()
    /// `nil` = off.
    private var reminderDate: Date?
    private var reminderKind: QuickReminder?

    /// Older servers know no reminders: their settings lack the times.
    @MainActor
    private func loadReminderRow() async {
        guard let url = URL(string: "\(storedURL)\(apiPrefix)/settings") else { return }
        guard let (data, _) = try? await URLSession.shared.data(for: authorizedRequest(url)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        let strings = json.compactMapValues { $0 as? String }
        guard strings["reminderEveningTime"] != nil, !pendingURL.isEmpty else { return }
        reminderTimes = ReminderTimes(settings: strings)
        updateReminderRow()
        reminderRow.isHidden = false
        resizeStagingSheet()
    }

    private func updateReminderRow() {
        let value: String
        if let kind = reminderKind {
            value = L(String.LocalizationValue(kind.localizationKey))
        } else {
            value = reminderDate == nil ? L("reminders.quick.off") : L("reminders.quick.custom")
        }
        reminderButton.configuration?.title = "\(L("reminders.quick.label")): \(value)"

        var actions = [UIAction(title: L("reminders.quick.off")) { [weak self] _ in
            self?.selectReminder(nil, date: nil)
        }]
        for choice in QuickReminder.choices(reminderTimes) {
            let time = choice.date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
            actions.append(UIAction(title: L(String.LocalizationValue(choice.kind.localizationKey)), subtitle: time) { [weak self] _ in
                self?.selectReminder(choice.kind, date: choice.date)
            })
        }
        actions.append(UIAction(title: L("reminders.quick.custom")) { [weak self] _ in
            guard let self else { return }
            self.selectReminder(nil, date: self.reminderDate ?? Date().addingTimeInterval(86_400))
        })
        reminderButton.menu = UIMenu(children: actions)

        reminderPicker.isHidden = reminderDate == nil
        if let date = reminderDate {
            reminderPicker.minimumDate = Date()
            reminderPicker.date = date
        }
        reminderHintLabel.isHidden = reminderDate.map {
            $0.timeIntervalSinceNow >= ReminderNotification.syncHintInterval
        } ?? true
    }

    private func selectReminder(_ kind: QuickReminder?, date: Date?) {
        reminderKind = kind
        reminderDate = date
        updateReminderRow()
        resizeStagingSheet()
    }

    @objc private func reminderPickerChanged() {
        selectReminder(nil, date: reminderPicker.date)
    }

    private func resizeStagingSheet() {
        guard !stagingStack.isHidden else { return }
        containerHeightConstraint?.constant = stagingHeight
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }

    private func authorizedRequest(_ url: URL, method: String = "GET") -> URLRequest {
        let token = Data("\(storedUsername):\(storedPassword)".utf8).base64EncodedString()
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = method
        request.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    /// Stores the reminder for the saved article on the server and schedules
    /// the notification here, so it rings even if the app is not opened.
    /// Returns an error message; the article stays saved either way.
    @MainActor
    private func createReminder(savedArticle data: Data, fallbackTitle: String, date: Date) async -> String? {
        struct Saved: Decodable { let id: Int; let title: String? }
        guard let article = try? JSONDecoder().decode(Saved.self, from: data),
              let url = URL(string: "\(storedURL)\(apiPrefix)/articles/\(article.id)/reminder")
        else { return L("reminders.share.failed") }

        var request = authorizedRequest(url, method: "PUT")
        request.httpBody = try? JSONSerialization.data(
            withJSONObject: ["remindAt": Int(date.timeIntervalSince1970)])
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode)
        else { return L("reminders.share.failed") }

        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        if await center.notificationSettings().authorizationStatus == .denied {
            return L("reminders.error.permissionDenied")
        }
        let title = article.title.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackTitle
        // A failure here is not fatal: the app schedules it on its next sync.
        try? await center.add(ReminderNotification.request(
            articleId: article.id, title: title, body: L("reminders.notification.body"), date: date))
        return nil
    }

    // Available tags fetched from server; selected ones tracked separately
    private struct ShareTag { let id: Int; let name: String; let parentId: Int? }
    private var availableTags: [ShareTag] = []
    private var selectedTagIds: Set<Int> = []
    private var tagButtons: [Int: UIButton] = [:]

    // MARK: – Image compression (staging mode for shared photos)

    /// Strong / light / none, each with a preview crop and the resulting size.
    private lazy var compressionTiles: [CompressionTile] = ImageCompression.allCases.map { level in
        let title: String
        switch level {
        case .strong:   title = L("share.files.compression.strong")
        case .light:    title = L("share.files.compression.light")
        case .original: title = L("share.files.compression.original")
        }
        let tile = CompressionTile(level: level, title: title)
        tile.addTarget(self, action: #selector(compressionTileTapped(_:)), for: .touchUpInside)
        return tile
    }
    private lazy var compressionRow: UIStackView = {
        let row = UIStackView(arrangedSubviews: compressionTiles)
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.spacing = 8
        row.isHidden = true
        row.translatesAutoresizingMaskIntoConstraints = false
        return row
    }()
    private static let compressionDefaultsKey = "shareImageCompression"
    /// Last choice, light compression the first time.
    private var selectedCompression: ImageCompression =
        ImageCompression(rawValue: UserDefaults.standard.string(forKey: ShareViewController.compressionDefaultsKey) ?? "") ?? .light
    /// One task per level, run one after another (memory) with the selected
    /// level first. Upload waits for the selected one.
    private var compressionTasks: [ImageCompression: Task<CompressionOption, Never>] = [:]
    private var compressionOptions: [ImageCompression: CompressionOption] = [:]
    /// Text recognised in the shared photos (index in `pendingFiles` → text),
    /// sent along with the upload. Runs while the user picks tags.
    private var textRecognitionTask: Task<[Int: String], Never>?

    private var pendingURL: String = ""
    /// Files from the share payload (photos, videos, PDFs …) when it carries no web link.
    /// They go into the Nextcloud folder "Merlin Dateien" (see FileUploader).
    private var pendingFiles: [SharedFile] = []
    private var isDone = false

    // MARK: – Settings UI

    private lazy var settingsStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [
            makeField(urlField,      placeholder: L("share.settings.urlPlaceholder"), keyboard: .URL),
            makeField(usernameField, placeholder: L("share.settings.usernamePlaceholder")),
            makeField(passwordField, placeholder: L("share.settings.passwordPlaceholder"), secure: true),
        ])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private let urlField      = UITextField()
    private let usernameField = UITextField()
    private let passwordField = UITextField()

    private let saveButton: UIButton = {
        var config = UIButton.Configuration.filled()
        config.title = L("share.settings.saveButton")
        config.cornerStyle = .medium
        let btn = UIButton(configuration: config)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.heightAnchor.constraint(equalToConstant: 56).isActive = true
        return btn
    }()

    // MARK: – Footer (save button, always visible)

    /// Holds the save button of the staging or settings screen below the
    /// scrolling content, so it stays visible when the content scrolls
    /// (landscape, keyboard). Collapsed to zero height in the other modes.
    private let footerView: UIView = {
        let v = UIView()
        v.clipsToBounds = true
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }()
    /// Gap above the button plus its height.
    private static let footerHeight: CGFloat = 10 + 56
    /// Space below the button (plus the home indicator's safe area).
    private static let footerBottomPadding: CGFloat = 12
    /// What the footer takes off the old all-in-one layout heights: button,
    /// the stack spacing above it and the space below it.
    private static let footerReservedHeight: CGFloat = 106
    private var footerButton: UIButton?
    private var isKeyboardVisible = false
    private lazy var footerHeightConstraint = footerView.heightAnchor.constraint(equalToConstant: 0)
    private lazy var footerBottomConstraint = footerView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor)
    private var fitContentConstraint: NSLayoutConstraint?

    /// Shows `button` in the footer, or collapses the footer for `nil`.
    private func setFooter(_ button: UIButton?) {
        footerButton = button
        confirmSaveButton.isHidden = button !== confirmSaveButton
        saveButton.isHidden = button !== saveButton
        updateFooterLayout()
    }

    private func updateFooterLayout() {
        let hasFooter = footerButton != nil
        let height = hasFooter ? Self.footerHeight : 0
        let bottom = hasFooter
            ? Self.footerBottomPadding + (isKeyboardVisible ? 0 : view.safeAreaInsets.bottom)
            : 0
        footerHeightConstraint.constant = height
        footerBottomConstraint.constant = -bottom
        fitContentConstraint?.constant = height + bottom
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        updateFooterLayout()
    }

    /// Height of the sheet's content for the current mode. The sheet takes
    /// this height when it fits; otherwise (landscape, keyboard, small
    /// screens) it stops below the status bar and the content scrolls.
    private var containerHeightConstraint: NSLayoutConstraint?
    private var containerBottomConstraint: NSLayoutConstraint?

    /// Widest the sheet gets; in landscape it is centred at this width
    /// instead of stretching across the whole screen.
    private static let maxSheetWidth: CGFloat = 540

    /// Scrolls the sheet's content when it is taller than the space left.
    private let contentScrollView: UIScrollView = {
        let sv = UIScrollView()
        sv.alwaysBounceVertical = false
        sv.showsHorizontalScrollIndicator = false
        sv.keyboardDismissMode = .interactive
        sv.contentInsetAdjustmentBehavior = .never
        sv.translatesAutoresizingMaskIntoConstraints = false
        return sv
    }()
    private let contentView: UIView = {
        let v = UIView()
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }()

    // MARK: – Lifecycle

    /// The system shows a share extension as a page sheet by default: a
    /// white card of its own slides up behind our view, and our dimming
    /// covered it instead of the host app. Over full screen there is no such
    /// card; the host app stays visible and only our dimming and sheet sit
    /// on top. The system reads this before it presents the extension.
    override init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
        configurePresentation()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configurePresentation()
    }

    /// Fades in instead of sliding up: the dimming fades with the view, and
    /// the sheet slides up on its own (see viewWillAppear).
    private func configurePresentation() {
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    private var didAnimateIn = false
    private static let dimmingOverhang: CGFloat = 2000

    /// The system wraps the extension's view in a white, rounded card (its
    /// own views, which the presentation style above doesn't remove). That
    /// card showed up as a white area behind the dimming. Makes every
    /// superview see-through and unclipped, so only our dimming and the
    /// sheet remain visible over the host app.
    private func makeSystemCardTransparent() {
        var sv = view.superview
        while let s = sv {
            s.backgroundColor = .clear
            s.clipsToBounds = false
            s.layer.masksToBounds = false
            s.layer.shadowOpacity = 0
            s.layer.cornerRadius = 0
            sv = s.superview
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        makeSystemCardTransparent()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        makeSystemCardTransparent()
    }

    /// Dims the host app behind the sheet. It reaches far beyond the view on
    /// every side, because the system card around the view is inset from the
    /// top and rounded (see makeSystemCardTransparent).
    private let dimmingView: UIView = {
        let v = UIView()
        v.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        v.isUserInteractionEnabled = false
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        if isConfigured {
            // Ab dem Öffnen messen, damit GPS beim Speichern fertig ist (nur wenn Orte an sind).
            locationTask = Task { await StatsLocator().current() }
            showExtractingMode()
            extractContent()
        } else {
            showSettingsMode()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        makeSystemCardTransparent()
        if !didAnimateIn {
            didAnimateIn = true
            slideSheetIn()
        }
        NotificationCenter.default.addObserver(self,
            selector: #selector(keyboardWillShow(_:)),
            name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(self,
            selector: #selector(keyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    /// Moves the sheet up from below the screen edge while the view fades in.
    private func slideSheetIn() {
        view.layoutIfNeeded()
        containerView.transform = CGAffineTransform(
            translationX: 0, y: containerView.bounds.height + view.safeAreaInsets.bottom)
        UIView.animate(withDuration: 0.35, delay: 0,
                       usingSpringWithDamping: 1, initialSpringVelocity: 0,
                       options: [.curveEaseOut, .allowUserInteraction]) {
            self.containerView.transform = .identity
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func keyboardWillShow(_ notification: Notification) {
        guard let info = notification.userInfo,
              let keyboardFrame = info[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let duration = info[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double
        else { return }

        let keyboardHeight = keyboardFrame.height
        containerBottomConstraint?.constant = -keyboardHeight
        isKeyboardVisible = true
        updateFooterLayout()
        UIView.animate(withDuration: duration) { self.view.layoutIfNeeded() }
        scrollFirstResponderIntoView()
    }

    /// Keeps the focused text field visible when the sheet got too short for
    /// its content (landscape with keyboard).
    private func scrollFirstResponderIntoView() {
        guard let field = [urlField, usernameField, passwordField, tagsField].first(where: \.isFirstResponder)
        else { return }
        let rect = field.convert(field.bounds, to: contentScrollView).insetBy(dx: 0, dy: -12)
        contentScrollView.scrollRectToVisible(rect, animated: true)
    }

    @objc private func keyboardWillHide(_ notification: Notification) {
        guard let duration = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double
        else { return }

        containerBottomConstraint?.constant = 0
        isKeyboardVisible = false
        updateFooterLayout()
        UIView.animate(withDuration: duration) { self.view.layoutIfNeeded() }
    }

    // MARK: – Layout

    private func setupUI() {
        view.backgroundColor = .clear
        view.addSubview(dimmingView)
        NSLayoutConstraint.activate([
            dimmingView.topAnchor.constraint(equalTo: view.topAnchor, constant: -Self.dimmingOverhang),
            dimmingView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: Self.dimmingOverhang),
            dimmingView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: -Self.dimmingOverhang),
            dimmingView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: Self.dimmingOverhang),
        ])

        view.addSubview(containerView)
        containerView.addSubview(contentScrollView)
        contentScrollView.addSubview(contentView)
        contentView.addSubview(iconView)
        contentView.addSubview(titleLabel)
        contentView.addSubview(subtitleLabel)

        // Saving-mode views
        contentView.addSubview(activityIndicator)
        contentView.addSubview(statusLabel)
        contentView.addSubview(progressView)

        // Staging-mode views
        contentView.addSubview(stagingStack)

        // Settings-mode views
        contentView.addSubview(settingsStack)

        // Save buttons, pinned below the scrolling content
        containerView.addSubview(footerView)
        footerView.addSubview(confirmSaveButton)
        footerView.addSubview(saveButton)
        for button in [confirmSaveButton, saveButton] {
            NSLayoutConstraint.activate([
                button.leadingAnchor.constraint(equalTo: footerView.leadingAnchor, constant: 20),
                button.trailingAnchor.constraint(equalTo: footerView.trailingAnchor, constant: -20),
                button.bottomAnchor.constraint(equalTo: footerView.bottomAnchor),
            ])
        }

        let heightC = contentView.heightAnchor.constraint(equalToConstant: 220)
        let bottomC = containerView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        containerHeightConstraint = heightC
        containerBottomConstraint = bottomC

        // Full width in portrait; centred and at most maxSheetWidth wide in
        // landscape, inside the safe area (notch / Dynamic Island).
        let fullWidth = containerView.widthAnchor.constraint(equalTo: view.widthAnchor)
        fullWidth.priority = .defaultHigh
        // As tall as the content, unless that would reach under the status bar.
        // (plus the footer, see updateFooterLayout)
        let fitContent = containerView.heightAnchor.constraint(equalTo: contentView.heightAnchor)
        fitContent.priority = .defaultHigh
        fitContentConstraint = fitContent

        NSLayoutConstraint.activate([
            containerView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            containerView.widthAnchor.constraint(lessThanOrEqualToConstant: Self.maxSheetWidth),
            containerView.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor),
            containerView.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor),
            fullWidth,
            bottomC,
            containerView.topAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            fitContent,

            contentScrollView.topAnchor.constraint(equalTo: containerView.topAnchor),
            contentScrollView.bottomAnchor.constraint(equalTo: footerView.topAnchor),
            footerView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            footerView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            footerHeightConstraint,
            footerBottomConstraint,
            contentScrollView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            contentScrollView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),

            contentView.topAnchor.constraint(equalTo: contentScrollView.contentLayoutGuide.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: contentScrollView.contentLayoutGuide.bottomAnchor),
            contentView.leadingAnchor.constraint(equalTo: contentScrollView.contentLayoutGuide.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: contentScrollView.contentLayoutGuide.trailingAnchor),
            contentView.widthAnchor.constraint(equalTo: contentScrollView.frameLayoutGuide.widthAnchor),
            heightC,

            iconView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            iconView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            iconView.widthAnchor.constraint(equalToConstant: 40),
            iconView.heightAnchor.constraint(equalToConstant: 40),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            titleLabel.topAnchor.constraint(equalTo: iconView.topAnchor),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),

            // Saving mode
            activityIndicator.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            activityIndicator.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 28),

            statusLabel.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            statusLabel.topAnchor.constraint(equalTo: activityIndicator.bottomAnchor, constant: 12),
            statusLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),

            progressView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 12),
            progressView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            progressView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),

            // Settings mode
            settingsStack.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 20),
            settingsStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            settingsStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),

            // Staging mode
            stagingStack.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 20),
            stagingStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            stagingStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),

        ])

        // Wire up tag chips scroll view
        tagChipsScrollView.addSubview(tagChipsStack)
        NSLayoutConstraint.activate([
            tagChipsStack.leadingAnchor.constraint(equalTo: tagChipsScrollView.contentLayoutGuide.leadingAnchor),
            tagChipsStack.trailingAnchor.constraint(equalTo: tagChipsScrollView.contentLayoutGuide.trailingAnchor),
            tagChipsStack.topAnchor.constraint(equalTo: tagChipsScrollView.contentLayoutGuide.topAnchor),
            tagChipsStack.bottomAnchor.constraint(equalTo: tagChipsScrollView.contentLayoutGuide.bottomAnchor),
            tagChipsStack.widthAnchor.constraint(equalTo: tagChipsScrollView.frameLayoutGuide.widthAnchor),
            tagListHeightConstraint,
        ])

        // Show loading placeholder until tags arrive
        tagChipsStack.addArrangedSubview(tagsLoadingLabel)

        saveButton.addTarget(self, action: #selector(saveCredentials), for: .touchUpInside)
        // Logo lange drücken: zeigt, welche Keychain-Gruppen die Extension
        // lesen kann (Fehlersuche, wenn sie den Login der App nicht findet).
        iconView.isUserInteractionEnabled = true
        iconView.addGestureRecognizer(
            UILongPressGestureRecognizer(target: self, action: #selector(showKeychainDiagnostics(_:)))
        )
        confirmSaveButton.addTarget(self, action: #selector(confirmSave), for: .touchUpInside)
        tagsField.delegate = self

        let tap = UITapGestureRecognizer(target: self, action: #selector(backgroundTapped))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)

        // Pre-fill if values exist
        urlField.text      = storedURL
        usernameField.text = storedUsername
        passwordField.text = storedPassword
    }

    private func makeField(_ field: UITextField,
                           placeholder: String,
                           keyboard: UIKeyboardType = .default,
                           secure: Bool = false) -> UITextField {
        field.placeholder         = placeholder
        field.borderStyle         = .roundedRect
        field.keyboardType        = keyboard
        field.isSecureTextEntry   = secure
        field.autocorrectionType  = .no
        field.autocapitalizationType = .none
        field.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return field
    }

    // MARK: – Mode switching

    /// Spinner shown while we extract the URL from the share payload.
    private func showExtractingMode() {
        subtitleLabel.text = L("share.extracting.subtitle")
        stagingStack.isHidden  = true
        settingsStack.isHidden = true
        activityIndicator.isHidden = false
        statusLabel.isHidden   = false
        statusLabel.text       = ""
        activityIndicator.startAnimating()
        setFooter(nil)
        containerHeightConstraint?.constant = 220
    }

    /// Shown after URL extraction: let the user add tags before saving.
    private func showStagingMode(url: String) {
        pendingURL = url
        subtitleLabel.text    = L("share.staging.subtitle")
        let display = url.count > 60 ? String(url.prefix(57)) + "…" : url
        urlPreviewLabel.text  = display
        tagsField.text        = ""
        selectedTagIds        = []
        compressionRow.isHidden = true
        stagingStack.isHidden  = false
        settingsStack.isHidden = true
        activityIndicator.stopAnimating()
        activityIndicator.isHidden = true
        statusLabel.isHidden   = true
        setFooter(confirmSaveButton)
        containerHeightConstraint?.constant = stagingHeight

        reminderRow.isHidden = true
        reminderKind = nil
        reminderDate = nil

        // Load existing tags in the background and populate the chips row
        Task { await loadTagChips() }
        Task { await loadReminderRow() }
    }

    /// Staging for shared files: name or count plus total size, then the same tag tree.
    private func showStagingMode(files: [SharedFile]) {
        pendingFiles = files
        pendingURL = ""
        subtitleLabel.text = L("share.files.subtitle")
        let hasPhotos = files.contains(where: ImageCompressor.isCompressible)
        compressionRow.isHidden = !hasPhotos
        reminderRow.isHidden = true
        reminderDate = nil
        if hasPhotos {
            startCompression(files)
            // Nach der Komprimierung, nicht parallel: beides dekodiert große
            // Bilder, und die Extension hat nur ~120 MB Speicher.
            let compressions = Array(compressionTasks.values)
            textRecognitionTask = Task.detached(priority: .utility) {
                for compression in compressions { _ = await compression.value }
                var texts: [Int: String] = [:]
                for (index, file) in files.enumerated() where ImageCompressor.isCompressible(file) {
                    if Task.isCancelled { break }
                    if let text = TextRecognizer.recognize(file.localURL) { texts[index] = text }
                }
                return texts
            }
        }
        updateFilesSummary()
        tagsField.text        = ""
        selectedTagIds        = []
        stagingStack.isHidden  = false
        settingsStack.isHidden = true
        activityIndicator.stopAnimating()
        activityIndicator.isHidden = true
        statusLabel.isHidden   = true
        setFooter(confirmSaveButton)
        containerHeightConstraint?.constant = stagingHeight

        Task { await loadTagChips() }
    }

    private func showSavingMode() {
        subtitleLabel.text = L("share.saving.subtitle")
        stagingStack.isHidden  = true
        settingsStack.isHidden = true
        activityIndicator.isHidden = false
        statusLabel.isHidden = false
        // Clear what an earlier attempt left there (e.g. the rate-limit notice).
        statusLabel.text = ""
        progressView.isHidden = true
        activityIndicator.startAnimating()
        setFooter(nil)
        containerHeightConstraint?.constant = 220
    }

    private func showSettingsMode() {
        subtitleLabel.text = L("share.settings.subtitle")
        stagingStack.isHidden  = true
        settingsStack.isHidden = false
        activityIndicator.isHidden = true
        statusLabel.isHidden = true
        setFooter(saveButton)
        containerHeightConstraint?.constant = 340 - Self.footerReservedHeight
    }

    // MARK: – Settings actions

    @objc private func showKeychainDiagnostics(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, presentedViewController == nil else { return }
        let text = keychain.diagnostics()
        let alert = UIAlertController(title: "Keychain", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Copy", style: .default) { _ in
            UIPasteboard.general.string = text
        })
        alert.addAction(UIAlertAction(title: L("common.ok"), style: .cancel))
        present(alert, animated: true)
    }

    @objc private func saveCredentials() {
        let url  = urlField.text ?? ""
        let user = usernameField.text ?? ""
        let pass = passwordField.text ?? ""

        guard !url.isEmpty, !user.isEmpty, !pass.isEmpty else {
            let alert = UIAlertController(title: L("share.settings.missingFieldsTitle"),
                                          message: L("share.settings.missingFieldsMessage"),
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: L("common.ok"), style: .default))
            present(alert, animated: true)
            return
        }

        storedURL      = url
        storedUsername = user
        storedPassword = pass

        urlField.resignFirstResponder()
        usernameField.resignFirstResponder()
        passwordField.resignFirstResponder()

        showExtractingMode()
        extractContent()
    }

    // MARK: – URL extraction

    /// A web link is saved as an article (as before); without one, shared files
    /// (photos, videos, audio, PDFs, other documents) go into "Merlin Dateien".
    private func extractContent() {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            showError(L("share.result.errorReadContent"))
            return
        }
        Task {
            if let url = await findURL(in: items) {
                showStagingMode(url: url)
                return
            }
            let hasFiles = items.flatMap { $0.attachments ?? [] }.contains { Self.fileTypeIdentifier(of: $0) != nil }
            guard hasFiles else {
                showError(L("share.result.errorNoUrl"))
                return
            }
            if keychainRead(.backendKind) == "standalone" {
                showError(L("share.files.errorStandalone"))
                return
            }
            let files = await findFiles(in: items)
            if files.isEmpty {
                showError(L("share.files.errorReadFile"))
            } else {
                showStagingMode(files: files)
            }
        }
    }

    // MARK: – File extraction

    private func findFiles(in items: [NSExtensionItem]) async -> [SharedFile] {
        var files: [SharedFile] = []
        for provider in items.flatMap({ $0.attachments ?? [] }) {
            guard let typeIdentifier = Self.fileTypeIdentifier(of: provider) else { continue }
            if let file = await loadFile(from: provider, typeIdentifier: typeIdentifier) {
                files.append(file)
            }
        }
        return files
    }

    /// The best file representation of a provider (Apple lists the original
    /// first, e.g. HEIC before JPEG). Web links and plain text are left out;
    /// text counts only when it is a real file (from the Files app).
    private nonisolated static func fileTypeIdentifier(of provider: NSItemProvider) -> String? {
        let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        let isFile = types.contains { $0.conforms(to: .fileURL) }
        return types.first { type in
            guard type.conforms(to: .data), !type.conforms(to: .url) else { return false }
            return isFile || !type.conforms(to: .plainText)
        }?.identifier
    }

    private func loadFile(from provider: NSItemProvider, typeIdentifier: String) async -> SharedFile? {
        let suggestedName = provider.suggestedName
        return await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, _ in
                // The file only exists until this handler returns: copy it first.
                let file = url.flatMap {
                    Self.copyToTemporaryFolder($0, suggestedName: suggestedName, typeIdentifier: typeIdentifier)
                }
                continuation.resume(returning: file)
            }
        }
    }

    private nonisolated static func copyToTemporaryFolder(_ source: URL, suggestedName: String?,
                                                          typeIdentifier: String) -> SharedFile? {
        let type = UTType(typeIdentifier)
        let ext = source.pathExtension.isEmpty ? (type?.preferredFilenameExtension ?? "") : source.pathExtension
        var name = suggestedName.flatMap { $0.isEmpty ? nil : $0 } ?? source.deletingPathExtension().lastPathComponent
        name = name.replacingOccurrences(of: "/", with: "-")
        if !ext.isEmpty, (name as NSString).pathExtension.lowercased() != ext.lowercased() {
            name += "." + ext
        }
        let folder = shareTemporaryFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = folder.appendingPathComponent(name)
            try FileManager.default.copyItem(at: source, to: target)
            let size = Int64((try? target.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            let mimeType = UTType(filenameExtension: ext)?.preferredMIMEType
                ?? type?.preferredMIMEType
                ?? "application/octet-stream"
            return SharedFile(localURL: target, name: name, mimeType: mimeType, size: size)
        } catch {
            return nil
        }
    }

    private nonisolated static var shareTemporaryFolder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("merlin-share", isDirectory: true)
    }

    private func removeTemporaryFiles() {
        try? FileManager.default.removeItem(at: Self.shareTemporaryFolder)
    }

    /// Two-pass search across all NSItemProviders.
    /// Pass 1: every provider that advertises UTType.url — accepts both URL and String payloads.
    /// Pass 2: every provider with plain text — extracts the first http(s) URL from the string.
    /// Trying all providers (not just the first match) handles apps that advertise a URL type
    /// but return nil data, while a later provider or the text representation succeeds.
    private func findURL(in items: [NSExtensionItem]) async -> String? {
        let providers = items.flatMap { $0.attachments ?? [] }

        // Pass 1 – UTType.url providers
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let url = await loadURLItem(from: provider) { return url }
        }

        // Pass 2 – plain-text providers (URL embedded in text)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            if let url = await loadTextURLItem(from: provider) { return url }
        }

        return nil
    }

    /// Loads a UTType.url item and returns the URL string.
    /// Accepts both `URL` and `String` payloads — some apps return a String instead of URL.
    private func loadURLItem(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.url.identifier) { data, _ in
                if let url = data as? URL {
                    // Lokale Datei-URLs (z. B. eine PDF aus "Dateien") sind für den Server wertlos –
                    // nur Links auf Webseiten/PDFs im Netz werden gespeichert.
                    continuation.resume(returning: url.isFileURL ? nil : url.absoluteString)
                } else if let str = data as? String, !str.isEmpty {
                    continuation.resume(returning: str)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    /// Loads a plain-text item and extracts the first http(s) URL it contains.
    private func loadTextURLItem(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) { data, _ in
                let result = (data as? String).flatMap { Self.extractFirstURL(from: $0) }
                continuation.resume(returning: result)
            }
        }
    }

    // MARK: – URL extraction helper

    /// Finds the first http/https URL anywhere in a string.
    private nonisolated static func extractFirstURL(from text: String) -> String? {
        // Use NSDataDetector which handles all URL formats correctly
        let types: NSTextCheckingResult.CheckingType = .link
        guard let detector = try? NSDataDetector(types: types.rawValue) else {
            // Fallback: simple regex
            let pattern = #"https?://[^\s]+"#
            if let range = text.range(of: pattern, options: .regularExpression) {
                return String(text[range])
            }
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        let matches = detector.matches(in: text, options: [], range: range)
        for match in matches {
            guard let url = match.url,
                  let scheme = url.scheme,
                  scheme == "http" || scheme == "https" else { continue }
            return url.absoluteString
        }
        return nil
    }

    // MARK: – Confirm save action

    @objc private func confirmSave() {
        guard !pendingURL.isEmpty || !pendingFiles.isEmpty else { done(); return }
        tagsField.resignFirstResponder()
        // New tag names the user typed (for creation)
        let newNames = (tagsField.text ?? "")
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let url      = pendingURL
        let hasFiles = !pendingFiles.isEmpty
        let existing = selectedTagIds  // chip selections
        let remindAt = reminderDate
        if hasFiles {
            // The other levels are no longer needed. Cancelling them lets the
            // text recognition (which waits for all compressions, see
            // showStagingMode(files:)) start right away instead of after every
            // level has been computed for every photo.
            for (level, task) in compressionTasks where level != selectedCompression {
                task.cancel()
            }
            showUploadingMode()
        } else {
            showSavingMode()
        }
        Task {
            // An unsupported site is reported before anything is created.
            if !hasFiles, let domain = await unsupportedDomain(of: url) {
                showError(String(format: L("articleReader.unsupportedSiteBanner.message"), domain))
                return
            }
            // Resolve typed names → IDs (create if necessary)
            let newIds = newNames.isEmpty ? [] : await resolveTagIds(for: newNames)
            // Merge with chip-selected IDs; dedup
            let allIds = Array(existing.union(newIds))
            if hasFiles {
                await saveFiles(await filesForUpload(), tagIds: allIds)
            } else {
                await saveURL(url, tagIds: allIds, remindAt: remindAt)
            }
        }
    }

    // MARK: – Tag tree (staging mode)

    /// Sheet height in staging mode: the base layout (sized for one row of
    /// tags) plus the extra rows of the tag list.
    private var stagingHeight: CGFloat {
        340 - Self.footerReservedHeight + tagListHeightConstraint.constant - Self.tagRowHeight
            + (compressionRow.isHidden ? 0 : CompressionTile.height + stagingStack.spacing)
            + (reminderRow.isHidden ? 0 : reminderRowHeight + stagingStack.spacing)
    }

    private var reminderRowHeight: CGFloat {
        let width = max(0, containerView.bounds.width - 40)
        return reminderRow.systemLayoutSizeFitting(
            CGSize(width: width, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
    }

    /// Tags in tree order (parents before children, siblings by name) with
    /// their depth. A tag whose parent is missing counts as top level.
    private func tagTreeRows() -> [(tag: ShareTag, depth: Int)] {
        let ids = Set(availableTags.map(\.id))
        var children: [Int?: [ShareTag]] = [:]
        for tag in availableTags {
            let parent = tag.parentId.flatMap { ids.contains($0) ? $0 : nil }
            children[parent, default: []].append(tag)
        }
        var rows: [(tag: ShareTag, depth: Int)] = []
        var seen = Set<Int>()
        func walk(_ parent: Int?, _ depth: Int) {
            let sorted = (children[parent] ?? []).sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            for tag in sorted where seen.insert(tag.id).inserted {
                rows.append((tag: tag, depth: depth))
                walk(tag.id, depth + 1)
            }
        }
        walk(nil, 0)
        return rows
    }

    /// Parent tag, its parent, … of `id`.
    private func ancestorIds(of id: Int) -> Set<Int> {
        let byId = Dictionary(availableTags.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var result = Set<Int>()
        var parent = byId[id]?.parentId.flatMap { byId[$0] }
        while let p = parent, p.id != id, result.insert(p.id).inserted {
            parent = p.parentId.flatMap { byId[$0] }
        }
        return result
    }

    /// Sub-tags of `id` at any depth.
    private func descendantIds(of id: Int) -> Set<Int> {
        var result = Set<Int>()
        var queue = availableTags.filter { $0.parentId == id }
        while !queue.isEmpty {
            let tag = queue.removeFirst()
            guard tag.id != id, result.insert(tag.id).inserted else { continue }
            queue.append(contentsOf: availableTags.filter { $0.parentId == tag.id })
        }
        return result
    }

    /// Fetches all tags from the server and builds the horizontal chip row.
    @MainActor
    private func loadTagChips() async {
        let base  = storedURL
        let token = Data("\(storedUsername):\(storedPassword)".utf8).base64EncodedString()

        guard let tagsURL = URL(string: "\(base)\(apiPrefix)/tags") else { return }
        var req = URLRequest(url: tagsURL, timeoutInterval: 10)
        req.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")

        struct TagDTO: Decodable { let id: Int; let name: String; let parentId: Int? }
        let fetched: [TagDTO]
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            fetched = (try? JSONDecoder().decode([TagDTO].self, from: data)) ?? []
        } catch {
            fetched = []
        }

        availableTags = fetched.map { ShareTag(id: $0.id, name: $0.name, parentId: $0.parentId) }

        // Rebuild the tag list on the main thread
        for view in tagChipsStack.arrangedSubviews { tagChipsStack.removeArrangedSubview(view); view.removeFromSuperview() }
        tagButtons = [:]

        if availableTags.isEmpty {
            let none = UILabel()
            none.text = L("share.staging.noTags")
            none.font = .systemFont(ofSize: 13)
            none.textColor = .secondaryLabel
            tagChipsStack.addArrangedSubview(none)
        } else {
            for row in tagTreeRows() {
                let btn = makeTagRowButton(tag: row.tag, depth: row.depth)
                tagButtons[row.tag.id] = btn
                tagChipsStack.addArrangedSubview(btn)
            }
        }

        // Grow the sheet with the list, up to maxVisibleTagRows; beyond that it scrolls.
        let rowCount = max(1, min(tagButtons.count, Self.maxVisibleTagRows))
        tagListHeightConstraint.constant = CGFloat(rowCount) * Self.tagRowHeight
            + CGFloat(rowCount - 1) * tagChipsStack.spacing
        if !stagingStack.isHidden {
            containerHeightConstraint?.constant = stagingHeight
            UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
        }
    }

    /// One row of the tag tree: checkmark circle and name, indented by depth.
    private func makeTagRowButton(tag: ShareTag, depth: Int) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.title = tag.name
        config.imagePadding = 8
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 4 + CGFloat(depth) * 22, bottom: 0, trailing: 4)
        config.titleLineBreakMode = .byTruncatingTail
        let btn = UIButton(configuration: config)
        btn.tag = tag.id
        btn.contentHorizontalAlignment = .leading
        btn.heightAnchor.constraint(equalToConstant: Self.tagRowHeight).isActive = true
        btn.addTarget(self, action: #selector(chipTapped(_:)), for: .touchUpInside)
        applySelectionStyle(to: btn, selected: selectedTagIds.contains(tag.id))
        return btn
    }

    private func applySelectionStyle(to button: UIButton, selected: Bool) {
        var config = button.configuration ?? .plain()
        config.image = UIImage(systemName: selected ? "checkmark.circle.fill" : "circle")
        config.baseForegroundColor = selected ? .systemBlue : .label
        button.configuration = config
        button.accessibilityTraits = selected ? [.button, .selected] : .button
    }

    /// Selecting a sub-tag also selects its parent tags; deselecting a tag
    /// also deselects its sub-tags, so a sub-tag never stays selected without
    /// its parent.
    @objc private func chipTapped(_ sender: UIButton) {
        let tagId = sender.tag
        if selectedTagIds.contains(tagId) {
            selectedTagIds.subtract(descendantIds(of: tagId).union([tagId]))
        } else {
            selectedTagIds.formUnion(ancestorIds(of: tagId).union([tagId]))
        }
        for (id, button) in tagButtons {
            applySelectionStyle(to: button, selected: selectedTagIds.contains(id))
        }
    }

    // MARK: – Tag resolution

    /// Resolves typed tag names to IDs.
    /// Uses the `availableTags` cache populated by `loadTagChips`. If that fetch
    /// hasn't finished yet (slow server), we wait for it here before proceeding
    /// so we don't accidentally create duplicate tags.
    /// Creates tags that don't exist yet via POST.
    @MainActor
    private func resolveTagIds(for names: [String]) async -> [Int] {
        if availableTags.isEmpty { await loadTagChips() }
        let base   = storedURL
        let token  = Data("\(storedUsername):\(storedPassword)".utf8).base64EncodedString()
        let cached = availableTags

        var ids: [Int] = []
        for name in names {
            if let match = cached.first(where: { $0.name.lowercased() == name.lowercased() }) {
                ids.append(match.id)
            } else if let newId = await createTagAsync(name: name, token: token, base: base) {
                ids.append(newId)
            }
        }
        return ids
    }

    private func createTagAsync(name: String, token: String, base: String) async -> Int? {
        guard let url = URL(string: "\(base)\(apiPrefix)/tags"),
              let body = try? JSONEncoder().encode(["name": name]) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.httpMethod = "POST"
        req.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        struct TagDTO: Decodable { let id: Int }
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            return try? JSONDecoder().decode(TagDTO.self, from: data).id
        } catch {
            return nil
        }
    }

    // MARK: – API call

    /// nil if the list cannot be loaded; the server still rejects the save then.
    private func unsupportedDomain(of urlString: String) async -> String? {
        guard let listURL = URL(string: "\(storedURL)\(apiPrefix)/unsupported-sites"),
              let (data, _) = try? await URLSession.shared.data(for: authorizedRequest(listURL)) else { return nil }
        return UnsupportedSites.match(urlString, listResponse: data)
    }

    private func saveURL(_ urlString: String, tagIds: [Int] = [], remindAt: Date? = nil) async {
        // Build URL; append tagIds as query params (tagIds[]=1&tagIds[]=2) so they
        // are always readable via getParam() regardless of Nextcloud version.
        guard var components = URLComponents(string: "\(storedURL)\(apiPrefix)/articles") else {
            showError(L("share.result.errorInvalidUrl")); return
        }
        if !tagIds.isEmpty {
            components.queryItems = tagIds.map { URLQueryItem(name: "tagIds[]", value: "\($0)") }
        }
        guard let apiURL = components.url else {
            showError(L("share.result.errorInvalidUrl")); return
        }
        let payload: [String: Any] = ["url": urlString, "rejectUnsupported": true,
                                      "context": StatsContext().jsonObject]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            showError(L("share.result.errorEncode")); return
        }

        let token = Data("\(storedUsername):\(storedPassword)".utf8).base64EncodedString()
        var request = URLRequest(url: apiURL, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                showError(L("share.result.errorNoResponse")); return
            }
            switch http.statusCode {
            case 200...299:
                await reportSaveLocation(savedArticle: data)
                if let remindAt,
                   let problem = await createReminder(savedArticle: data, fallbackTitle: urlString, date: remindAt) {
                    showError(problem)
                } else {
                    showSuccess(L("share.result.successTitle"))
                }
            case 401:
                showError(L("share.result.errorAuthFailed"))
            case 404:
                showError(L("share.result.errorAppNotFound"))
            case 429:
                showRetry(L("share.result.errorRateLimited"))
            default:
                // Try to surface the server's own error description to aid diagnosis.
                var detail = ""
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                if json?["error"] as? String == "unsupported_site", let domain = json?["domain"] as? String {
                    showError(String(format: L("articleReader.unsupportedSiteBanner.message"), domain))
                    return
                }
                if let json,
                   let msg = json["error"] as? String, !msg.isEmpty {
                    detail = "\n\(msg)"
                }
                showError(String(format: L("share.result.errorServerCode"), http.statusCode) + detail)
            }
        } catch {
            showError(String(format: L("share.result.errorNetwork"), error.localizedDescription))
        }
    }

    // MARK: – Image compression

    private func startCompression(_ files: [SharedFile]) {
        compressionOptions = [:]
        for tile in compressionTiles {
            tile.show(nil)
            tile.isSelected = tile.level == selectedCompression
        }
        let order = [selectedCompression] + ImageCompression.allCases.filter { $0 != selectedCompression }
        var previous: Task<CompressionOption, Never>?
        for level in order {
            let before = previous
            let task = Task.detached(priority: .userInitiated) { () -> CompressionOption in
                _ = await before?.value
                return ImageCompressor.option(for: files, level: level)
            }
            compressionTasks[level] = task
            previous = task
            Task { [weak self] in
                let option = await task.value
                guard let self, !self.isDone else { return }
                self.compressionOptions[level] = option
                self.compressionTiles.first { $0.level == level }?.show(option)
                self.updateFilesSummary()
            }
        }
    }

    @objc private func compressionTileTapped(_ sender: CompressionTile) {
        selectedCompression = sender.level
        UserDefaults.standard.set(sender.level.rawValue, forKey: Self.compressionDefaultsKey)
        for tile in compressionTiles {
            tile.isSelected = tile === sender
        }
        updateFilesSummary()
    }

    /// Name or count of the shared files plus their total size at the selected
    /// compression (the original size until that level is computed).
    private func updateFilesSummary() {
        let files = compressionRow.isHidden ? pendingFiles
            : compressionOptions[selectedCompression]?.files ?? pendingFiles
        let size = ByteCountFormatter.string(fromByteCount: files.reduce(0) { $0 + $1.size }, countStyle: .file)
        if files.count == 1, let file = files.first {
            urlPreviewLabel.text = "\(file.name) · \(size)"
        } else {
            let count = String(format: L("share.files.count"), files.count)
            urlPreviewLabel.text = String(format: L("share.files.summary"), count, size)
        }
    }

    /// The shared files at the selected compression; waits until it is computed.
    private func filesForUpload() async -> [SharedFile] {
        guard !compressionRow.isHidden, let task = compressionTasks[selectedCompression] else { return pendingFiles }
        return await task.value.files
    }

    // MARK: – File upload

    private func showUploadingMode() {
        showSavingMode()
        subtitleLabel.text = L("share.files.uploadingSubtitle")
        // Shown until the first file starts (compression and text recognition
        // may still be running).
        statusLabel.text = L("share.files.preparing")
        progressView.progress = 0
        progressView.isHidden = false
    }

    private func updateUploadProgress(index: Int, total: Int, fraction: Double) {
        let percent = NumberFormatter.localizedString(from: NSNumber(value: min(1, max(0, fraction))), number: .percent)
        statusLabel.text = String(format: L("share.files.progress"), "\(index + 1)", "\(total)", percent)
        progressView.setProgress(Float(fraction), animated: true)
    }

    private func saveFiles(_ files: [SharedFile], tagIds: [Int]) async {
        let token = Data("\(storedUsername):\(storedPassword)".utf8).base64EncodedString()
        let uploader = FileUploader(baseURL: storedURL, apiPrefix: apiPrefix, authorization: "Basic \(token)")
        let totalBytes = Double(max(1, files.reduce(0) { $0 + $1.size }))
        // Gleiche Reihenfolge wie pendingFiles (Komprimierung ersetzt nur Dateien).
        let texts = await textRecognitionTask?.value ?? [:]
        var uploadedBytes: Int64 = 0

        for (index, file) in files.enumerated() {
            let before = Double(uploadedBytes)
            updateUploadProgress(index: index, total: files.count, fraction: before / totalBytes)
            do {
                try await uploader.upload(file, tagIds: tagIds, text: texts[index]) { [weak self] fraction in
                    Task { @MainActor in
                        self?.updateUploadProgress(index: index, total: files.count,
                                                   fraction: (before + fraction * Double(file.size)) / totalBytes)
                    }
                }
            } catch {
                removeTemporaryFiles()
                showUploadError(error, file: file)
                return
            }
            uploadedBytes += file.size
        }
        removeTemporaryFiles()
        showSuccess(L("share.result.successTitle"))
    }

    private func showUploadError(_ error: Error, file: SharedFile) {
        progressView.isHidden = true
        let failed = String(format: L("share.files.errorUpload"), file.name)
        switch error {
        case FileUploader.UploadError.http(401, _):
            showError(L("share.result.errorAuthFailed"))
        case FileUploader.UploadError.http(429, _):
            showError(L("share.result.errorRateLimited"))
        case FileUploader.UploadError.http(let code, let message):
            let detail = message.map { "\n" + $0 } ?? ""
            showError(failed + "\n" + String(format: L("share.result.errorServerCode"), code) + detail)
        case FileUploader.UploadError.unreadableFile:
            showError(L("share.files.errorReadFile"))
        case FileUploader.UploadError.invalidResponse:
            showError(failed + "\n" + L("share.result.errorNoResponse"))
        default:
            showError(failed + "\n" + String(format: L("share.result.errorNetwork"), error.localizedDescription))
        }
    }

    // MARK: – State display

    private func showSuccess(_ message: String) {
        activityIndicator.stopAnimating()
        done()
    }

    /// Errors stay until the user taps (or `errorAutoCloseDelay` passes), so
    /// longer messages with a server detail can be read.
    private var isShowingError = false
    private var locationTask: Task<CLLocation?, Never>?

    /// Reicht den Standort zum gespeicherten Artikel nach. Höchstens vier Sekunden: danach schließt
    /// sich das Menü, und iOS beendet die Erweiterung.
    private func reportSaveLocation(savedArticle data: Data) async {
        struct Saved: Decodable { let id: Int }
        guard StatsLocator.isEnabled, let locationTask,
              let saved = try? JSONDecoder().decode(Saved.self, from: data),
              let url = URL(string: "\(storedURL)\(apiPrefix)/stats/events") else { return }
        let limit = Task { try? await Task.sleep(for: .seconds(4)); locationTask.cancel() }
        let location = await locationTask.value
        limit.cancel()
        guard let location else { return }
        var request = authorizedRequest(url, method: "POST")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["events": [[
            "type": "locate", "eventType": "save", "articleId": saved.id,
            "context": StatsContext().with(location).jsonObject,
        ] as [String: Any]]])
        _ = try? await URLSession.shared.data(for: request)
    }
    private static let errorAutoCloseDelay: TimeInterval = 10

    private func showError(_ message: String) {
        activityIndicator.stopAnimating()
        activityIndicator.isHidden = true
        progressView.isHidden = true
        stagingStack.isHidden  = true
        settingsStack.isHidden = true
        iconView.image     = UIImage(systemName: "xmark.circle.fill")
        iconView.tintColor = .systemRed
        subtitleLabel.text = L("share.result.errorTitle")
        statusLabel.isHidden = false
        statusLabel.text   = message + "\n\n" + L("share.result.tapToClose")
        isShowingError = true
        setFooter(nil)

        // Grow the sheet so the whole message fits: the label starts 120 pt
        // below the top (header + spinner slot, see setupUI).
        let width = max(0, containerView.bounds.width - 40)
        let textHeight = statusLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let needed = 120 + ceil(textHeight) + 20 + view.safeAreaInsets.bottom
        let maxHeight = view.bounds.height - view.safeAreaInsets.top
        containerHeightConstraint?.constant = max(220, min(needed, maxHeight))
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }

        DispatchQueue.main.asyncAfter(deadline: .now() + Self.errorAutoCloseDelay) { [weak self] in
            self?.done()
        }
    }

    /// Called on HTTP 429. Shows a short message, then restores the staging
    /// screen so the user can tap "Save to Merlin" again without re-sharing.
    private func showRetry(_ message: String) {
        activityIndicator.stopAnimating()
        activityIndicator.isHidden = true
        iconView.image     = UIImage(systemName: "clock.badge.exclamationmark.fill")
        iconView.tintColor = .systemOrange
        subtitleLabel.text = L("share.rateLimited.subtitle")
        statusLabel.isHidden = false
        statusLabel.text   = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self else { return }
            // Restore staging UI without re-fetching tags
            self.subtitleLabel.text                  = L("share.staging.subtitle")
            self.stagingStack.isHidden               = false
            self.activityIndicator.isHidden          = true
            self.statusLabel.isHidden                = true
            self.iconView.image                      = Self.logo
            self.iconView.tintColor                  = .label
            self.setFooter(self.confirmSaveButton)
            self.containerHeightConstraint?.constant  = self.stagingHeight
        }
    }

    @objc private func done() {
        guard !isDone else { return }
        isDone = true
        compressionTasks.values.forEach { $0.cancel() }
        textRecognitionTask?.cancel()
        removeTemporaryFiles()
        extensionContext?.completeRequest(returningItems: nil)
    }

    @objc private func backgroundTapped() {
        if isShowingError { done(); return }
        view.endEditing(true)
    }
}

// MARK: – UITextFieldDelegate

extension ShareViewController: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField == tagsField {
            confirmSave()
        } else {
            textField.resignFirstResponder()
        }
        return true
    }
}
