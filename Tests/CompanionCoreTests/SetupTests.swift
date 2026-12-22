import Testing
@testable import CompanionCore

@Suite struct SetupTests {
    let samsung = DisplayIdentity(vendor: 0x10, model: 1, serial: 111, name: "SAMSUNG")
    let arzopa = DisplayIdentity(vendor: 0x20, model: 2, serial: 222, name: "ARZOPA")
    let builtin = DisplayIdentity(vendor: 0x610, model: 3, serial: 0, name: "Built-in Retina Display")
    let lg1 = DisplayIdentity(vendor: 0x30, model: 4, serial: nil, name: "LG 27")

    func fp(_ d: DisplayIdentity...) -> ScreenFingerprint { ScreenFingerprint(displays: d) }

    @Test func serialZeroStoredAsNil() {
        #expect(builtin.serial == nil)
    }

    @Test func exactMatchIgnoresOrder() {
        let desk = makeSetup("Desk", fp(samsung, arzopa, builtin), used: 1)
        let other = makeSetup("Laptop", fp(builtin), used: 2)
        let m = match(fp(builtin, samsung, arzopa), in: [other, desk])
        #expect(m == .exact(desk))
    }

    @Test func identicalMonitorsWithoutSerialCountTwice() {
        let two = fp(lg1, lg1)
        let one = fp(lg1)
        #expect(two.overlap(with: one) == 1)
        #expect(two.overlap(with: two) == 2)
        #expect(two != one)
    }

    @Test func missingSerialComparesVendorAndModelOnly() {
        let noSerial = DisplayIdentity(vendor: 0x10, model: 1, serial: nil, name: "SAMSUNG")
        #expect(fp(samsung).overlap(with: fp(noSerial)) == 1)
        let otherSerial = DisplayIdentity(vendor: 0x10, model: 1, serial: 999, name: "SAMSUNG")
        #expect(fp(samsung).overlap(with: fp(otherSerial)) == 0)
    }

    @Test func closestPrefersMostInCommonThenMostRecent() {
        let desk = makeSetup("Desk", fp(samsung, arzopa, builtin), used: 1)
        let two = makeSetup("Two", fp(samsung, builtin), used: 5)
        let two2 = makeSetup("Two-b", fp(arzopa, builtin), used: 9)
        let new = fp(samsung, arzopa, builtin, lg1)
        #expect(match(new, in: [two, desk, two2]) == .closest(desk, newFingerprint: new))
        let new2 = fp(builtin, lg1)  // tie: two and two2 both share only the built-in
        #expect(match(new2, in: [two, two2, desk]) == .closest(two2, newFingerprint: new2))
    }

    @Test func zeroOverlapStillReturnsMostRecent() {
        let a = makeSetup("A", fp(samsung), used: 1)
        let b = makeSetup("B", fp(arzopa), used: 2)
        let new = fp(lg1)
        #expect(match(new, in: [a, b]) == .closest(b, newFingerprint: new))
    }

    @Test func noSetups() {
        #expect(match(fp(builtin), in: []) == .none)
    }

    @Test func storeRoundTrip() throws {
        let store = SetupStore(directory: makeTempDir())
        #expect(try store.load() == [])
        let setups = [makeSetup("Desk", fp(samsung, builtin), text: "[gaps]\nx = 1\n", used: 3)]
        try store.save(setups)
        #expect(try store.load() == setups)
    }

    @Test func suggestedNames() {
        #expect(suggestedName(for: fp(samsung, arzopa, builtin)) == "SAMSUNG + ARZOPA + laptop")
        #expect(suggestedName(for: fp(builtin)) == "Laptop only")
        #expect(suggestedName(for: fp(arzopa)) == "ARZOPA")
        #expect(suggestedName(for: fp(builtin, samsung)) == "SAMSUNG + laptop")
    }
}
