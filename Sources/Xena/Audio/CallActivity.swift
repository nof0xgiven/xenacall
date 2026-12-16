import CoreAudio
import Foundation

// Read process activity flags only. Detection never opens an audio device.
enum CallActivity {
    static let preference = "detectCallActivity"
    private static let clients = [
        "us.zoom.xos": "Zoom", "com.microsoft.teams": "Teams", "com.microsoft.teams2": "Teams",
        "com.cisco.webexmeetingsapp": "Webex", "com.cisco.webex2": "Webex",
        "com.tinyspeck.slackmacgap": "Slack", "com.apple.facetime": "FaceTime",
        "com.hnc.discord": "Discord"
    ]
    private static let browsers = ["com.apple.safari", "com.apple.webkit.gpu", "com.google.chrome",
                                   "org.mozilla.firefox", "com.microsoft.edgemac", "company.thebrowser.browser",
                                   "com.brave.browser"]

    static func client(bundleID: String, hasOutput: Bool) -> String? {
        let id = bundleID.lowercased()
        func matches(_ name: String) -> Bool { id == name || id.hasPrefix(name + ".") }
        if let app = clients.first(where: { matches($0.key) }) { return app.value }
        return hasOutput && browsers.contains(where: matches) ? "Browser" : nil
    }

    static func activeClient() -> String? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return nil }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &processes) == noErr else { return nil }
        for process in processes where running(process, kAudioProcessPropertyIsRunningInput) {
            var property = address(kAudioProcessPropertyBundleID)
            var value: Unmanaged<CFString>?
            var length = UInt32(MemoryLayout.size(ofValue: value))
            guard AudioObjectGetPropertyData(process, &property, 0, nil, &length, &value) == noErr,
                  let bundle = value?.takeRetainedValue() else { continue }
            if let app = client(bundleID: bundle as String, hasOutput: running(process, kAudioProcessPropertyIsRunningOutput)) {
                return app
            }
        }
        return nil
    }

    private static func running(_ process: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var property = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: value))
        return AudioObjectGetPropertyData(process, &property, 0, nil, &size, &value) == noErr && value != 0
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
}
