import SwiftUI
import UIKit

// MARK: - 120Hz 原生渲染层自绘极简悬浮筛选卡片（独立预热 UIWindow + 等宽分段对齐格 + 跟手下拉收起）

private enum FilterModalPalette {
    static let accent = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.36, green: 0.55, blue: 1.00, alpha: 1.0)
            : UIColor(red: 0.23, green: 0.43, blue: 0.96, alpha: 1.0)
    }
    static let ink = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.91, green: 0.93, blue: 0.95, alpha: 1.0)
            : UIColor(red: 0.18, green: 0.21, blue: 0.27, alpha: 1.0)
    }
    static let secondary = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.61, green: 0.64, blue: 0.71, alpha: 1.0)
            : UIColor(red: 0.43, green: 0.47, blue: 0.53, alpha: 1.0)
    }
    static let tertiary = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.46, green: 0.50, blue: 0.58, alpha: 1.0)
            : UIColor(red: 0.60, green: 0.64, blue: 0.70, alpha: 1.0)
    }
    static let card = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.118, green: 0.129, blue: 0.157, alpha: 1.0)
            : UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1.0)
    }
    static let cellBg = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.168, green: 0.184, blue: 0.222, alpha: 1.0)
            : UIColor(red: 0.962, green: 0.968, blue: 0.980, alpha: 1.0)
    }
    static let cellActiveBg = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.36, green: 0.55, blue: 1.00, alpha: 0.20)
            : UIColor(red: 0.23, green: 0.43, blue: 0.96, alpha: 0.10)
    }
    static let cellActiveBorder = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.36, green: 0.55, blue: 1.00, alpha: 0.38)
            : UIColor(red: 0.23, green: 0.43, blue: 0.96, alpha: 0.24)
    }
    static let hairline = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.91, green: 0.93, blue: 0.95, alpha: 0.10)
            : UIColor(red: 0.18, green: 0.21, blue: 0.27, alpha: 0.08)
    }
}

/// 预计算矢量 shadowPath 的圆角悬浮卡片容器，零离屏高斯模糊开销
private final class FilterShadowCardView: UIView {
    let cornerRadius: CGFloat = 22
    let contentView = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear

        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.09
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 6)

        contentView.translatesAutoresizingMaskIntoConstraints = false
        contentView.backgroundColor = FilterModalPalette.card
        contentView.layer.cornerRadius = cornerRadius
        contentView.layer.cornerCurve = .continuous
        contentView.layer.masksToBounds = true
        contentView.layer.borderWidth = 0.5
        contentView.layer.borderColor = FilterModalPalette.hairline.cgColor
        addSubview(contentView)

        NSLayoutConstraint.activate([
            contentView.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentView.topAnchor.constraint(equalTo: topAnchor),
            contentView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: cornerRadius).cgPath
        contentView.layer.borderColor = FilterModalPalette.hairline.resolvedColor(with: traitCollection).cgColor
    }
}

/// 等宽极简分段格控件
private final class FilterSegmentCell: UIControl {
    private let label = UILabel()
    private var iconView: UIImageView?
    private let onTap: () -> Void
    private(set) var isActiveState: Bool = false

