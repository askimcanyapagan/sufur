import Testing
@testable import SufurCore

@Test func measuresRecentSpeed() {
    var meter = SpeedMeter(window: 10)
    #expect(meter.speed == nil)
    for second in 0...30 { meter.add(bytes: Int64(second) * 100, at: Double(second)) }
    #expect(meter.speed == 100)
    #expect(meter.secondsLeft(total: 4000) == 10)
    for second in 31...50 { meter.add(bytes: 3000 + Int64(second - 30) * 10, at: Double(second)) }
    #expect(meter.speed == 10)   // the fast start is forgotten
}

@Test func reportsNoSpeedWhileStalled() {
    var meter = SpeedMeter()
    meter.add(bytes: 5, at: 0)
    meter.add(bytes: 5, at: 10)
    #expect(meter.speed == nil)
    #expect(meter.secondsLeft(total: 10) == nil)
}

@Test func detectsHeldBackUSB3Drive() {
    #expect(USBLink(speed: 2, version: 0x0210).isHeldBack)
    #expect(!USBLink(speed: 2, version: 0x0200).isHeldBack)   // a genuine USB 2 drive
    #expect(!USBLink(speed: 3, version: 0x0320).isHeldBack)
    #expect(USBLink.of(disk: "disk9999") == nil)
}

@Test func readsWimlibPercentages() {
    #expect(WindowsWriter.lastPercent("Verifying: 1 MiB of 9 MiB (11%) done\rVerifying: 5 MiB of 9 MiB (55%) done") == 0.55)
    #expect(WindowsWriter.lastPercent("no progress yet") == nil)
}
