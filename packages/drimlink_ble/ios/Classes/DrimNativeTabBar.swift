import Flutter
import UIKit

/// The system `UITabBar`. iOS 26 draws it as Liquid Glass, lens animation and drag included,
/// as long as the app is built with Xcode 26 or later.
final class DrimNativeTabBarFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    DrimNativeTabBar(frame: frame, viewId: viewId, args: args, messenger: messenger)
  }
}

private final class DrimNativeTabBar: NSObject, FlutterPlatformView, UITabBarDelegate {
  private let container: BottomBarContainer
  private let channel: FlutterMethodChannel
  private var avatarBytes: Data?

  init(frame: CGRect, viewId: Int64, args: Any?, messenger: FlutterBinaryMessenger) {
    container = BottomBarContainer(frame: frame)
    channel = FlutterMethodChannel(
      name: "com.drimlink.ble/tab_bar_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()

    let bar = container.bar
    bar.overrideUserInterfaceStyle = .dark
    bar.tintColor = .white
    bar.delegate = self
    bar.items = [
      Self.item(0, "bubble.left", "bubble.left.fill"),
      Self.item(1, "dot.radiowaves.left.and.right", "dot.radiowaves.left.and.right"),
      Self.item(2, "person.crop.circle", "person.crop.circle.fill"),
    ]
    apply(args)

    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "update" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.apply(call.arguments)
      result(nil)
    }
  }

  func view() -> UIView { container }

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    channel.invokeMethod("select", arguments: item.tag)
  }

  private static func item(_ tag: Int, _ symbol: String, _ selectedSymbol: String) -> UITabBarItem {
    let item = UITabBarItem(title: nil, image: UIImage(systemName: symbol), tag: tag)
    item.selectedImage = UIImage(systemName: selectedSymbol)
    return item
  }

  private func apply(_ args: Any?) {
    guard let args = args as? [String: Any], let items = container.bar.items else { return }

    if let labels = args["labels"] as? [String], labels.count == items.count {
      for (item, label) in zip(items, labels) { item.accessibilityLabel = label }
    }
    Self.setDot(items[0], visible: args["hasUnread"] as? Bool == true, color: .systemRed)
    Self.setDot(
      items[1],
      visible: args["hasNearby"] as? Bool == true,
      color: UIColor(red: 0x34 / 255, green: 0xD3 / 255, blue: 0x99 / 255, alpha: 1)
    )

    let bytes = (args["avatar"] as? FlutterStandardTypedData)?.data
    if bytes != avatarBytes {
      avatarBytes = bytes
      let photo = bytes.flatMap(UIImage.init(data:)).map(Self.circle)
      items[2].image = photo ?? UIImage(systemName: "person.crop.circle")
      items[2].selectedImage = photo ?? UIImage(systemName: "person.crop.circle.fill")
    }

    if let index = args["index"] as? Int, items.indices.contains(index),
      container.bar.selectedItem !== items[index] {
      container.bar.selectedItem = items[index]
    }
  }

  /// An empty system badge is as big as one with a number, so the dot is a small character
  /// on a clear badge.
  private static func setDot(_ item: UITabBarItem, visible: Bool, color: UIColor) {
    item.badgeColor = .clear
    for state in [UIControl.State.normal, .selected] {
      item.setBadgeTextAttributes(
        [.foregroundColor: color, .font: UIFont.systemFont(ofSize: 11)],
        for: state
      )
    }
    item.badgeValue = visible ? "\u{25CF}" : nil
  }

  private static func circle(_ photo: UIImage) -> UIImage {
    let size = CGSize(width: 28, height: 28)
    let scale = max(size.width / photo.size.width, size.height / photo.size.height)
    let drawn = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
    return UIGraphicsImageRenderer(size: size).image { _ in
      UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).addClip()
      photo.draw(in: CGRect(
        x: (size.width - drawn.width) / 2,
        y: (size.height - drawn.height) / 2,
        width: drawn.width,
        height: drawn.height
      ))
    }.withRenderingMode(.alwaysOriginal)
  }
}

/// Keeps empty space above the bar: Flutter clips platform views, which would cut off the lens
/// when it swells past the bar.
private final class BottomBarContainer: UIView {
  static let headroom: CGFloat = 20
  let bar = UITabBar()

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    addSubview(bar)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  override func layoutSubviews() {
    super.layoutSubviews()
    bar.frame = bounds.inset(by: UIEdgeInsets(top: Self.headroom, left: 0, bottom: 0, right: 0))
  }
}
