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

  @Test func inAppAnswerAsksOnceAndIsUsedOnce() {
    var a = InAppAnswers()
    let first = a.offer("m"), second = a.offer("m")  // still deciding: no second prompt
    let offerAgain = a.reply("m", "display")
    let answered = a.offer("m"), afterAnswer = a.offer("m")
    #expect(first == (.later, true))
    #expect(second == (.later, false))
    #expect(offerAgain)
    #expect(answered == (.display, false))
    #expect(afterAnswer == (.later, true))
  }

  @Test func inAppDiscardIsStoredLaterIsNotAndUnknownDisplays() {
    var a = InAppAnswers()
    _ = a.offer("m")
    let discardOffers = a.reply("m", "discard")
    let discarded = a.offer("m")
    _ = a.offer("n")
    let laterOffers = a.reply("n", "later")
    let afterLater = a.offer("n")
    _ = a.offer("o")
    let unknownOffers = a.reply("o", nil)
    let unknown = a.offer("o")
    #expect(discardOffers && discarded == (.discard, false))
    #expect(!laterOffers && afterLater == (.later, true))
    #expect(unknownOffers && unknown == (.display, false))
  }

  @Test func wholeExtrasNumbersBecomeInts() {
    #expect(HeraldFlutterPlugin.plain(.number(3)) as? Int == 3)
    #expect(HeraldFlutterPlugin.plain(.number(1.5)) as? Double == 1.5)
  }

  @Test func heraldPushDetection() {
    #expect(HeraldFlutterPlugin.isHeraldPush(["nexus_decision_id": "d"]))
    #expect(HeraldFlutterPlugin.isHeraldPush(["herald_message_id": "m"]))
    #expect(!HeraldFlutterPlugin.isHeraldPush(["herald_message_id": ""]))
    #expect(!HeraldFlutterPlugin.isHeraldPush(["herald_sync": "1", "nexus_decision_id": "d"]))
    #expect(!HeraldFlutterPlugin.isHeraldPush(["aps": ["alert": "hi"]]))
  }
}
