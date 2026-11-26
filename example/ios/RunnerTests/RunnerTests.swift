import Flutter
import Testing
import UIKit

@testable import herald_flutter

struct RunnerTests {
  @Test func dartValuesBecomeHeraldValues() {
    #expect(HeraldFlutterPlugin.value(true) == .bool(true))
    #expect(HeraldFlutterPlugin.value(NSNumber(value: 2)) == .number(2))
    #expect(HeraldFlutterPlugin.value(["a"]) == .array([.string("a")]))
    #expect(HeraldFlutterPlugin.value(NSNull()) == .null)
  }

  @Test func apnsTokenHexDecodes() {
    #expect(HeraldFlutterPlugin.hexData("0aff") == Data([0x0a, 0xff]))
    #expect(HeraldFlutterPlugin.hexData("abc") == nil)
  }
}
