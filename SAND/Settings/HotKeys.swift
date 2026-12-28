import AppKit
import Carbon.HIToolbox

/// Register two explicit shortcuts with macOS. No background keystroke stream.
@MainActor final class HotKeys: ObservableObject {
  enum Layout: Int, CaseIterable {
    case off, option, shift
    var label: String {
      switch self {
      case .off: return "Off"
      case .option: return "⌃⌥Space  /  ⌃⌥."
      case .shift: return "⇧⌘J  /  ⇧⌘."
      }
    }
    var modifiers: UInt32 { UInt32(self == .option ? controlKey | optionKey : shiftKey | cmdKey) }
    var summon: UInt32 { UInt32(self == .option ? kVK_Space : kVK_ANSI_J) }
  }
  static let signature: UInt32 = 0x5341_4E44
  @Published private(set) var selection: Layout = .off
  @Published private(set) var message = ""
  var ask: () -> Void = {}
  var stop: () -> Void = {}
  private var refs = [EventHotKeyRef]()
  private var handler: EventHandlerRef?

  func start() {
    var kind = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let status = InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, context in
        guard let event, let context else { return OSStatus(eventNotHandledErr) }
        var info = EventHotKeyID()
        guard
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &info) == noErr
        else { return OSStatus(eventNotHandledErr) }
        return MainActor.assumeIsolated {
          guard info.signature == HotKeys.signature else { return OSStatus(eventNotHandledErr) }
          let target = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
          if info.id == 1 { target.ask() } else if info.id == 2 { target.stop() }
          return noErr
        }
      }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    if status != noErr {
      message = "Global shortcuts aren’t available."
      return
    }
    apply(Layout(rawValue: UserDefaults.standard.integer(forKey: "hotKeys")) ?? .off)
  }
  private func clear() {
    for ref in refs { UnregisterEventHotKey(ref) }
    refs = []
  }
  func shutdown() {
    clear()
    if let handler {
      RemoveEventHandler(handler)
      self.handler = nil
    }
  }
  func apply(_ layout: Layout) {
    guard handler != nil else { return }
    clear()
    message = ""
    selection = .off
    if layout != .off {
      for (idx, key) in [layout.summon, UInt32(kVK_ANSI_Period)].enumerated() {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: UInt32(idx + 1))
        if RegisterEventHotKey(key, layout.modifiers, id, GetApplicationEventTarget(), 0, &ref)
          == noErr, let ref
        {
          refs.append(ref)
        } else {
          clear()
          message = "That shortcut is in use. Choose another pair."
          UserDefaults.standard.set(0, forKey: "hotKeys")
          return
        }
      }
    }
    selection = layout
    UserDefaults.standard.set(layout.rawValue, forKey: "hotKeys")
  }
}
