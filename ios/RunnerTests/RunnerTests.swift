import Foundation
import Testing

struct RunnerTests {
  @Test func rendererIsLinked() {
    #expect(NSClassFromString("SyncRenderer") != nil)
  }

  @Test func declaredCapabilities() throws {
    let plist = try #require(Bundle.main.infoDictionary)
    for key in ["NSLocalNetworkUsageDescription", "NSBluetoothAlwaysUsageDescription",
                "NSCameraUsageDescription", "NSMicrophoneUsageDescription"] {
      let text = try #require(plist[key] as? String)
      #expect(!text.isEmpty)
    }
    let services = try #require(plist["NSBonjourServices"] as? [String])
    #expect(services.contains("_syncwave._tcp"))
    let background = try #require(plist["UIBackgroundModes"] as? [String])
    #expect(background.contains("audio"))
  }
}