    init(title: String, systemImage: String? = nil, height: CGFloat = 32, fontSize: CGFloat = 12.5, onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = 8
        layer.cornerCurve = .continuous
        heightAnchor.constraint(equalToConstant: height).isActive = true

        let row = UIStackView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 4.5
        row.isUserInteractionEnabled = false

        if let systemImage {
            let cfg = UIImage.SymbolConfiguration(pointSize: 11.5, weight: .regular)
            let iv = UIImageView(image: UIImage(systemName: systemImage, withConfiguration: cfg))
            iv.contentMode = .scaleAspectFit
            row.addArrangedSubview(iv)
            self.iconView = iv
        }

        label.text = title
        label.font = .systemFont(ofSize: fontSize, weight: .regular)
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.82
        row.addArrangedSubview(label)

        addSubview(row)
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: centerXAnchor),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            row.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 4),
            row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4)
        ])

        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
        setActive(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setActive(_ active: Bool) {
        isActiveState = active
        backgroundColor = active ? FilterModalPalette.cellActiveBg : FilterModalPalette.cellBg
        let fg = active ? FilterModalPalette.accent : FilterModalPalette.secondary
        label.textColor = fg
        label.font = .systemFont(ofSize: label.font.pointSize, weight: active ? .medium : .regular)
        iconView?.tintColor = fg
        layer.borderWidth = active ? 0.7 : 0.0
        layer.borderColor = active ? FilterModalPalette.cellActiveBorder.resolvedColor(with: traitCollection).cgColor : nil
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if isActiveState {
            layer.borderColor = FilterModalPalette.cellActiveBorder.resolvedColor(with: traitCollection).cgColor
        }
    }

    override var isHighlighted: Bool {
        didSet {
            alpha = isHighlighted ? 0.72 : 1.0
        }
    }

    @objc private func handleTap() {
        onTap()
    }
}

private final class FilterOverlayRootVC: UIViewController {
    let dimmingView = UIView()
    var activeCard: FilterShadowCardView?
    var onBackdropTap: (() -> Void)?
    var onSwipeDismiss: ((CGFloat) -> Void)?

