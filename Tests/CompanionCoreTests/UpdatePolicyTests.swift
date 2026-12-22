import Testing
@testable import CompanionCore

@Suite struct UpdatePolicyTests {
    // 32 zero bytes encoded in Base64 (44 chars) — synthetic valid Ed25519 key shape for tests.
    static let validKey = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="

    @Test func defaultModeIsSemiAutomaticWithDailyChecks() {
        #expect(UpdateMode.defaultMode == .semiAutomatic)
        #expect(UpdateMode.dailyCheckInterval == 86_400)
        #expect(UpdateMode.fromStored(nil) == .semiAutomatic)
        #expect(UpdateMode.fromStored("unknown") == .semiAutomatic)
        #expect(UpdateMode.semiAutomatic.automaticallyChecksForUpdates == true)
        #expect(UpdateMode.semiAutomatic.automaticallyDownloadsUpdates == false)
    }

    @Test func automaticAndOffModesMapToSparkleFlags() {
        #expect(UpdateMode.fromStored("automatic") == .automatic)
        #expect(UpdateMode.automatic.automaticallyChecksForUpdates == true)
        #expect(UpdateMode.automatic.automaticallyDownloadsUpdates == true)

        #expect(UpdateMode.fromStored("off") == .off)
        #expect(UpdateMode.off.automaticallyChecksForUpdates == false)
        #expect(UpdateMode.off.automaticallyDownloadsUpdates == false)
    }

    @Test func appInfoExposesPinnedFeedAndBundleConstants() {
        #expect(AppInfo.bundleIdentifier == "xyz.camarneiro.aerospace-companion")
        #expect(AppInfo.updateFeedURL == "https://github.com/Future-Sketches/hangar/releases/latest/download/appcast.xml")
        #expect(AppInfo.repositoryURL == "https://github.com/Future-Sketches/hangar")
    }

    @Test func releaseBundleWithValidKeyAndFeedEnablesUpdater() {
        let info = UpdateBundleInfo(
            feedURL: AppInfo.updateFeedURL,
            publicEDKey: Self.validKey,
            shortVersion: "0.2.0",
            buildVersion: "2",
            isAppBundle: true,
            hasSparkleFramework: true
        )
        let eval = UpdateConfigEvaluator.evaluate(info)
        #expect(eval.isFeedValid)
        #expect(eval.keyState == .configured)
        #expect(eval.canEnableUpdater)
        #expect(eval.disabledReason == nil)
        #expect(eval.selfTestPassed)
        #expect(eval.selfTestDetail.contains(AppInfo.updateFeedURL))
        #expect(eval.selfTestDetail.contains("EdDSA public key configured"))
    }

    @Test func placeholderPublicKeyDisablesUpdaterButReportsClearlyInSelfTest() {
        let info = UpdateBundleInfo(
            feedURL: AppInfo.updateFeedURL,
            publicEDKey: AppInfo.updatePublicEDKeyPlaceholder,
            shortVersion: "0.1.0",
            buildVersion: "1",
            isAppBundle: true,
            hasSparkleFramework: true
        )
        let eval = UpdateConfigEvaluator.evaluate(info)
        #expect(eval.isFeedValid)
        #expect(eval.keyState == .placeholder)
        #expect(!eval.canEnableUpdater)
        #expect(eval.disabledReason?.contains("generate_keys") == true)
        #expect(eval.selfTestPassed)
        #expect(eval.selfTestDetail.contains("SUPublicEDKey missing"))
    }

    @Test func missingPublicKeyDisablesUpdaterAndReportsMissingInSelfTest() {
        let info = UpdateBundleInfo(
            feedURL: AppInfo.updateFeedURL,
            publicEDKey: nil,
            shortVersion: "0.1.0",
            buildVersion: "1",
            isAppBundle: true,
            hasSparkleFramework: false
        )
        let eval = UpdateConfigEvaluator.evaluate(info)
        #expect(eval.keyState == .missing)
        #expect(!eval.canEnableUpdater)
        #expect(eval.selfTestPassed)
        #expect(eval.selfTestDetail.contains("SUPublicEDKey missing"))
        #expect(eval.selfTestDetail.contains("dev build"))
    }

    @Test func devBuildWithoutSparkleFrameworkDisablesUpdaterEvenWithValidKey() {
        let info = UpdateBundleInfo(
            feedURL: AppInfo.updateFeedURL,
            publicEDKey: Self.validKey,
            shortVersion: "0.2.0",
            buildVersion: "2",
            isAppBundle: true,
            hasSparkleFramework: false
        )
        let eval = UpdateConfigEvaluator.evaluate(info)
        #expect(eval.keyState == .configured)
        #expect(!eval.canEnableUpdater)
        #expect(eval.disabledReason?.lowercased().contains("dev build") == true)
        #expect(eval.selfTestPassed)
        #expect(eval.selfTestDetail.contains("dev build"))
    }

    @Test func invalidOrNonHTTPSFeedFailsSelfTest() {
        let httpInfo = UpdateBundleInfo(
            feedURL: "http://example.com/appcast.xml",
            publicEDKey: Self.validKey,
            shortVersion: "0.2.0",
            buildVersion: "2",
            isAppBundle: true,
            hasSparkleFramework: true
        )
        let eval = UpdateConfigEvaluator.evaluate(httpInfo)
        #expect(!eval.isFeedValid)
        #expect(!eval.canEnableUpdater)
        #expect(!eval.selfTestPassed)
        #expect(eval.selfTestDetail.contains("HTTPS"))

        let missingInfo = UpdateBundleInfo(
            feedURL: nil,
            publicEDKey: Self.validKey,
            shortVersion: "0.2.0",
            buildVersion: "2",
            isAppBundle: true,
            hasSparkleFramework: true
        )
        let missingEval = UpdateConfigEvaluator.evaluate(missingInfo)
        #expect(!missingEval.selfTestPassed)
    }

    @Test func malformedNonPlaceholderKeyFailsValidation() {
        let info = UpdateBundleInfo(
            feedURL: AppInfo.updateFeedURL,
            publicEDKey: "not-a-valid-base64-key!!!",
            shortVersion: "0.2.0",
            buildVersion: "2",
            isAppBundle: true,
            hasSparkleFramework: true
        )
        let eval = UpdateConfigEvaluator.evaluate(info)
        if case .invalid = eval.keyState {
            // expected
        } else {
            Issue.record("Expected invalid key state, got \(eval.keyState)")
        }
        #expect(!eval.canEnableUpdater)
        #expect(!eval.selfTestPassed)
    }
}
