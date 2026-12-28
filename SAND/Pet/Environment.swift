import AppKit
import CoreAudio

private enum AudioActivity {
  @available(macOS 14.2, *)
  static func sources() -> Set<String> {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var count: UInt32 = 0
    let system = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &count) == noErr, count > 0
    else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(count) / MemoryLayout<AudioObjectID>.stride)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &count, &ids) == noErr else {
      return []
    }
    var active = Set<String>()
    for id in ids {
      address.mSelector = kAudioProcessPropertyIsRunningOutput
      var playing: UInt32 = 0
      var size = UInt32(MemoryLayout<UInt32>.size)
      guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &playing) == noErr, playing != 0
      else { continue }
      address.mSelector = kAudioProcessPropertyBundleID
      var name: Unmanaged<CFString>?
      size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
      if AudioObjectGetPropertyData(id, &address, 0, nil, &size, &name) == noErr, let name {
        active.insert((name.takeRetainedValue() as String).lowercased())
      }
    }
    return active
  }
}

/// Observe front window geometry locally. Never capture audio, screenshots or page contents.
actor Environment {
  private var lastMedia = 0.0
  private var sources = Set<String>()
  static func classify(_ app: String, output: Set<String>, domain: String, fullscreen: Bool)
    -> Reaction?
  {
    if output.contains(where: {
      $0.contains("spotify") || $0 == "com.apple.music" || $0.contains("music.desktop")
    }) {
      return .listening
    }
    let bundle = app.lowercased()
    if output.contains(bundle)
      && ["com.apple.tv", "com.apple.quicktimeplayerx", "org.videolan.vlc", "com.colliderli.iina"]
        .contains(bundle)
    {
      return .watching
    }
    let browserAudio = output.contains {
      $0.hasPrefix(bundle)
        || (bundle == "com.apple.safari" && ($0.contains("webkit") || $0.contains("safari")))
    }
    if browserAudio
      && ["com.apple.safari", "com.google.chrome", "org.mozilla.firefox", "com.microsoft.edgemac"]
        .contains(bundle)
    {
      if domain.contains("music.") || domain.hasSuffix("spotify.com")
        || domain.hasSuffix("soundcloud.com")
      {
        return .listening
      }
      if fullscreen
        || [
          "youtube.com", "netflix.com", "vimeo.com", "primevideo.com", "hotstar.com", "twitch.tv",
          "disneyplus.com", "tv.apple.com",
        ].contains(where: { domain == $0 || domain.hasSuffix("." + $0) })
      {
        return .watching
      }
    }
    return nil
  }
  private var lastDomain = ""
  private var lastPID: pid_t = 0
  func snapshot(pid: pid_t, id: String, screenHeight: CGFloat, observeMedia: Bool) -> Surroundings?
  {
    // Without an accessible window, music apps can still be detected via Core Audio
    // and the pet can sleep on the desktop. Never invent a support for his feet.
    var window: AXUIElement?
    var frame = CGRect.zero
    var full = false
    if AXIsProcessTrusted(), pid != ProcessInfo.processInfo.processIdentifier {
      let root = AXUIElementCreateApplication(pid)
      AXUIElementSetMessagingTimeout(root, 0.08)
      if let focused = TargetLocator.child(root, kAXFocusedWindowAttribute),
        let axbox = TargetLocator.rect(focused), axbox.width > 110, axbox.height > 90
      {
        window = focused
        frame = CGRect(
          x: axbox.minX, y: screenHeight - axbox.maxY, width: axbox.width, height: axbox.height)
        full = TargetLocator.get(focused, "AXFullScreen") as? Bool == true
      }
    }
    var mood: Reaction?
    if observeMedia {
      let now = CACurrentMediaTime()
      if now - lastMedia > 1.4 || lastPID != pid {
        lastPID = pid
        lastMedia = now
        if #available(macOS 14.2, *) { sources = AudioActivity.sources() }
        lastDomain = ""
        if let window,
          !sources.isEmpty
            && [
              "com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox",
              "com.microsoft.edgemac",
            ].contains(id)
        {
          if let doc = TargetLocator.get(window, kAXDocumentAttribute) as? String {
            lastDomain = URL(string: doc)?.host ?? ""
          }
          if lastDomain.isEmpty {
            let title = (TargetLocator.get(window, kAXTitleAttribute) as? String ?? "").lowercased()
            for service in ["netflix", "youtube", "spotify", "vimeo", "twitch"]
            where title.contains(service) {
              lastDomain = service + ".com"
              break
            }
          }
        }
      }
      mood = Self.classify(
        id, output: sources, domain: window == nil ? "" : lastDomain, fullscreen: full)
    }
    return Surroundings(window: frame, fullScreen: full, media: mood, pid: pid)
  }
}