    private var travelDistance: CGFloat = 400

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        dimmingView.translatesAutoresizingMaskIntoConstraints = false
        dimmingView.backgroundColor = UIColor.black.withAlphaComponent(0.26)
        dimmingView.alpha = 0
        dimmingView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(didTapBackdrop)))
        view.addSubview(dimmingView)

        NSLayoutConstraint.activate([
            dimmingView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dimmingView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            dimmingView.topAnchor.constraint(equalTo: view.topAnchor),
            dimmingView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    func mountCard(_ card: FilterShadowCardView) -> CGFloat {
        activeCard?.removeFromSuperview()
        activeCard = card
        view.addSubview(card)

        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            card.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        card.addGestureRecognizer(pan)

        view.layoutIfNeeded()
        travelDistance = max(card.bounds.height + view.safeAreaInsets.bottom + 16, 260)
        return travelDistance
    }

    func clearCard() {
        activeCard?.removeFromSuperview()
        activeCard = nil
    }

    @objc private func didTapBackdrop() {
        onBackdropTap?()
    }

    @objc private func handlePan(_ gr: UIPanGestureRecognizer) {
        guard let card = activeCard else { return }
        let dy = gr.translation(in: view).y
        let vy = gr.velocity(in: view).y

        switch gr.state {
        case .changed:
            let offset = dy >= 0 ? dy : dy * 0.16
            card.transform = CGAffineTransform(translationX: 0, y: offset)
            let p = min(1.0, max(0.0, offset / travelDistance))
            dimmingView.alpha = 1.0 - p * 0.75
        case .ended, .cancelled:
            if dy > 72 || vy > 620 {
                onSwipeDismiss?(max(0.2, vy / travelDistance))
            } else {
                let spring = UISpringTimingParameters(dampingRatio: 0.88, initialVelocity: .zero)
                let anim = UIViewPropertyAnimator(duration: 0.24, timingParameters: spring)
                anim.addAnimations {
                    card.transform = .identity
                    self.dimmingView.alpha = 1.0
                }
                anim.startAnimation()
            }
        default:
            break
        }
    }
}

@MainActor
final class PulseFilterModal {
    static let shared = PulseFilterModal()

    private var overlayWindow: UIWindow?
    private var rootVC: FilterOverlayRootVC?
    private var currentAnimator: UIViewPropertyAnimator?
    private var sequenceToken: Int = 0

    func prewarmIfNeeded() {
        guard overlayWindow == nil else { return }
        guard let scene = activeWindowScene() else { return }
        let win = UIWindow(windowScene: scene)
        win.backgroundColor = .clear
        win.windowLevel = .normal + 12
        let vc = FilterOverlayRootVC()
        vc.loadViewIfNeeded()
        win.rootViewController = vc
        win.isHidden = true
        overlayWindow = win
        rootVC = vc
    }

    private func activeWindowScene() -> UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    private func ensureWindow() -> FilterOverlayRootVC? {
        guard let scene = activeWindowScene() else { return nil }
        if overlayWindow == nil || overlayWindow?.windowScene !== scene {
            let win = UIWindow(windowScene: scene)
            win.backgroundColor = .clear
            win.windowLevel = .normal + 12
            let vc = FilterOverlayRootVC()
            vc.loadViewIfNeeded()
            win.rootViewController = vc
            overlayWindow = win
            rootVC = vc
        }
        overlayWindow?.isHidden = false
        return rootVC
    }

    func present(query initialQuery: FlowSearchQuery, onChange: @escaping (FlowSearchQuery) -> Void) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        currentAnimator?.stopAnimation(true)
        sequenceToken += 1

        guard let vc = ensureWindow() else { return }

        var draft = initialQuery

        let card = FilterShadowCardView()
        let mainStack = UIStackView()
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        mainStack.axis = .vertical
        mainStack.spacing = 0
        card.contentView.addSubview(mainStack)

        NSLayoutConstraint.activate([
            mainStack.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor),
            mainStack.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor),
            mainStack.topAnchor.constraint(equalTo: card.contentView.topAnchor),
            mainStack.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor)
        ])

        // 1. 顶部拖拽小胶囊 +「重置 / 筛选 / 完成」栏
        let pillWrap = UIView()
        pillWrap.translatesAutoresizingMaskIntoConstraints = false
        let pill = UIView()
        pill.translatesAutoresizingMaskIntoConstraints = false
        pill.backgroundColor = FilterModalPalette.hairline
        pill.layer.cornerRadius = 2
        pillWrap.addSubview(pill)
        NSLayoutConstraint.activate([
            pill.centerXAnchor.constraint(equalTo: pillWrap.centerXAnchor),
            pill.topAnchor.constraint(equalTo: pillWrap.topAnchor, constant: 8),
            pill.bottomAnchor.constraint(equalTo: pillWrap.bottomAnchor, constant: -2),
            pill.widthAnchor.constraint(equalToConstant: 34),
            pill.heightAnchor.constraint(equalToConstant: 4)
        ])
        mainStack.addArrangedSubview(pillWrap)

        let headerBar = UIView()
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        headerBar.heightAnchor.constraint(equalToConstant: 38).isActive = true

        let resetBtn = UIButton(type: .system)
        resetBtn.translatesAutoresizingMaskIntoConstraints = false
        resetBtn.setTitle("重置", for: .normal)
        resetBtn.titleLabel?.font = .systemFont(ofSize: 13.5, weight: .regular)
        resetBtn.setTitleColor(FilterModalPalette.secondary, for: .normal)

        let titleLabel = UILabel()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "筛选"
        titleLabel.font = .systemFont(ofSize: 14.5, weight: .medium)
        titleLabel.textColor = FilterModalPalette.ink

        let doneBtn = UIButton(type: .system)
        doneBtn.translatesAutoresizingMaskIntoConstraints = false
        doneBtn.setTitle("完成", for: .normal)
        doneBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        doneBtn.setTitleColor(FilterModalPalette.accent, for: .normal)

        headerBar.addSubview(resetBtn)
        headerBar.addSubview(titleLabel)
        headerBar.addSubview(doneBtn)

        NSLayoutConstraint.activate([
            resetBtn.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 16),
            resetBtn.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            titleLabel.centerXAnchor.constraint(equalTo: headerBar.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            doneBtn.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -16),
            doneBtn.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor)
        ])
        mainStack.addArrangedSubview(headerBar)

        let divider = UIView()
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.backgroundColor = FilterModalPalette.hairline
        divider.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        mainStack.addArrangedSubview(divider)

        // 2. 一屏等宽分段网格区
        let bodyWrap = UIView()
        bodyWrap.translatesAutoresizingMaskIntoConstraints = false
        let bodyStack = UIStackView()
        bodyStack.translatesAutoresizingMaskIntoConstraints = false
        bodyStack.axis = .vertical
        bodyStack.spacing = 13
        bodyWrap.addSubview(bodyStack)

        NSLayoutConstraint.activate([
            bodyStack.leadingAnchor.constraint(equalTo: bodyWrap.leadingAnchor, constant: 15),
            bodyStack.trailingAnchor.constraint(equalTo: bodyWrap.trailingAnchor, constant: -15),
            bodyStack.topAnchor.constraint(equalTo: bodyWrap.topAnchor, constant: 13),
            bodyStack.bottomAnchor.constraint(equalTo: bodyWrap.bottomAnchor, constant: -16)
        ])
        mainStack.addArrangedSubview(bodyWrap)

        var syncUI: (() -> Void) = {}

        func pushMutation(_ mutate: (inout FlowSearchQuery) -> Void) {
            mutate(&draft)
            syncUI()
            onChange(draft)
        }

        func makeSection(title: String, rows: [[UIView]]) -> UIView {
            let sec = UIStackView()
            sec.axis = .vertical
            sec.spacing = 6

            let lbl = UILabel()
            lbl.text = title
            lbl.font = .systemFont(ofSize: 11.5, weight: .regular)
            lbl.textColor = FilterModalPalette.tertiary
            sec.addArrangedSubview(lbl)

            for rViews in rows {
                let row = UIStackView(arrangedSubviews: rViews)
                row.axis = .horizontal
                row.spacing = 6
                row.distribution = .fillEqually
                sec.addArrangedSubview(row)
            }
            return sec
        }

        // (A) 搜索范围：5 等分单行
        var scopeCells: [(SearchScope, FilterSegmentCell)] = []
        let scopeRow: [UIView] = SearchScope.allCases.map { sc in
            let cell = FilterSegmentCell(title: sc.rawValue) {
                pushMutation { $0.scope = sc }
            }
            scopeCells.append((sc, cell))
            return cell
        }
        bodyStack.addArrangedSubview(makeSection(title: "搜索范围", rows: [scopeRow]))

        // (B) 请求方法：两行左右边缘严格齐平（第 1 行 5 等分高频方法，第 2 行 4 等分扩展方法）
        let methodsRow1: [String?] = [nil, "GET", "POST", "PUT", "DELETE"]
        let methodsRow2: [String?] = ["PATCH", "HEAD", "OPTIONS", "CONNECT"]
        var methodCells: [(String?, FilterSegmentCell)] = []

        let mViews1: [UIView] = methodsRow1.map { m in
            let cell = FilterSegmentCell(title: m ?? "全部", fontSize: 12) {
                pushMutation { $0.method = m }
            }
            methodCells.append((m, cell))
            return cell
        }
        let mViews2: [UIView] = methodsRow2.map { m in
            let cell = FilterSegmentCell(title: m ?? "全部", fontSize: 11.5) {
                pushMutation { $0.method = m }
            }
            methodCells.append((m, cell))
            return cell
        }
        bodyStack.addArrangedSubview(makeSection(title: "请求方法", rows: [mViews1, mViews2]))

        // (C) 状态码：6 等分单行（"全部状态" 精简为 "全部"）
        var statusCells: [(StatusFilter, FilterSegmentCell)] = []
        let statusRow: [UIView] = StatusFilter.allCases.map { st in
            let shortTitle = (st == .all) ? "全部" : st.rawValue
            let cell = FilterSegmentCell(title: shortTitle, fontSize: 12) {
                pushMutation { $0.status = st }
            }
            statusCells.append((st, cell))
            return cell
        }
        bodyStack.addArrangedSubview(makeSection(title: "状态码", rows: [statusRow]))

        // (D) 内容类型：6 等分单行（"全部类型" 精简为 "全部"）
        var typeCells: [(ContentTypeFilter, FilterSegmentCell)] = []
        let typeRow: [UIView] = ContentTypeFilter.allCases.map { ct in
            let shortTitle = (ct == .all) ? "全部" : ct.rawValue
            let cell = FilterSegmentCell(title: shortTitle, fontSize: 12) {
                pushMutation { $0.contentType = ct }
            }
            typeCells.append((ct, cell))
            return cell
        }
        bodyStack.addArrangedSubview(makeSection(title: "内容类型", rows: [typeRow]))

        // (E) 附加条件：2 等分并排点选块（替代冗长的两行大开关）
        let httpsCell = FilterSegmentCell(title: "仅 HTTPS", systemImage: "lock", height: 34, fontSize: 12.5) {
            pushMutation { $0.httpsOnly.toggle() }
        }
        let replayCell = FilterSegmentCell(title: "仅重放请求", systemImage: "arrow.clockwise", height: 34, fontSize: 12.5) {
            pushMutation { $0.replayedOnly.toggle() }
        }
        bodyStack.addArrangedSubview(makeSection(title: "附加条件", rows: [[httpsCell, replayCell]]))

        syncUI = {
            for (sc, cell) in scopeCells { cell.setActive(draft.scope == sc) }
            for (m, cell) in methodCells { cell.setActive(draft.method == m) }
            for (st, cell) in statusCells { cell.setActive(draft.status == st) }
            for (ct, cell) in typeCells { cell.setActive(draft.contentType == ct) }
            httpsCell.setActive(draft.httpsOnly)
            replayCell.setActive(draft.replayedOnly)

            let canReset = draft.hasActiveFilters || draft.scope != .all
            resetBtn.isEnabled = canReset
            resetBtn.alpha = canReset ? 1.0 : 0.32
        }
        syncUI()

        resetBtn.addAction(UIAction { _ in
            pushMutation { q in
                q = FlowSearchQuery(sessionId: q.sessionId, limit: q.limit)
            }
        }, for: .touchUpInside)

        doneBtn.addAction(UIAction { [weak self] _ in
            self?.dismiss()
        }, for: .touchUpInside)

        vc.onBackdropTap = { [weak self] in self?.dismiss() }
        vc.onSwipeDismiss = { [weak self] vel in self?.dismiss(initialVelocity: vel) }

        let travel = vc.mountCard(card)
        card.transform = CGAffineTransform(translationX: 0, y: travel)

        let spring = UISpringTimingParameters(dampingRatio: 0.90, initialVelocity: CGVector(dx: 0, dy: 0.35))
        let anim = UIViewPropertyAnimator(duration: 0.28, timingParameters: spring)
        anim.addAnimations {
            vc.dimmingView.alpha = 1.0
            card.transform = .identity
        }
        currentAnimator = anim
        anim.startAnimation()
    }

    func dismiss(initialVelocity: CGFloat = 0) {
        guard let vc = rootVC, let card = vc.activeCard else { return }
        currentAnimator?.stopAnimation(true)
        let tok = sequenceToken
        let travel = max(card.bounds.height + vc.view.safeAreaInsets.bottom + 16, 260)

        let duration: TimeInterval = initialVelocity > 1.2 ? 0.14 : 0.17
        let anim = UIViewPropertyAnimator(duration: duration, curve: .easeOut) {
            vc.dimmingView.alpha = 0.0
            card.transform = CGAffineTransform(translationX: 0, y: travel)
        }
        anim.addCompletion { [weak self] _ in
            guard let self, self.sequenceToken == tok else { return }
            self.rootVC?.clearCard()
            self.overlayWindow?.isHidden = true
        }
        currentAnimator = anim
        anim.startAnimation()
    }
}
