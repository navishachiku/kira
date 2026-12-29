import Flutter
import UIKit

/// Streams iPhone Duo display geometry (fold, reserved areas, bar edge) to Dart.
///
/// Flutter does not expose these on iOS. Other iPhones and iOS versions below
/// 27.1 never emit an event, so Dart keeps its regular layout there.
final class DuoDisplayChannel: NSObject, FlutterStreamHandler {
  private static let attachRetryDelay: TimeInterval = 0.1
  private static let maxAttachAttempts = 50

  private weak var registrar: FlutterPluginRegistrar?
  private var sink: FlutterEventSink?
  /// A `DuoGeometryView`; stored as `UIView` because stored properties cannot
  /// be limited to iOS 27.1.
  private var observer: UIView?

  static func register(_ registrar: FlutterPluginRegistrar) {
    let handler = DuoDisplayChannel()
    handler.registrar = registrar
    // The channel retains its stream handler for the engine's lifetime.
    FlutterEventChannel(
      name: "io.github.caolib.kira/duo_display", binaryMessenger: registrar.messenger()
    ).setStreamHandler(handler)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink = events
    attach(attempt: 0)
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    observer?.removeFromSuperview()
    observer = nil
    return nil
  }

  private func attach(attempt: Int) {
    guard #available(iOS 27.1, *), sink != nil, observer == nil else { return }
    // With UIScene the Flutter view can appear after Dart starts listening.
    guard let view = registrar?.viewController?.viewIfLoaded else {
      guard attempt < Self.maxAttachAttempts else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.attachRetryDelay) { [weak self] in
        self?.attach(attempt: attempt + 1)
      }
      return
    }
    let geometry = DuoGeometryView()
    geometry.onChange = { [weak self] payload in self?.sink?(payload) }
    geometry.pin(to: view)
    observer = geometry
  }
}

/// Invisible view sharing the Flutter view's bounds, so region frames are
/// already in Flutter's logical coordinates.
@available(iOS 27.1, *)
private final class DuoGeometryView: UIView {
  var onChange: (([String: Any]) -> Void)?

  /// UIKit reports intermediate regions while folding or rotating, and some
  /// regions change afterwards without a callback: read now and once settled.
  private static let readDelays: [TimeInterval] = [0, 0.15, 1]

  /// iOS 27.1 has no default bar size; this is the width of the system strip.
  private static let barExtent: CGFloat = 84

  private var hinge: UIHinge?
  /// Follows the system's bar layout region, so custom bars line up with the
  /// system's own and stay clear of the status bar and Live Activities.
  private let barProbe = LayoutProbeView()
  private var barConstraints: [NSLayoutConstraint] = []
  private var pendingReads: [DispatchWorkItem] = []
  private var lastPayload: NSDictionary?

  init() {
    super.init(frame: .zero)
    isUserInteractionEnabled = false
    accessibilityElementsHidden = true
    backgroundColor = .clear
    barProbe.isUserInteractionEnabled = false
    barProbe.translatesAutoresizingMaskIntoConstraints = false
    barProbe.onLayout = { [weak self] in self?.scheduleReads() }
    addSubview(barProbe)
    addInteraction(
      UIHingeInteraction { [weak self] _, update in
        self?.hinge = update.hinge
        self?.scheduleReads()
      })
    let traits: [UITrait] =
      UITraitCollection.systemTraitsAffectingVerticalBarEdge
      + [UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]
    registerForTraitChanges(traits) { (view: Self, _: UITraitCollection) in
      view.updateBarRegion()
      view.scheduleReads()
    }
  }

  /// Apple's guidance for custom bars: position them with a bar layout region
  /// rather than from safe area insets or reserved regions.
  private func updateBarRegion() {
    NSLayoutConstraint.deactivate(barConstraints)
    barConstraints = []
    let edge: NSDirectionalRectEdge
    switch traitCollection.verticalBarEdge {
    case .leading: edge = .leading
    case .trailing: edge = .trailing
    default: return
    }
    let region: UIView.LayoutRegion
    if #available(iOS 27.2, *) {
      region = .bar(onEdge: edge)
    } else {
      region = .bar(onEdge: edge, extent: Self.barExtent)
    }
    let guide = layoutGuide(for: region)
    barConstraints = [
      barProbe.topAnchor.constraint(equalTo: guide.topAnchor),
      barProbe.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
      barProbe.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
      barProbe.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
    ]
    NSLayoutConstraint.activate(barConstraints)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func pin(to view: UIView) {
    frame = view.bounds
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.insertSubview(self, at: 0)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    scheduleReads()
  }

  override func safeAreaInsetsDidChange() {
    super.safeAreaInsetsDidChange()
    scheduleReads()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    updateBarRegion()
    scheduleReads()
  }

  private func scheduleReads() {
    pendingReads.forEach { $0.cancel() }
    pendingReads = Self.readDelays.map { delay in
      let work = DispatchWorkItem { [weak self] in self?.read() }
      DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
      return work
    }
  }

  private func read() {
    guard window != nil else { return }
    let divisions = reservedRegions(kind: .division, options: .includeInactive)
    let occlusions = reservedRegions(kind: .occlusion)
    guard hinge != nil || !divisions.isEmpty || !occlusions.isEmpty else { return }

    var payload: [String: Any] = [
      "width": Double(bounds.width),
      "height": Double(bounds.height),
      // The hinge status leads the division's active flag, which can lag.
      "halfOpened": hinge.map { $0.status == .partiallyOpen }
        ?? divisions.contains { $0.isActive },
      "occlusions": occlusions.map { Self.encode($0.frame) },
    ]
    if let fold = divisions.first { payload["fold"] = Self.encode(fold.frame) }
    if let edge = barEdge {
      payload["barEdge"] = edge
      if !barConstraints.isEmpty, !barProbe.frame.isEmpty {
        payload["barRegion"] = Self.encode(barProbe.frame)
      }
    }

    guard lastPayload != payload as NSDictionary else { return }
    lastPayload = payload as NSDictionary
    onChange?(payload)
  }

  /// Physical side of the system's vertical bars; nil when bars are horizontal.
  private var barEdge: String? {
    let rightToLeft = effectiveUserInterfaceLayoutDirection == .rightToLeft
    switch traitCollection.verticalBarEdge {
    case .leading: return rightToLeft ? "right" : "left"
    case .trailing: return rightToLeft ? "left" : "right"
    default: return nil
    }
  }

  private static func encode(_ rect: CGRect) -> [String: Double] {
    [
      "x": Double(rect.minX), "y": Double(rect.minY),
      "width": Double(rect.width), "height": Double(rect.height),
    ]
  }
}

private final class LayoutProbeView: UIView {
  var onLayout: (() -> Void)?

  override func layoutSubviews() {
    super.layoutSubviews()
    onLayout?()
  }
}
